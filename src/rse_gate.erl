%% rse_gate.erl
%% The node's manners, for all jobs together: the time between two requests to one host,
%% the pause a host asked for (429, 503, Retry-After), and what its robots.txt allows.
-module(rse_gate).
-behaviour(gen_server).
-export([start_link/0, wait/1, pause/2, robots/2, parse_robots/2, allowed/2]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-define(ROBOTS, rse_robots).
-define(MAX_WAIT_MS, 30_000).
-define(DAY_MS, 86_400_000).

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

%% The caller's turn at the host: waits for it, or {busy, Ms} when it is too far away.
wait(Host) ->
    case gen_server:call(?MODULE, {turn, Host}) of
        {ok, Ms} -> timer:sleep(Ms), ok;
        Busy -> Busy
    end.

pause(Host, Ms) -> gen_server:cast(?MODULE, {pause, Host, Ms}).

%% May this page be read? Its site's robots.txt, kept for a day. Without one (4xx), yes; when
%% it cannot be had (a server error, no answer), no.
robots(Url, Opts) ->
    #{host := H, scheme := S} = U = uri_string:parse(Url),
    Site = iolist_to_binary([S, "://", H, case rse_fetch:port(U, none) of none -> []; P -> [":", integer_to_list(P)] end]),
    Rules = case ets:lookup(?ROBOTS, Site) of
        [{_, R, Until}] -> case now_ms() < Until of true -> R; false -> read_robots(Site, H, Opts) end;
        [] -> read_robots(Site, H, Opts)
    end,
    allowed(iolist_to_binary([case maps:get(path, U, <<>>) of <<>> -> "/"; P1 -> P1 end,
                              case U of #{query := Q} -> ["?", Q]; _ -> [] end]), Rules).

read_robots(Site, Host, Opts) ->
    _ = wait(Host),
    {Rules, Keep} = case rse_fetch:get(<<Site/binary, "/robots.txt">>, Opts#{timeout_ms => 15_000}) of
        {ok, #{status := 200, body := B}} -> {parse_robots(B, rse_cfg:get(user_agent)), ?DAY_MS};
        {ok, #{status := C}} when C >= 400, C < 500 -> {[], ?DAY_MS};
        _ -> {[{disallow, <<"/">>}], 600_000}
    end,
    ets:insert(?ROBOTS, {Site, Rules, now_ms() + Keep}),
    Rules.

%% The rules of the group that names our agent, else of `*`: [{allow | disallow, Pattern}].
parse_robots(Bin, Agent) ->
    Name = string:lowercase(hd(string:split(unicode:characters_to_binary(Agent), "/"))),
    Lines = [begin
                 [L | _] = binary:split(L0, <<"#">>),
                 case binary:split(L, <<":">>) of
                     [K, V] -> {string:lowercase(string:trim(K, both, " \t")), string:trim(V, both, " \t")};
                     _ -> skip
                 end
             end || L0 <- binary:split(Bin, [<<"\r\n">>, <<"\n">>, <<"\r">>], [global])],
    Groups = groups(Lines, [], [], []),
    case [R || {As, R} <- Groups, lists:member(Name, As)] of
        [] -> lists:append([R || {As, R} <- Groups, lists:member(<<"*">>, As)]);
        Own -> lists:append(Own)
    end.

groups([], As, Rs, Acc) -> [{As, lists:reverse(Rs)} | Acc];
groups([{<<"user-agent">>, A} | T], As, [], Acc) -> groups(T, [string:lowercase(A) | As], [], Acc);
groups([{<<"user-agent">>, A} | T], As, Rs, Acc) ->
    groups(T, [string:lowercase(A)], [], [{As, lists:reverse(Rs)} | Acc]);
groups([{<<"disallow">>, <<>>} | T], As, Rs, Acc) -> groups(T, As, [{allow, <<"/">>} | Rs], Acc);
groups([{<<"disallow">>, P} | T], As, Rs, Acc) -> groups(T, As, [{disallow, P} | Rs], Acc);
groups([{<<"allow">>, P} | T], As, Rs, Acc) when P =/= <<>> -> groups(T, As, [{allow, P} | Rs], Acc);
groups([_ | T], As, Rs, Acc) -> groups(T, As, Rs, Acc).

%% The longest pattern that matches decides; allow wins a tie (RFC 9309).
allowed(Path, Rules) ->
    M = [{byte_size(P), K} || {K, P} <- Rules, matches(Path, P)],
    case M of
        [] -> true;
        _ -> {Len, _} = lists:max(M), lists:member({Len, allow}, M)
    end.

matches(Path, P0) ->
    {P, End} = case P0 =/= <<>> andalso binary:last(P0) of
        $$ -> {binary:part(P0, 0, byte_size(P0) - 1), true};
        _ -> {P0, false}
    end,
    [First | Rest] = binary:split(P, <<"*">>, [global]),
    case Path of
        <<First:(byte_size(First))/binary, T/binary>> -> parts(T, Rest, End);
        _ -> false
    end.

parts(T, [], End) -> not End orelse T =:= <<>>;
parts(T, [Last], true) ->
    N = byte_size(T) - byte_size(Last),
    N >= 0 andalso binary:part(T, N, byte_size(Last)) =:= Last;
parts(T, [<<>> | R], End) -> parts(T, R, End) orelse R =:= [];
parts(T, [S | R], End) ->
    case binary:split(T, S) of
        [_, T1] -> parts(T1, R, End);
        _ -> false
    end.

%% -- gen_server --------------------------------------------------------------------

init([]) ->
    ?ROBOTS = ets:new(?ROBOTS, [named_table, public, {read_concurrency, true}]),
    {ok, _} = timer:send_interval(600_000, prune),
    {ok, #{}}.                                   %% host -> the time of its next free turn

handle_call({turn, Host}, _From, S) ->
    Now = now_ms(),
    At = max(Now, maps:get(Host, S, Now)),          %% monotonic time may be negative
    case At - Now > ?MAX_WAIT_MS of
        true -> {reply, {busy, At - Now}, S};
        false -> {reply, {ok, At - Now}, S#{Host => At + interval(Host)}}
    end.

handle_cast({pause, Host, Ms}, S) ->
    Until = now_ms() + Ms,
    {noreply, S#{Host => max(maps:get(Host, S, Until), Until)}}.

handle_info(prune, S) ->
    Now = now_ms(),
    ets:select_delete(?ROBOTS, [{{'_', '_', '$1'}, [{'<', '$1', Now}], [true]}]),
    {noreply, maps:filter(fun(_, At) -> At > Now end, S)};
handle_info(_, S) -> {noreply, S}.

interval(Host) -> maps:get(Host, rse_cfg:get(host_intervals), rse_cfg:get(host_interval_ms)).
now_ms() -> erlang:monotonic_time(millisecond).
