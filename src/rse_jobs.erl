%% rse_jobs.erl
%% The service's jobs: taking them, at most `max_jobs` running at once and the rest in
%% order, and after a restart the unfinished ones again; a monitored job whenever its next
%% round is due. It also keeps eSE's clock going,
%% and takes a finished phase's units out of eSE between two steps of that clock.
-module(rse_jobs).
-behaviour(gen_server).
-export([start_link/0, submit/1, submit/2, list/0, list/1, owner/1, busy/1, get/1, order/2, retire/1, reap/1, valid_id/1]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-define(FINAL, [<<"done">>, <<"needs_review">>, <<"stopped">>, <<"failed">>]).

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

%% The owner's request (decoded JSON): {ok, Id} | {error, [Why]}
submit(Json) -> submit(Json, none).

%% Owner: the id of an account (rse_users) whose limits hold, {admin, Id} for one without, or none, the operator
submit(Json, Owner) ->
    case rse_plan:normalise(Json) of
        {ok, #{until := U}} ->
            case U < rse_text:today() of
                true -> {error, [<<"until is in the past">>]};
                false -> gen_server:call(?MODULE, {submit, Json, Owner})
            end;
        {ok, _} -> gen_server:call(?MODULE, {submit, Json, Owner});
        E -> E
    end.

list() -> list(all).
%% those of one account, or all
list(Owner) -> gen_server:call(?MODULE, {list, Owner}, 30_000).

%% Whose a job is, an account's id or none (the operator's), stands in a file beside it that is never written again.
owner(Id) -> case file:read_file(filename:join(rse_job:dir(Id), "owner")) of {ok, B} -> B; {error, enoent} -> none end.

%% has this account as many jobs queued or at work as it may?
busy(Owner) -> length([1 || #{<<"status">> := St} <- list(Owner), at_work(St)]) >= maps:get(active, rse_cfg:get(user_limits)).
at_work(St) -> not lists:member(St, [<<"waiting">> | ?FINAL]).

%% {ok, Status} | {error, not_found}
get(Id) -> gen_server:call(?MODULE, {get, Id}).
order(Id, What) ->
    R = gen_server:call(?MODULE, {order, Id, What}, 60_000),
    _ = R =:= ok andalso rse_history:add(Id, order, #{order => What}),
    R.

valid_id(Id) -> re:run(Id, <<"^r[0-9]{8}-[0-9a-f]{8}$">>, [{capture, none}, dollar_endonly]) =:= match.

%% A job's entities and managers, to be taken out of eSE; its workers now.
retire(Job) ->
    ets:insert(rse_retired, [{K, Id} || {_, K, Id} <- ets:take(rse_live, Job)]),
    rse_workers:forget(Job).

%% eSE's clock calls this after each step, while time waits: no step is asking an owner
%% that ends here.
reap(_SimNs) ->
    [case O of
         {mgr, Id} ->
             _ = case ese_mgr:whereis(Id) of
                 P when is_pid(P) -> supervisor:terminate_child(ese_mgr_sup:name(ese:partition(Id)), P);
                 _ -> ok
             end,
             ets:delete(ese_managers, Id), ets:delete(ese_mgr_epochs, Id);
         {entity, Id} ->
             try gen_server:stop(ese:whereis(Id), normal, 5000) catch _:_ -> ok end,
             ese:forget(Id), ets:delete(ese_quarantine, Id)
     end || O <- lists:reverse(lists:sort(ets:tab2list(rse_retired))), ets:delete_object(rse_retired, O)],
    ok.

%% -- gen_server --------------------------------------------------------------------------

init([]) ->
    ok = filelib:ensure_path(filename:join(rse_cfg:get(data_dir), "jobs")),
    {ok, Names} = file:list_dir(filename:join(rse_cfg:get(data_dir), "jobs")),
    Old = lists:sort([{maps:get(<<"created">>, J), Id, St, J} || N <- Names, Id <- [unicode:characters_to_binary(N)], valid_id(Id),
                                                          {ok, #{<<"status">> := St} = J} <- [rse_job:read(Id)],
                                                          not lists:member(St, ?FINAL)]),
    self() ! tick,
    {ok, next(clock(#{queue => [Id || {_, Id, St, _} <- Old, St =/= <<"waiting">>], running => #{}, clock => none,
                      waiting => maps:from_list([{Id, due(J)} || {_, Id, <<"waiting">>, J} <- Old])}))}.

%% when a waiting job goes on; never while its owner has paused it
due(#{<<"paused">> := true}) -> paused;
due(#{<<"due">> := D}) when is_integer(D) -> D;
due(_) -> 0.

%% eSE's time is wall time here, so a clock started again is never behind its entities.
clock(S) ->
    _ = ese_run:stop_clock(),
    Step = rse_cfg:get(step_ms) * 1_000_000,
    {ok, Pid} = ese_run:start_clock(#{run_id => <<"research">>, mode => realtime, step_ns => Step,
                                      start_ns => erlang:system_time(nanosecond) div Step * Step,
                                      on_step => [{?MODULE, reap, []}]}),
    ok = ese_clock:run(),
    S#{clock := erlang:monitor(process, Pid)}.

handle_call({submit, Json, Owner}, _From, S) ->
    case over(Json, Owner, S) of
        [] -> submitted(Json, case Owner of {admin, O} -> O; _ -> Owner end, S);
        Why -> {reply, {error, Why}, S}
    end;
handle_call({list, Owner}, _From, S) -> {reply, listed(Owner, S), S};
handle_call({get, Id}, _From, S) -> {reply, view(Id, S), S};
handle_call({order, Id, What}, _From, #{waiting := W} = S) when is_map_key(Id, W) ->
    {ok, J} = rse_job:read(Id),
    Put = fun(J1) -> ok = rse_job:write(filename:join(rse_job:dir(Id), "job.json"), json:encode(J1)), J1 end,
    case What of
        run -> {reply, ok, next(S#{waiting := maps:remove(Id, W), queue := maps:get(queue, S) ++ [Id]})};
        stop -> Put(J#{<<"status">> := stopped, <<"due">> := null}), {reply, ok, S#{waiting := maps:remove(Id, W)}};
        _ -> {reply, ok, S#{waiting := W#{Id := due(Put(J#{<<"paused">> => What =:= pause}))}}}
    end;
handle_call({order, _, run}, _From, S) -> {reply, {error, not_now}, S};
%% the report of a finished job written again, from what it has; the one there is kept in earlier/N
%% (or only checked again, as it is)
handle_call({order, Id, What}, _From, #{queue := Q, running := R} = S) when What =:= rewrite; What =:= check ->
    Busy = lists:member(Id, Q) orelse lists:keymember(Id, 1, maps:values(R)),
    case rse_job:read(Id) of
        error -> {reply, {error, not_found}, S};
        {ok, #{<<"status">> := St} = J} ->
            case not Busy andalso lists:member(St, ?FINAL) andalso not is_map_key(<<"every">>, J) andalso is_map_key(<<"plan">>, J)
                 andalso (What =:= rewrite orelse (maps:get(<<"level">>, J, none) =:= <<"study">> andalso filelib:is_regular(filename:join(rse_job:dir(Id), "report.md")))) of
                true ->
                    _ = What =:= rewrite andalso (ok = rse_job:keep_report(Id)),
                    ok = rse_job:write(filename:join(rse_job:dir(Id), "job.json"), json:encode(J#{<<"status">> := queued, <<"rewrite">> => true, <<"check">> => What =:= check})),
                    {reply, ok, next(S#{queue := Q ++ [Id]})};
                false -> {reply, {error, not_now}, S}
            end
    end;
handle_call({order, Id, What}, _From, #{running := R, queue := Q} = S) ->
    case {[P || _ := {I, P} <- R, I =:= Id], lists:member(Id, Q), What} of
        {[P], _, _} -> {reply, try rse_job:order(P, What) catch exit:_ -> {error, not_now} end, S};
        {[], true, stop} ->
            {ok, J} = rse_job:read(Id),
            ok = file:write_file(filename:join(rse_job:dir(Id), "job.json"), json:encode(J#{<<"status">> => stopped})),
            {reply, ok, S#{queue := lists:delete(Id, Q)}};
        {[], true, _} -> {reply, {error, not_now}, S};
        _ -> {reply, case view(Id, S) of {ok, _} -> {error, not_now}; E -> E end, S}
    end.

handle_cast(_, S) -> {noreply, S}.

handle_info({'DOWN', Ref, process, _, _}, #{clock := Ref} = S) -> {noreply, clock(S)};
handle_info({'DOWN', Ref, process, _, Why}, #{running := R} = S) ->
    case maps:take(Ref, R) of
        {{Id, _}, R1} ->
            _ = Why =:= normal orelse crashed(Id, Why),
            {noreply, next(wait(Id, S#{running := R1}))};
        error -> {noreply, S}
    end;
handle_info(tick, #{waiting := W, queue := Q} = S) ->
    erlang:send_after(rse_cfg:get(watch_tick_ms), self(), tick),
    Now = erlang:system_time(second),
    Due = [Id || {_, Id} <- lists:sort([{D, Id} || Id := D <- W, is_integer(D), D =< Now])],
    {noreply, next(S#{waiting := maps:without(Due, W), queue := Q ++ Due})};
handle_info(_, S) -> {noreply, S}.

%% a monitored job between two rounds
wait(Id, #{waiting := W} = S) ->
    case rse_job:read(Id) of
        {ok, #{<<"status">> := <<"waiting">>} = J} -> S#{waiting := W#{Id => due(J)}};
        _ -> S
    end.

%% A job that crashed is failed, with its records on disk; only a monitored one is tried again.
crashed(Id, Why) ->
    logger:error("[rse_jobs] ~s ended: ~0P", [Id, Why, 40]),
    retire(Id),
    ets:delete(rse_context, Id),
    case rse_job:read(Id) of
        {ok, J} -> rse_job:write(filename:join(rse_job:dir(Id), "job.json"), json:encode(again(J)));
        error -> ok
    end.

%% a monitored job goes on at the next due time; the round is taken up again then
again(#{<<"every">> := E, <<"began">> := B} = J) ->
    Due = rse_watch:due(E, B, erlang:system_time(second)),
    case rse_watch:over(Due, #{until => U || #{<<"until">> := U} <- [J]}) of
        true -> J#{<<"status">> => failed};
        false -> J#{<<"status">> => waiting, <<"due">> => Due, <<"notes">> => lists:uniq(maps:get(<<"notes">>, J, []) ++ [<<"A round failed; see the node's log.">>])}
    end;
again(J) -> J#{<<"status">> => failed}.

next(#{queue := [Id | Q], running := R} = S) ->
    case map_size(R) < rse_cfg:get(max_jobs) of
        false -> S;
        true ->
            case supervisor:start_child(rse_job_sup, [Id]) of
                {ok, Pid} -> next(S#{queue := Q, running := R#{erlang:monitor(process, Pid) => {Id, Pid}}});
                {error, Why} -> crashed(Id, Why), next(wait(Id, S#{queue := Q}))
            end
    end;
next(S) -> S.

submitted(Json, Owner, #{queue := Q} = S) ->
    {{Y, M, D}, _} = calendar:universal_time(),
    Id = iolist_to_binary(io_lib:format("r~4..0b~2..0b~2..0b-~s", [Y, M, D, binary:encode_hex(crypto:strong_rand_bytes(4), lowercase)])),
    ok = filelib:ensure_path(rse_job:dir(Id)),
    %% first, so that there is never a job with an owner and no word of it
    _ = Owner =:= none orelse (ok = file:write_file(filename:join(rse_job:dir(Id), "owner"), Owner)),
    ok = file:write_file(filename:join(rse_job:dir(Id), "job.json"),
                         json:encode(#{id => Id, status => queued, topic => maps:get(<<"topic">>, Json), request => Json,
                                       created => erlang:system_time(second), records => 0})),
    {reply, {ok, Id}, next(S#{queue := Q ++ [Id]})}.

listed(Owner, S) ->
    {ok, Names} = file:list_dir(filename:join(rse_cfg:get(data_dir), "jobs")),
    L = [(maps:without([<<"units">>, <<"request">>, <<"plan">>, <<"finished_units">>], V))#{<<"owner">> => case O of none -> null; _ -> O end}
         || N <- Names, Id <- [unicode:characters_to_binary(N)], valid_id(Id), O <- [owner(Id)], Owner =:= all orelse O =:= Owner, {ok, V} <- [view(Id, S)]],
    lists:sort(fun(#{<<"created">> := A}, #{<<"created">> := B}) -> A >= B end, L).

%% why this account may not begin another job now; counted here, where jobs are taken one after another
over(Json, Owner, S) when is_binary(Owner) ->
    #{active := A, watching := W, per_day := D} = rse_cfg:get(user_limits),
    L = listed(Owner, S),
    Since = erlang:system_time(second) - 86_400,
    N = fun(F) -> length(lists:filter(F, L)) end,
    [iolist_to_binary(io_lib:format(F, [Max])) || {true, F, Max} <- [
        {N(fun(#{<<"status">> := St}) -> at_work(St) end) >= A, "you have ~b jobs at work already, the most at once: wait for one, or stop it", A},
        {N(fun(#{<<"created">> := C}) -> C > Since end) >= D, "you have begun ~b jobs in 24 hours, the most in a day", D},
        {is_map_key(<<"every">>, Json) andalso N(fun(J) -> is_map_key(<<"every">>, J) andalso not lists:member(maps:get(<<"status">>, J), ?FINAL) end) >= W,
         "you have ~b jobs that look again already, the most at once", W}]];
over(_, _, _) -> [].

%% as JSON reads it, from the running job or from the disk
view(Id, #{running := R}) ->
    Disk = fun() -> case rse_job:read(Id) of {ok, J} -> {ok, J}; error -> {error, not_found} end end,
    case [P || _ := {I, P} <- R, I =:= Id] of
        [P] -> try {ok, json:decode(iolist_to_binary(json:encode(rse_job:status(P))))} catch exit:_ -> Disk() end;
        [] -> Disk()
    end.
