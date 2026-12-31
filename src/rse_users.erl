%% rse_users.erl
%% Who may use the service: accounts, the links that make them, and sessions.
%%
%%   users.json      accounts and open links, readable by the service's own user only. Of a password
%%                   its PBKDF2 hash is kept, of a link only a hash
%%   audit-YYYY-MM.jsonl   who signed in, failed to, or changed an account, with the address it came
%%                   from; a month's file is deleted after `audit_months`
%%
%% Nobody signs up alone: an administrator makes a link, good once and for a week, and its holder
%% sets the password. A forgotten password is a new link. Sessions are in memory only, as hashes: a
%% restart signs everybody out, and a copy of the data directory opens no session.
%% A job belongs to an account's id, not to its name: a name given again brings no old jobs.
-module(rse_users).
-behaviour(gen_server).
-export([start_link/0, login/3, session/1, logout/1, token_session/1, session_free/1, failed/1, link/2, unlink/1, accept/3, password/4, change/3, list/0, name/1, names/0, audit/3, allowed/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-define(T, rse_sessions).
-define(ITER, 600_000).
-define(LINK_S, 7 * 86_400).
-define(WINDOW_S, 900).                          %% failures are counted for a quarter of an hour
-define(FAILS_BOTH, 5).                          %% of one name from one address
-define(FAILS_IP, 20).                           %% from one address
-define(FAILS_NAME, 50).                         %% of one name from anywhere
-define(QUEUE, 20).                               %% sign-ins waiting for their hash; more are sent away

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

%% {ok, Session, User} | {error, wrong | busy | {wait, Seconds}}
login(Name, Pw, Ip) -> hashing({login, Name, Pw, Ip}).

%% the person at the computer itself, who has the service's own token
token_session(Ip) -> gen_server:call(?MODULE, {token_session, Ip}).
%% true | {error, {wait, Seconds}}; a wrong token is a failure like a wrong password
session_free(Ip) -> gen_server:call(?MODULE, {free, Ip}).
failed(Ip) -> gen_server:call(?MODULE, {failed, Ip}).

%% {ok, #{id, name, role}} | none; being used keeps it
session(T) when is_binary(T) ->
    Now = now_s(),
    Key = hash(T),
    case ets:lookup(?T, Key) of
        [{_, U, Began, Seen}] ->
            case Now - Began < rse_cfg:get(session_max_s) andalso Now - Seen < rse_cfg:get(session_idle_s) of
                true -> Now - Seen > 30 andalso ets:update_element(?T, Key, {4, Now}), {ok, U};
                false -> ets:delete(?T, Key), none
            end;
        [] -> none
    end;
session(_) -> none.

logout(T) -> ets:delete(?T, hash(T)), ok.

%% A link's code, for a new account (Role) or a new password of one that is there (reset).
link(Name, What) -> gen_server:call(?MODULE, {link, Name, What}).
unlink(Name) -> gen_server:call(?MODULE, {unlink, Name}).

%% The link's holder sets the password: {ok, Session, User} | {error, link | busy | {wait, S} | Text}
accept(Code, Pw, Ip) -> hashing({accept, Code, Pw, Ip}).

password(Id, Old, New, Ip) -> hashing({password, Id, Old, New, Ip}).

%% What: #{disabled => true | false} | #{role => admin | user} | remove
change(Id, What, By) -> gen_server:call(?MODULE, {change, Id, What, By}).

list() -> gen_server:call(?MODULE, list).
names() -> maps:from_list([{I, N} || #{id := I, name := N} <- list()]).
name(Id) -> maps:get(Id, names(), none).

audit(What, Ip, M) -> gen_server:cast(?MODULE, {audit, What, Ip, M}).

%% a hash takes a tenth of a second and they are made one by one: a flood of them is turned away
hashing(Q) ->
    case process_info(whereis(?MODULE), message_queue_len) of
        {_, N} when N >= ?QUEUE -> {error, busy};
        _ -> try gen_server:call(?MODULE, Q, 15_000) catch exit:{timeout, _} -> {error, busy} end
    end.

%% -- what an account that is no administrator's may ask for ------------------------------

%% {ok, Json} | {error, [Why]}. The operator's own reports are never compared with a user's study.
allowed(Json) ->
    case rse_plan:normalise(Json) of
        {ok, Spec} ->
            L = limits(),
            Over = [iolist_to_binary([atom_to_binary(K), " may be at most ", integer_to_binary(Max), " for your account"])
                    || {K, Max} <- maps:to_list(maps:with([max_requests, max_records, read, max_units, parallel, pages], L)), maps:get(K, Spec) > Max],
            Last = rse_text:day(erlang:system_time(second) + 86_400 * maps:get(watch_days, L)),
            Watch = case Spec of
                #{every := E} ->
                    [<<"every may be 1d or longer for your account">> || binary:last(E) =:= $h] ++
                    case Spec of
                        #{until := U} when U =< Last -> [];
                        _ -> [<<"a job that looks again needs until, at the latest ", Last/binary>>]
                    end;
                _ -> []
            end,
            case Over ++ Watch of [] -> {ok, Json#{<<"catalog">> => false}}; Why -> {error, Why} end;
        E -> E
    end.

limits() -> rse_cfg:get(user_limits).

%% -- gen_server --------------------------------------------------------------------------

init([]) ->
    ets:new(?T, [named_table, public, {write_concurrency, true}]),
    self() ! tick,
    {Us, Ls} = case file:read_file(file()) of
        {ok, B} -> #{<<"users">> := U, <<"links">> := L} = json:decode(B), {maps:map(fun(_, V) -> from_json(V) end, U), maps:map(fun(_, V) -> from_json(V) end, L)};
        {error, enoent} -> {#{}, #{}}            %% any other fault stops the service: an unreadable list is not an empty one
    end,
    {ok, #{users => Us, links => Ls, fails => #{}}}.

handle_call({login, Name0, Pw, Ip}, _, #{users := Us} = S) ->
    Name = string:lowercase(Name0),
    case wait(Name, Ip, S) of
        0 ->
            Found = [{I, U} || I := #{name := N} = U <- Us, N =:= Name],
            %% a name that is not there takes as long as one that is
            {Hash, Salt, Iter} = case Found of [{_, #{hash := H, salt := Sa, iter := It}}] -> {H, Sa, It}; _ -> {<<>>, <<0:128>>, ?ITER} end,
            Right = crypto:hash_equals(hash(derive(Pw, Salt, Iter)), hash(Hash)),
            case Found of
                [{Id, #{disabled := false} = U}] when Right ->
                    write_audit(login, Ip, #{user => Name}),
                    S1 = save(S#{users := Us#{Id := U#{last => now_s()}}, fails := maps:remove({Name, Ip}, maps:get(fails, S))}),
                    {reply, open(Id, U), S1};
                _ -> write_audit(login_failed, Ip, #{user => rse_text:cut(Name, 40)}), {reply, {error, wrong}, fail(Name, Ip, S)}
            end;
        W -> {reply, {error, {wait, W}}, S}
    end;
handle_call({free, Ip}, _, S) -> {reply, case wait(<<>>, Ip, S) of 0 -> true; W -> {error, {wait, W}} end, S};
handle_call({failed, Ip}, _, S) -> write_audit(token_failed, Ip, #{}), {reply, ok, fail(<<>>, Ip, S)};
handle_call({token_session, Ip}, _, S) ->
    write_audit(token_login, Ip, #{}),
    {reply, open(none, #{name => <<"operator">>, role => admin}), S};
handle_call({link, Name0, What}, _, #{users := Us, links := Ls} = S) ->
    Name = string:lowercase(Name0),
    There = [I || I := #{name := N} <- Us, N =:= Name],
    case {valid_name(Name), There, What} of
        {false, _, _} -> {reply, {error, <<"a name has 3 to 32 small letters, digits, dots, dashes or underscores, and begins with a letter">>}, S};
        {_, [_], W} when W =/= reset -> {reply, {error, <<"there is an account of that name">>}, S};
        {_, [], reset} -> {reply, {error, <<"there is no account of that name">>}, S};
        _ ->
            Code = random(),
            %% of the links for one name only the last is good
            Ls1 = maps:filter(fun(_, #{name := N}) -> N =/= Name end, Ls),
            {reply, {ok, Code}, save(S#{links := Ls1#{hash(Code) => #{name => Name, what => What, expires => now_s() + ?LINK_S}}})}
    end;
handle_call({unlink, Name}, _, #{links := Ls} = S) -> {reply, ok, save(S#{links := maps:filter(fun(_, #{name := N}) -> N =/= Name end, Ls)})};
handle_call({accept, Code, Pw, Ip}, _, #{users := Us, links := Ls} = S) ->
    Now = now_s(),
    case wait(<<>>, Ip, S) of
        W when W > 0 -> {reply, {error, {wait, W}}, S};
        0 ->
            Key = hash(Code),
            case Ls of
                #{Key := #{name := Name, what := What, expires := E}} when E > Now ->
                    There = [{I, U} || I := #{name := N} = U <- Us, N =:= Name],
                    case {weak(Pw, Name), There, What} of
                        {none, [{Id, U}], reset} -> accepted(Id, maps:merge(U, hashed(Pw)), Key, Ip, S);
                        {none, [], Role} when Role =/= reset ->
                            Id = <<"u", (binary:encode_hex(crypto:strong_rand_bytes(8), lowercase))/binary>>,
                            accepted(Id, (hashed(Pw))#{name => Name, role => Role, created => Now, last => null, disabled => false}, Key, Ip, S);
                        {none, _, _} -> {reply, {error, link}, S};
                        {Why, _, _} -> {reply, {error, Why}, S}
                    end;
                _ -> write_audit(link_failed, Ip, #{}), {reply, {error, link}, fail(<<>>, Ip, S)}
            end
    end;
handle_call({password, Id, Old, New, Ip}, _, #{users := Us} = S) ->
    case Us of
        #{Id := #{name := Name, hash := H, salt := Sa, iter := It} = U} ->
            case wait(Name, Ip, S) of
                0 ->
                    case {crypto:hash_equals(hash(derive(Old, Sa, It)), hash(H)), weak(New, Name)} of
                        {false, _} -> {reply, {error, wrong}, fail(Name, Ip, S)};
                        {true, none} ->
                            write_audit(password, Ip, #{user => Name}), end_sessions(Id),
                            {reply, open(Id, U), save(S#{users := Us#{Id := maps:merge(U, hashed(New))}})};
                        {true, Why} -> {reply, {error, Why}, S}
                    end;
                W -> {reply, {error, {wait, W}}, S}
            end;
        _ -> {reply, {error, <<"this session has no account: it was opened with the service's token">>}, S}
    end;
handle_call({change, Id, What, #{id := By, name := ByName}}, _, #{users := Us, links := Ls} = S) ->
    case Us of
        #{Id := _} when Id =:= By -> {reply, {error, <<"not your own account">>}, S};
        #{Id := #{name := Name} = U} ->
            write_audit(account, none, #{user => Name, by => ByName, change => case What of remove -> remove; _ -> What end}),
            %% what it may do has changed, and its sessions hold what it could
            end_sessions(Id),
            {reply, ok, save(case What of
                remove -> S#{users := maps:remove(Id, Us), links := maps:filter(fun(_, #{name := N}) -> N =/= Name end, Ls)};
                #{} -> S#{users := Us#{Id := maps:merge(U, What)}}
            end)};
        _ -> {reply, {error, not_found}, S}
    end;
handle_call(list, _, #{users := Us, links := Ls} = S) ->
    Now = now_s(),
    {reply, [(maps:with([name, role, created, last, disabled], U))#{id => I} || I := U <- Us]
            ++ [#{id => null, name => N, link => W, expires => E} || _ := #{name := N, what := W, expires := E} <- Ls, E > Now], S}.

handle_cast({audit, What, Ip, M}, S) -> write_audit(What, Ip, M), {noreply, S};
handle_cast(_, S) -> {noreply, S}.

handle_info(tick, #{fails := F, links := Ls} = S) ->
    erlang:send_after(60_000, self(), tick),
    Now = now_s(),
    Oldest = now_s() - rse_cfg:get(session_idle_s),
    ets:select_delete(?T, [{{'_', '_', '_', '$1'}, [{'<', '$1', Oldest}], [true]}]),
    old_audits(),
    S1 = S#{fails := maps:filter(fun(_, {_, T}) -> Now - T < ?WINDOW_S end, F)},
    {noreply, case maps:filter(fun(_, #{expires := E}) -> E > Now end, Ls) of Ls -> S1; Left -> save(S1#{links := Left}) end};
handle_info(_, S) -> {noreply, S}.

accepted(Id, #{name := Name} = U, Key, Ip, #{users := Us, links := Ls} = S) ->
    write_audit(password_set, Ip, #{user => Name}), end_sessions(Id),
    case U#{last => now_s()} of
        #{disabled := true} -> {reply, {error, link}, S};
        U1 -> {reply, open(Id, U1), save(S#{users := Us#{Id => U1}, links := maps:remove(Key, Ls)})}
    end.

open(Id, #{name := N, role := R}) ->
    T = random(), Now = now_s(),
    U = #{id => Id, name => N, role => R},
    ets:insert(?T, {hash(T), U, Now, Now}),
    {ok, T, U}.

end_sessions(Id) -> ets:match_delete(?T, {'_', #{id => Id, name => '_', role => '_'}, '_', '_'}).

%% -- passwords -----------------------------------------------------------------------------

hashed(Pw) -> Salt = crypto:strong_rand_bytes(16), #{salt => Salt, iter => ?ITER, hash => derive(Pw, Salt, ?ITER)}.
derive(Pw, Salt, Iter) -> crypto:pbkdf2_hmac(sha256, Pw, Salt, Iter, 32).

weak(Pw, Name) ->
    Low = string:lowercase(Pw),
    Kinds = length(lists:usort(string:to_graphemes(Low))),
    if byte_size(Pw) > 256 -> <<"a password has at most 256 bytes">>;
       true ->
           case string:length(Pw) < 12 orelse Kinds < 6 orelse binary:match(Low, Name) =/= nomatch orelse binary:match(Low, [<<"password">>, <<"123456">>, <<"qwerty">>, <<"quanterall">>, <<"fvllmp">>]) =/= nomatch of
               true -> <<"choose a longer password: at least 12 characters, not one repeated, without your name or a common word like password or 123456">>;
               false -> none
           end
    end.

valid_name(N) -> re:run(N, <<"^[a-z][a-z0-9._-]{2,31}$">>, [{capture, none}, dollar_endonly]) =:= match andalso N =/= <<"operator">>.

%% -- failures --------------------------------------------------------------------------------

keys(<<>>, Ip) -> [{{ip, Ip}, ?FAILS_IP}];
keys(Name, Ip) -> [{{ip, Ip}, ?FAILS_IP}, {{Name, Ip}, ?FAILS_BOTH}, {{name, Name}, ?FAILS_NAME}].

wait(Name, Ip, #{fails := F}) ->
    Now = now_s(),
    lists:max([0 | [?WINDOW_S - (Now - T) || {K, Max} <- keys(Name, Ip), {N, T} <- [maps:get(K, F, {0, 0})], N >= Max, Now - T < ?WINDOW_S]]).

fail(Name, Ip, #{fails := F} = S) ->
    Now = now_s(),
    S#{fails := lists:foldl(fun({K, _}, A) -> case A of #{K := {N, T}} when Now - T < ?WINDOW_S -> A#{K := {N + 1, T}}; _ -> A#{K => {1, Now}} end end, F, keys(Name, Ip))}.

%% -- files -----------------------------------------------------------------------------------

file() -> filename:join(rse_cfg:get(data_dir), "users.json").

save(#{users := Us, links := Ls} = S) ->
    Tmp = file() ++ ".tmp",
    ok = file:write_file(Tmp, <<>>), ok = file:change_mode(Tmp, 8#600),
    ok = file:write_file(Tmp, json:encode(#{users => maps:map(fun(_, V) -> to_json(V) end, Us), links => maps:map(fun(_, V) -> to_json(V) end, Ls)})),
    ok = file:rename(Tmp, file()),
    S.

to_json(M) -> maps:map(fun(K, V) when K =:= salt; K =:= hash -> base64:encode(V); (_, V) -> V end, M).
from_json(M) ->
    maps:from_list([case {K, V} of
        {<<"salt">>, _} -> {salt, base64:decode(V)};
        {<<"hash">>, _} -> {hash, base64:decode(V)};
        {<<"role">>, _} -> {role, role(V)};
        {<<"what">>, <<"reset">>} -> {what, reset};
        {<<"what">>, _} -> {what, role(V)};
        _ -> {binary_to_existing_atom(K), V}
    end || K := V <- M]).
role(<<"admin">>) -> admin;
role(<<"user">>) -> user.

write_audit(What, Ip, M) ->
    F = filename:join(rse_cfg:get(data_dir), "audit-" ++ binary_to_list(binary:part(rse_text:today(), 0, 7)) ++ ".jsonl"),
    New = not filelib:is_regular(F),
    At = list_to_binary(calendar:system_time_to_rfc3339(now_s(), [{offset, "Z"}])),
    R = file:write_file(F, [json:encode(M#{at => At, what => What, ip => case Ip of none -> null; _ -> Ip end}), "\n"], [append]),
    New andalso file:change_mode(F, 8#600),
    R =:= ok orelse logger:warning("[rse_users] audit not kept: ~p", [R]).

old_audits() ->
    Oldest = "audit-" ++ binary_to_list(binary:part(rse_text:day(now_s() - 31 * 86_400 * rse_cfg:get(audit_months)), 0, 7)) ++ ".jsonl",
    [file:delete(F) || F <- filelib:wildcard(filename:join(rse_cfg:get(data_dir), "audit-????-??.jsonl")), filename:basename(F) < Oldest].

random() -> base64:encode(crypto:strong_rand_bytes(32), #{mode => urlsafe, padding => false}).
hash(X) -> base64:encode(crypto:hash(sha256, X)).
now_s() -> erlang:system_time(second).
