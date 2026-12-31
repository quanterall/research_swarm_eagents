%% rse_unit.erl
%% A unit of a research job: one line of enquiry (a query to one source, a batch of
%% web sites), an entity eSE owns like any other (ese_entity).
%%
%% Its state is a queue of tasks, each one outbound request, and what became of them.
%% After each clock step it proposes the next ones; its one actuation, `request`, is
%% decided by the Safety Validator (rse_rules) and only then handed to a worker
%% (rse_workers). The worker's result comes back as telemetry: how many records it gave
%% (they go to the job, rse_job), and the tasks that follow from it (a next page, a
%% search's results). A task that failed for a passing reason is tried again later, at
%% the task's next address when it has several; one whose worker never answered goes back
%% to the queue. The unit is done when nothing is queued or in flight, or the job's requests
%% are spent: they are one pot (an atomic counter) that all its units draw from, so a unit
%% with much to ask is not held to an equal share, and never more are made than were given.
%%
%% As an ese_agent it gives an eagent owner, when the node has them, its figures.
-module(rse_unit).
-behaviour(ese_entity).
-behaviour(ese_agent).

-export([init/1, telemetry/2, fault/2, limits/1, severity/1, valid/1, actions/0, validator_route/0,
         validator_state/1, start_action/5, action_rejected/4, hold/1, advance/3, step_actions/2, report/2,
         summary/1, physics_state/1, limit_defaults/0, aggregate0/0, aggregate_merge/2, cluster_goal/2,
         procedures/0, plural/0, incident_prompt/2, incident_rules/1]).
-export([profile/1, readings/2, api_command/3]).

-define(MS, 1_000_000).
-define(LOST_MS, 1_800_000).                     %% a worker that has not answered by then never will (a task may say longer: lost_ms)
-define(COUNTS, [requests, records, failed, refused, retried, queued, inflight]).

%% Spec: #{id, job, source (its module), unit (the source's), pot, parallel, allow, deny}
init(#{job := Job, source := Src, unit := Unit} = Spec) ->
    D = #{job => Job, source => Src, db => maps:get(db, Unit, <<>>), label => maps:get(label, Unit, <<>>), now => maps:get(sim_ns, Spec, 0),
          pot => maps:get(pot, Spec), parallel => maps:get(parallel, Spec, 2),
          allow => maps:get(allow, Spec, []), deny => maps:get(deny, Spec, []),
          queue => [], inflight => #{}, next => 1, seen => #{}, used => 0, waits => 0,
          records => 0, failed => 0, refused => 0, retried => 0, errors => #{}},
    {ok, enqueue(Src:start(Unit), D)}.

%% New tasks at the end of the queue; an address already asked for is not asked again.
enqueue(Tasks, D) ->
    lists:foldl(fun(#{url := U} = T, #{seen := Seen, next := N, queue := Q} = A) ->
                    H = erlang:phash2(U, 1 bsl 32),
                    case is_map_key(H, Seen) of
                        true -> A;
                        false -> A#{seen := Seen#{H => true}, next := N + 1,
                                    queue := Q ++ [T#{id => N, attempt => 1, not_before => 0}]}
                    end
                end, D, Tasks).

%% A worker's result: #{result => {TaskId, Outcome}}, Outcome
%% {ok, NewRecords, Tasks} | {retry, AfterMs, Why} | {error, Why}
telemetry(#{result := {Id, Outcome}}, #{inflight := In} = D) ->
    case maps:take(Id, In) of
        {{Task, _Since}, In1} -> outcome(Outcome, Task, D#{inflight := In1});
        error -> D                               %% given up on already
    end;
telemetry(_, D) -> D.

outcome({ok, N, Tasks}, _Task, #{records := R} = D) ->
    enqueue(Tasks, D#{records := R + N});
%% the host's turn was too far away: nothing was asked, so it costs neither a request nor an attempt
outcome({retry, After, host_busy}, Task, #{queue := Q, now := Now, used := U, waits := W} = D) ->
    atomics:add(maps:get(pot, D), 1, 1),
    D#{queue := Q ++ [Task#{not_before := Now + After * ?MS}], used := U - 1, waits := W + 1};
outcome({retry, After, Why}, #{attempt := A} = Task, D) ->
    case A >= rse_cfg:get(max_attempts) of
        true -> outcome({error, Why}, Task, D);
        false -> again(Task, After, note({retried, Why}, D))
    end;
outcome({error, Why}, Task, #{failed := F} = D) ->
    %% the same thing from elsewhere, when the source knows where
    enqueue([T || #{otherwise := T} <- [Task]], note(Why, D#{failed := F + 1})).

again(#{attempt := A} = Task, After, #{queue := Q, now := Now, retried := R} = D) ->
    D#{queue := Q ++ [(rotate(Task))#{attempt := A + 1, not_before := Now + After * ?MS}], retried := R + 1}.

%% the same request at the task's next address (a mirror)
rotate(#{url := U, alts := [Next | Rest]} = T) -> T#{url := Next, alts := Rest ++ [U]};
rotate(T) -> T.

note(Why, #{errors := E} = D) ->
    K = rse_text:to_bin(Why),
    case is_map_key(K, E) orelse map_size(E) < 20 of
        true -> D#{errors := maps:update_with(K, fun(N) -> N + 1 end, 1, E)};
        false -> D
    end.

%% drills: every request in progress lost
fault(lose_workers, #{inflight := In} = D) -> D#{inflight := maps:map(fun(_, {T, _}) -> {T, 0} end, In)};
fault(_, D) -> D.

limits(#{failed := F, used := U}) -> [failing || F >= maps:get(failing_min, ese_limits:get()), 2 * F > U].
severity(_) -> warning.
valid(#{used := U}) -> U >= 0.

actions() -> [request].
validator_route() -> entity.                     %% units decide nothing together

validator_state(#{inflight := In} = D) ->
    (maps:with([used, parallel, allow, deny], D))#{left => left(D), inflight => map_size(In),
                                                          allow_private => rse_cfg:get(allow_private)}.

start_action(#{decision := approved}, request, #{task := #{id := Id} = T}, #{id := Unit, sim_ns := Now},
             #{queue := Q, inflight := In, used := U, source := Src, job := Job} = D) ->
    %% taken here, at once for all units: two approved on the same last request, one gets it
    case atomics:sub_get(maps:get(pot, D), 1, 1) of
        Left when Left >= 0 ->
            rse_workers:run(Unit, Job, Src, T),
            D#{queue := drop(Id, Q), inflight := In#{Id => {T, Now}}, used := U + 1};
        _ ->
            atomics:add(maps:get(pot, D), 1, 1),
            D
    end.

left(#{pot := P}) -> max(0, atomics:get(P, 1)).

%% refused by a rule: not asked again; by a validator that could not answer: later
action_rejected(#{sim_ns := Now}, #{payload := #{task := #{id := Id} = T}}, Reasons, #{queue := Q} = D) ->
    case lists:member(validator_unavailable, Reasons) of
        true -> D#{queue := drop(Id, Q) ++ [T#{not_before := Now + 1000 * ?MS}]};
        false -> enqueue([O || #{otherwise := O} <- [T]],
                         note({refused, hd(Reasons)}, D#{queue := drop(Id, Q), refused := maps:get(refused, D) + 1}))
    end.

drop(Id, Q) -> [T || #{id := I} = T <- Q, I =/= Id].

%% safe hold: nothing new is asked for; what is in progress may still answer
hold(D) -> D.

advance(_Ctx, To, #{inflight := In} = D) ->
    Lost = [{Id, T} || Id := {T, Since} <- In, To - Since > maps:get(lost_ms, T, ?LOST_MS) * ?MS],
    {ok, lists:foldl(fun({Id, T}, A) ->
                         outcome({retry, 0, worker_lost}, T, A#{inflight := maps:remove(Id, maps:get(inflight, A))})
                     end, D#{now := To}, Lost)}.

%% The next requests: only while its job's goal is to collect.
step_actions(#{id := Unit, sim_ns := Now, objective := #{goal_type := collect}},
             #{queue := Q, inflight := In, used := U, waits := W, parallel := P} = D) ->
    Ready = [T || #{not_before := NB} = T <- Q, NB =< Now],
    [#{procedure => <<"collect">>, version => 1, type => request, payload => #{task => T},
       key => iolist_to_binary(io_lib:format("~s/~p/~p/~p/~p", [Unit, Id, A, U, W]))}
     || #{id := Id, attempt := A} = T <- lists:sublist(Ready, max(0, min(P - map_size(In), left(D))))];
step_actions(_, _) -> [].

done(#{queue := Q, inflight := In} = D) -> map_size(In) =:= 0 andalso (Q =:= [] orelse left(D) =:= 0).

%% after each step: its figures, to its job and in its manager's aggregate
report(#{id := Id}, #{job := Job} = D) ->
    rse_job:progress(Job, Id, summary(D)),
    counts(D).

counts(#{queue := Q, inflight := In} = D) ->
    (maps:with([records, failed, refused, retried], D))#{requests => maps:get(used, D), queued => length(Q),
                                                         inflight => map_size(In)}.

summary(D) ->
    maps:merge(counts(D), #{source => maps:get(source, D), db => maps:get(db, D), label => maps:get(label, D), errors => maps:get(errors, D),
                            done => done(D)}).
physics_state(D) -> counts(D).

limit_defaults() -> #{failing_min => 5}.
aggregate0() -> maps:from_keys(?COUNTS, 0).
aggregate_merge(A, B) -> #{K => maps:get(K, A, 0) + maps:get(K, B, 0) || K <- ?COUNTS}.
cluster_goal(Goal, _) -> Goal.
procedures() -> [].
plural() -> "research units".

incident_prompt(Mgr, #{n := N, degraded := D} = Agg) ->
    iolist_to_binary(io_lib:format(
        "In a web research job (~s), ~p of ~p collecting units have most of their requests failing. Totals: ~0p. "
        "In two sentences: the likely cause, and what the operator should check.",
        [Mgr, D, N, maps:with(?COUNTS, Agg)])).
incident_rules(#{n := N, degraded := D}) ->
    iolist_to_binary(io_lib:format("~p of ~p units have most of their requests failing: their errors are in the "
                                   "job's units.", [D, N])).

%% -- ese_agent --------------------------------------------------------------------

profile(#{id := Id, source := Src} = Spec) ->
    M = fun(N, Desc) -> #{<<"name">> => N, <<"unit">> => <<"count">>, <<"description">> => Desc} end,
    #{owner_of => [<<"research unit ">>, Id], name => <<"Research unit ", Id/binary>>,
      description => iolist_to_binary(["Collects from ", atom_to_list(Src), ": ",
                                       maps:get(label, maps:get(unit, Spec), <<>>)]),
      metrics => [M(<<"requests">>, <<"requests made">>), M(<<"records">>, <<"new records found">>),
                  M(<<"failed">>, <<"requests failed">>), M(<<"queued">>, <<"requests waiting">>)],
      manual => <<"\n\nThe device API: GET /status; POST /commands with {\"type\": \"safe_hold\"} (stop asking) or "
                  "{\"type\": \"resume\"}.">>}.
readings(_Ctx, D) -> #{atom_to_binary(K) => V || K := V <- counts(D)}.
api_command(_, _, _) -> {error, <<"type must be safe_hold or resume">>}.
