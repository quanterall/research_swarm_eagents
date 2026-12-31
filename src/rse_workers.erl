%% rse_workers.erl
%% The processes that make the requests the Safety Validator approved: at most `workers`
%% at once on the node, the rest waiting in order. Each one takes its turn at the host
%% (rse_gate), makes the request (rse_fetch), gives the answer to the task's source
%% (rse_source) and the records to the job, and tells the unit what became of it. One
%% that crashes has failed its task, not its unit.
-module(rse_workers).
-behaviour(gen_server).
-export([start_link/0, run/4, stats/0, forget/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

run(Unit, Job, Src, Task) -> gen_server:cast(?MODULE, {run, {Unit, Job, Src, Task}}).
stats() -> gen_server:call(?MODULE, stats).
%% a job that ended: its waiting requests dropped, its running ones stopped
forget(Job) -> gen_server:cast(?MODULE, {forget, Job}).

init([]) -> {ok, #{queue => queue:new(), running => #{}}}.

handle_call(stats, _From, #{queue := Q, running := R} = S) ->
    {reply, #{running => map_size(R), waiting => queue:len(Q)}, S}.

handle_cast({run, J}, #{queue := Q} = S) -> {noreply, next(S#{queue := queue:in(J, Q)})};
handle_cast({forget, Job}, #{queue := Q, running := R} = S) ->
    [exit(P, kill) || _ := {P, {_, J, _, _}} <- R, J =:= Job],
    {noreply, S#{queue := queue:filter(fun({_, J, _, _}) -> J =/= Job end, Q)}}.

handle_info({'DOWN', Ref, process, _, Why}, #{running := R} = S) ->
    case maps:take(Ref, R) of
        {{_, {Unit, _, _, #{id := Id}}}, R1} ->
            _ = case Why of
                normal -> ok;
                killed -> ok;
                _ -> logger:warning("[rse_workers] ~s task ~p: ~0P", [Unit, Id, Why, 30]),
                     tell(Unit, Id, {error, worker_crashed})
            end,
            {noreply, next(S#{running := R1})};
        error -> {noreply, S}
    end;
handle_info(_, S) -> {noreply, S}.

next(#{queue := Q, running := R} = S) ->
    case map_size(R) < rse_cfg:get(workers) andalso queue:out(Q) of
        {{value, {Unit, Job, Src, #{id := Id} = T} = J}, Q1} ->
            {Pid, Ref} = spawn_monitor(fun() -> tell(Unit, Id, kept(Unit, Job, Src, T)) end),
            next(S#{queue := Q1, running := R#{Ref => {Pid, J}}});
        _ -> S
    end.

%% No sim_ns in the sample: results come in any order, and none is older than another.
tell(Unit, Id, Outcome) ->
    case ese:whereis(Unit) of
        undefined -> ok;
        P -> gen_server:cast(P, {telemetry, #{result => {Id, Outcome}}})
    end.

%% what came of it, in the job's history too
kept(Unit, Job, Src, #{url := Url} = T) ->
    T0 = erlang:monotonic_time(millisecond),
    Out = work(Unit, Job, Src, T),
    rse_history:request(Job, Src, Url, erlang:monotonic_time(millisecond) - T0, maps:get(attempt, T, 1), Out),
    Out.

work(Unit, Job, Src, #{url := Url} = T) ->
    {_, Host} = rse_rules:host(Url),
    case rse_job:context(Job) of
        none -> {error, job_ended};
        Ctx ->
            Opts = maps:merge(maps:with([allow, deny], Ctx), maps:with([trusted, headers, timeout_ms], T)),
            case maps:get(robots, T, false) andalso not rse_gate:robots(Url, maps:with([allow, deny], Opts)) of
                true -> {error, robots_disallow};
                false ->
                    case rse_gate:wait(Host) of
                        {busy, Ms} -> {retry, Ms, host_busy};
                        ok -> answer(rse_fetch:get(Url, Opts), Host, Unit, Job, Src, T, Ctx)
                    end
            end
    end.

answer({ok, #{status := 200} = R}, _Host, Unit, Job, Src, T, Ctx) ->
    case Src:handle(T, R, Ctx) of
        {ok, Recs, Tasks} -> {ok, rse_job:add(Job, Unit, Recs), Tasks};
        {retry, Why} -> {retry, backoff(T), Why};
        {error, _} = E -> E
    end;
answer({ok, #{status := C, headers := H}}, Host, _, _, _, T, _) when C =:= 429; C >= 500 ->
    Ms = max(backoff(T), retry_after(H)),
    %% with another address to try, only this host is left alone
    rse_gate:pause(Host, Ms),
    {retry, case T of #{alts := [_ | _]} -> 0; _ -> Ms end, {http, C}};
answer({ok, #{status := C}}, _, _, _, _, _, _) -> {error, {http, C}};
answer({error, Why}, _, _, _, _, T, _)
  when Why =:= timeout; Why =:= closed; Why =:= request_failed; Why =:= econnrefused; Why =:= econnreset;
       Why =:= etimedout; Why =:= ehostunreach; Why =:= enetunreach ->
    {retry, backoff(T), Why};
answer({error, _} = E, _, _, _, _, _, _) -> E.

backoff(#{attempt := A}) -> rse_cfg:get(retry_base_ms) bsl (A - 1).

%% in seconds (a date is taken as no word at all), at most ten minutes
retry_after(#{<<"retry-after">> := V}) ->
    case string:to_integer(V) of
        {N, <<>>} when is_integer(N), N > 0 -> min(N, 600) * 1000;
        _ -> 0
    end;
retry_after(_) -> 0.
