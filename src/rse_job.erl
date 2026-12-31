%% rse_job.erl
%% One research job: plan, collect, enrich, report; for a study: plan, collect, rank, read
%% (the best papers in full, in a few rounds: some texts cannot be had), report. Each collecting phase is a cluster of
%% units in eSE under a manager of its own (ese_mgr), started by a goal; the phase ends
%% when every unit is done, the job has the records it may have, or its owner stops it.
%%
%% On disk, in <data_dir>/jobs/<id>: job.json (the request, the plan, the state),
%% records.log (every record as it came, a JSON line each), and at the end records.json,
%% records.csv and report.md. A job cut short by a restart goes on from there: its records
%% are read back, the units that had finished are not run again.
%%
%% Its owner may have the report of a finished job written again (`rewrite`, after a change in how
%% reports are written): nothing is searched, and no paper fetched; the one before is in earlier/N.
%% Or have it checked again as it is (`check`), after it was put right by hand. A study whose report does
%% not pass its last check (rse_final) ends as `needs_review`, not `done`; `review` says what was found.
%%
%% A monitored job (rse_watch) ends each round as `waiting`, and rse_jobs starts it again when
%% the next is due. A round that failed is taken up again then, not skipped.
-module(rse_job).
-behaviour(gen_server).
-export([start_link/1, add/3, progress/3, context/1, status/1, order/2, dir/1, read/1, write/2, keep_report/1]).
-export([init/1, handle_continue/2, handle_call/3, handle_cast/2, handle_info/2, terminate/2]).

-define(CHECK_MS, 2000).
-define(ROUNDS, 5).
%% the states in which units are at work
-define(FOLLOW_REQUESTS, 16).
-define(ASKING(St), (St =:= collecting orelse St =:= following orelse St =:= enriching orelse St =:= reading)).

start_link(Id) -> gen_server:start_link(?MODULE, Id, []).

%% A worker's records; how many were new to the job.
add(_Id, _Unit, []) -> 0;
add(Id, Unit, Recs) -> gen_server:call(pid(Id), {add, Unit, Recs}, 60_000).

progress(Id, Unit, Summary) ->
    case ets:lookup(rse_context, Id) of
        [{_, Pid, _}] -> gen_server:cast(Pid, {progress, Unit, Summary});
        [] -> ok
    end.

context(Id) -> case ets:lookup(rse_context, Id) of [{_, _, C}] -> C; [] -> none end.
status(Pid) -> gen_server:call(Pid, status).
order(Pid, What) when What =:= stop; What =:= pause; What =:= resume -> gen_server:call(Pid, What, 60_000).

pid(Id) -> [{_, Pid, _}] = ets:lookup(rse_context, Id), Pid.

dir(Id) -> filename:join([rse_cfg:get(data_dir), "jobs", binary_to_list(Id)]).

read(Id) ->
    case file:read_file(filename:join(dir(Id), "job.json")) of
        {ok, B} -> try {ok, #{} = json:decode(B)} catch _:_ -> error end;
        _ -> error
    end.

%% -- gen_server ---------------------------------------------------------------------

init(Id) ->
    process_flag(trap_exit, true),
    {ok, #{<<"request">> := Req} = J} = read(Id),
    {ok, Spec} = rse_plan:normalise(maps:get(<<"plan">>, J, Req)),
    File = filename:join(dir(Id), "records.log"),
    Now = erlang:system_time(second),
    W = watch(Spec, J, Now),
    New = case J of #{<<"round_done">> := true} -> true; _ -> false end,
    {Before, Set0} = replay(File, W, graded_before(Id)),
    Rewrite = maps:get(<<"rewrite">>, J, false) =:= true,
    Set = case Rewrite of true -> studied_before(Id, Set0); false -> Set0 end,
    {ok, Log} = file:open(File, [append, raw, binary]),
    {ok, _} = timer:send_interval(?CHECK_MS, check),
    S = #{id => Id, request => Req, spec => Spec, planned => is_map_key(<<"plan">>, J), created => maps:get(<<"created">>, J),
          run => maps:get(<<"run">>, J, 0) + 1, finished => case New of true -> []; false -> maps:get(<<"finished_units">>, J, []) end,
          notes => case New of true -> []; false -> maps:get(<<"notes">>, J, []) end, watch => W, before => Before,
          %% a round may add as many as the request says to what was there
          cap => rse_records:size(Before) + maps:get(max_records, Spec), log => Log, set => Set, status => planning, paused => false,
          rewrite => Rewrite, check => maps:get(<<"check">>, J, false) =:= true, review => maps:get(<<"review">>, J, []), pot => atomics:new(1, []), mgr => none, units => case Rewrite of true -> units_before(J); false -> #{} end, gave => gave_before(J, Rewrite), live => #{}, helper => none, round => 0, tried => [], followed => false, stopped => false, limit => false},
    {ok, save(context_set(S)), {continue, case Rewrite of true -> report; false -> plan end}}.

%% the units as job.json tells of them, for the report's account of how it was collected
units_before(J) ->
    maps:from_list([{I, (maps:from_list([{binary_to_existing_atom(K), V} || K := V <- U]))#{source := binary_to_existing_atom(maps:get(<<"source">>, U))}}
                    || {I, U} <- lists:enumerate(maps:get(<<"units">>, J, []))]).
gave_before(_, false) -> #{};
gave_before(J, true) -> maps:from_list([{I, maps:get(<<"records">>, U, 0)} || {I, U} <- lists:enumerate(maps:get(<<"units">>, J, []))]).

%% what the last writing added to the notes on the papers read (records.json is the whole of it)
studied_before(Id, Set) ->
    try
        {ok, B} = file:read_file(filename:join(dir(Id), "records.json")),
        Was = maps:from_list([{A, S} || #{<<"study">> := #{} = S, <<"aliases">> := As} <- json:decode(B), A <- As]),
        rse_records:put([R#{study := S} || #{study := _, aliases := As} = R <- rse_records:list(Set), S <- lists:sublist([X || A <- As, {ok, X} <- [maps:find(A, Was)]], 1)], Set)
    catch _:_ -> Set end.

%% the report as it is, put aside before another is written
keep_report(Id) ->
    Dir = dir(Id),
    N = length(filelib:wildcard(filename:join([Dir, "earlier", "*"]))) + 1,
    To = filename:join([Dir, "earlier", integer_to_list(N)]),
    ok = filelib:ensure_path(To),
    [{ok, _} = file:copy(From, filename:join(To, filename:basename(From))) || F <- ["report.md", "paper/paper.pdf", "paper/paper.tex", "paper/checks.lean"], From <- [filename:join(Dir, F)], filelib:is_regular(From)],
    ok.

context_set(#{id := Id, spec := Spec} = S) ->
    ets:insert(rse_context, {Id, self(), Spec#{id => Id, fields => maps:get(fields, Spec, [])}}), S.

%% none | the round that this run is, or goes on with
watch(#{every := E} = Spec, J, Now) ->
    Since = case J of #{<<"since">> := X} when is_integer(X) -> X; _ -> none end,
    N = maps:get(<<"round">>, J, 0),
    W = (maps:with([until], Spec))#{every => E, since => Since, done => false, due => none, last => maps:get(<<"last">>, J, #{})},
    case J of
        #{<<"round_done">> := false, <<"began">> := B} -> W#{round => N, began => B};
        _ -> W#{round => N + 1, began => Now}
    end;
watch(_, _, _) -> none.

%% {The set as the round found it, the set now}
replay(File, W, Graded) ->
    N = case W of none -> 0; _ -> maps:get(round, W) end,
    {A, B} = case file:read_file(File) of
        {ok, Bin} -> lists:foldl(fun(L, {Was, Set}) ->
                                   %% the last line may be cut short by a crash
                                   try
                                       R = rse_records:from_json(L),
                                       Was1 = case Was =:= none andalso N > 0 andalso maps:get(round, R, 1) >= N of true -> Set; false -> Was end,
                                       {Was1, element(2, rse_records:add(R, infinity, Set))}
                                   catch _:_ -> {Was, Set} end
                               end, {none, rse_records:new()}, [L || L <- binary:split(Bin, <<"\n">>, [global]), L =/= <<>>]);
        _ -> {none, rse_records:new()}
    end,
    Set1 = rse_records:put([R#{fields := maps:merge(F, G)} || #{aliases := As, fields := F} = R <- rse_records:list(B),
                                                              G <- lists:sublist([X || K <- As, {ok, X} <- [maps:find(K, Graded)]], 1)], B),
    {case {A, W} of {_, none} -> rse_records:new(); {none, _} -> Set1; _ -> A end, Set1}.

%% the model's grades of the rounds before: it is asked about each record once
graded_before(Id) ->
    case file:read_file(filename:join(dir(Id), "grades.json")) of
        {ok, B} -> try json:decode(B) catch _:_ -> #{} end;
        _ -> #{}
    end.
keep_grades(Dir, Recs) ->
    write(filename:join(Dir, "grades.json"),
          json:encode(#{A => maps:with([<<"match">>, <<"on_topic">>, <<"excluded">>], F) || #{aliases := [A | _], fields := #{<<"on_topic">> := _} = F} <- Recs})).

handle_continue(report, S) -> report(end_phase(S));
handle_continue(plan, #{planned := true} = S) -> collect(S);
handle_continue(plan, #{spec := Spec, id := Id} = S) ->
    {noreply, helper(plan, fun() -> rse_plan:resolve(Spec, Id) end, S)}.

%% work that waits for the model, beside this process: {helper, What, Result}
helper(What, F, S) ->
    Me = self(),
    S#{helper := {What, spawn_link(fun() -> Me ! {helper, self(), What, F()} end)}}.

handle_call({add, Unit, Recs}, _From, #{set := Set, gave := Gave, cap := Max, watch := W, log := Log, status := St} = S)
  when ?ASKING(St) ->
    {New, Lines, Set1, Full} = lists:foldl(fun(R0, {N, L, A, F}) ->
        R = rse_watch:stamp(R0, W),
        case accept(R, Max, A) of
            %% seen before, and nothing new in it: months of rounds do not fill the disk
            {merged, A} -> {N, L, A, F};
            {new, A1} -> {N + 1, [L, rse_records:json(R), "\n"], A1, F};
            {merged, A1} -> {N, [L, rse_records:json(R), "\n"], A1, F};
            {full, _} -> {N, L, A, true}
        end end, {0, [], Set, false}, Recs),
    ok = file:write(Log, Lines),
    %% counted here too: a unit ended by the limit does not report its last answer itself
    S1 = S#{set := Set1, gave := maps:update_with(Unit, fun(X) -> X + New end, New, Gave)},
    _ = St =:= collecting andalso (Full orelse rse_records:size(Set1) >= Max) andalso (self() ! limit),
    {reply, New, S1};
handle_call({add, _, _}, _From, S) -> {reply, 0, S};
handle_call(status, _From, S) -> {reply, view(S), S};
handle_call(stop, _From, #{status := St} = S) when ?ASKING(St); St =:= planning; St =:= ranking ->
    S1 = kill_helper(S),
    {reply, ok, S1#{stopped := true, notes := maps:get(notes, S1) ++ [<<"Stopped by its owner before it was complete.">>]}, {continue, report}};
handle_call(What, _From, #{status := St, mgr := Mgr} = S) when What =/= stop, ?ASKING(St) ->
    goal(Mgr, case What of pause -> pause; resume -> collect end),
    {reply, ok, S#{paused := What =:= pause}};
handle_call(_, _From, S) -> {reply, {error, not_now}, S}.

%% an update belongs to a record that is there, or to nothing
accept(#{type := update, aliases := [A]} = R, Max, #{alias := Al} = Set) ->
    case is_map_key(A, Al) of true -> rse_records:add(R, Max, Set); false -> {full, Set} end;
accept(R, Max, Set) -> rse_records:add(R, Max, Set).

handle_cast({progress, U, Sum}, #{live := Live} = S) when is_map_key(U, Live) ->
    {noreply, maybe_end(unit(U, Sum, S))};
handle_cast(_, S) -> {noreply, S}.

unit(U, #{done := Done} = Sum, #{units := Us, live := Live, finished := Fin} = S) ->
    S1 = S#{units := Us#{U => Sum}},
    case Done of
        true ->
            Key = maps:get(U, Live),
            %% one whose every request failed, or that had more to ask, is worth trying again after a restart
            Ok = maps:get(failed, Sum) < maps:get(requests, Sum) andalso maps:get(queued, Sum, 0) =:= 0,
            save(S1#{live := maps:remove(U, Live), finished := [Key || Ok] ++ Fin});
        false -> S1
    end.

handle_info({helper, P, plan, {Spec, Notes}}, #{helper := {plan, P}} = S) ->
    collect(context_set(S#{helper := none, spec := Spec, planned := true, notes := maps:get(notes, S) ++ Notes}));
handle_info({helper, P, rank, {Recs, Notes}}, #{helper := {rank, P}, set := Set, id := Id} = S) ->
    %% a restart while the papers are read does not grade them all again
    ok = keep_grades(dir(Id), Recs),
    S1 = S#{helper := none, set := rse_records:put(Recs, Set), notes := lists:uniq([N || N <- maps:get(notes, S), not rse_rank:counted(N)] ++ Notes)},
    case S1 of
        #{followed := false} -> follow(S1);
        #{followed := N} when is_integer(N), N > 0 ->
            Note = iolist_to_binary(io_lib:format("The references of ~p of the best papers were looked up in Semantic Scholar; ~p papers were found only there.", [N, rse_study:followed(Recs)])),
            read_papers(S1#{followed := true, notes := lists:uniq(maps:get(notes, S1) ++ [Note])});
        _ -> read_papers(S1)
    end;
handle_info({helper, P, report, {ok, Last, Found}}, #{helper := {report, P}, stopped := false, watch := #{} = W0, spec := Spec} = S0) ->
    S = S0#{review := Found},
    #{every := E, began := B} = W0,
    Due = rse_watch:due(E, B, erlang:system_time(second)),
    W = W0#{done := true, last := Last, since := case gaps(S) of [] -> B; _ -> maps:get(since, W0) end},
    {stop, normal, save(case rse_watch:over(Due, Spec) of
                            true -> S#{helper := none, status := ended(Found), watch := W};
                            false -> S#{helper := none, status := waiting, watch := W#{due := Due}}
                        end)};
handle_info({helper, P, report, R}, #{helper := {report, P}, stopped := St} = S) ->
    Found = element(tuple_size(R), R),
    {stop, normal, save(S#{helper := none, review := Found, status := case St of true -> stopped; false -> ended(Found) end})};
handle_info({'EXIT', P, Why}, #{helper := {What, P}} = S) when Why =/= normal ->
    logger:warning("[rse_job] ~s: ~s failed: ~0P", [maps:get(id, S), What, Why, 30]),
    {stop, normal, save((failed(S))#{helper := none,
                           notes := maps:get(notes, S) ++ [iolist_to_binary([atom_to_binary(What), " failed; see the node's log."])]})};
handle_info(limit, #{status := collecting, limit := false} = S) ->
    N = maps:get(max_records, maps:get(spec, S)),
    Note = iolist_to_binary(io_lib:format("Collecting ended at the request's limit of ~p records; there may be more.", [N])),
    next_phase(S#{limit := true, notes := lists:uniq(maps:get(notes, S) ++ [Note])});
handle_info(check, #{live := Live, units := Us} = S) when map_size(Live) > 0 ->
    %% a unit eSE has given up on (quarantined) will not report again
    Gone = [U || U <- maps:keys(Live), ese:whereis(U) =:= undefined orelse ets:member(ese_quarantine, U)],
    S1 = lists:foldl(fun(U, A) ->
                         Sum = maps:get(U, Us, #{requests => 0, records => 0, failed => 0, source => none, label => <<>>}),
                         A#{units := (maps:get(units, A))#{U => Sum#{done => true, errors => #{<<"unit lost">> => 1}}},
                            live := maps:remove(U, maps:get(live, A))}
                     end, S, Gone),
    {noreply, case Gone of [] -> S1; _ -> maybe_end(S1) end};
handle_info(phase_done, #{status := St, live := L} = S) when map_size(L) =:= 0, ?ASKING(St) ->
    next_phase(S);
handle_info(_, S) -> {noreply, S}.

ended([]) -> done;
ended(_) -> needs_review.

%% a round that failed is tried again when the next is due
failed(#{watch := #{every := E, began := B} = W, spec := Spec} = S) ->
    Due = rse_watch:due(E, B, erlang:system_time(second)),
    case rse_watch:over(Due, Spec) of
        true -> S#{status := failed};
        false -> S#{status := waiting, watch := W#{due := Due}}
    end;
failed(S) -> S#{status := failed}.

terminate(_Why, #{id := Id, log := Log} = S) ->
    _ = kill_helper(S),
    rse_jobs:retire(Id),
    ets:delete(rse_context, Id),
    file:close(Log).

kill_helper(#{helper := {_, P}} = S) -> unlink(P), exit(P, kill), S#{helper := none};
kill_helper(S) -> S.

%% -- the phases ----------------------------------------------------------------------

maybe_end(#{live := L} = S) when map_size(L) =:= 0 -> self() ! phase_done, S;
maybe_end(S) -> S.

next_phase(#{status := collecting, spec := #{level := <<"study">>} = Spec, id := Id, set := Set} = S0) ->
    S = end_phase(S0),
    Recs = rse_records:list(Set),
    {noreply, save(helper(rank, fun() -> rse_rank:grade(#{id => Id, spec => Spec}, Recs) end, S#{status := ranking}))};
next_phase(#{status := following, spec := Spec, id := Id, set := Set} = S0) ->
    S = end_phase(S0),
    Recs = rse_records:list(Set),
    {noreply, save(helper(rank, fun() -> rse_rank:grade(#{id => Id, spec => Spec}, Recs) end, S#{status := ranking}))};
next_phase(#{status := reading} = S) -> read_papers(end_phase(S));
next_phase(#{status := collecting, spec := #{enrich := true}} = S) -> enrich(end_phase(S));
next_phase(S) -> {noreply, end_phase(S), {continue, report}}.

end_phase(#{id := Id} = S) ->
    rse_jobs:retire(Id),
    S#{live := #{}, mgr := none}.

collect(#{spec := Spec, watch := W} = S) ->
    {Units, Notes} = rse_plan:units(rse_watch:window(Spec, W)),
    atomics:put(maps:get(pot, S), 1, maps:get(max_requests, Spec) - kept_back(Spec) - for_references(Spec)),
    phase(collecting, "c", Units, S#{notes := lists:uniq(maps:get(notes, S) ++ Notes)}).

%% what a study's searches leave for its reading
kept_back(#{level := <<"study">>, read := R, max_requests := M}) -> min(2 * R, M div 2);
kept_back(_) -> 0.

for_references(#{level := <<"study">>, max_requests := M}) -> min(?FOLLOW_REQUESTS, M div 8);
for_references(_) -> 0.

%% What the best papers found cite, once, before any is read: the works a field rests on are often
%% older than its words, or have others. Later rounds of a monitored job ask only for what is new.
follow(#{spec := Spec, set := Set, pot := Pot, watch := W, cap := Cap} = S) ->
    atomics:add(Pot, 1, for_references(Spec)),
    First = case W of #{round := N} -> N =:= 1; none -> true end,
    case First andalso rse_cfg:get(llm_url) =/= undefined andalso rse_study:to_follow(rse_records:list(Set)) of
        [_ | _] = Ids ->
            U = (maps:with([from, to], Spec))#{db => <<"references">>, follow => Ids, label => iolist_to_binary(io_lib:format("what ~p of the best papers cite", [length(Ids)]))},
            %% a full set would have no room for just these
            phase(following, "f", [{<<"references">>, U}], S#{followed := length(Ids), cap := Cap + max(200, Cap div 10)});
        _ -> read_papers(S#{followed := true})
    end.

%% the best papers, in full; without a model there is no one to read them
read_papers(#{round := R, spec := Spec, set := Set, pot := Pot, tried := Tried} = S) ->
    R =:= 0 andalso atomics:add(Pot, 1, kept_back(Spec)),
    Ts = case R < ?ROUNDS andalso rse_cfg:get(llm_url) =/= undefined of
        %% of a later round, what is new in it
        true -> rse_study:targets(Spec, case maps:get(watch, S) of
                                            #{round := N} when N > 1 -> rse_watch:fresh(rse_records:list(Set), N);
                                            _ -> rse_records:list(Set)
                                        end, Tried);
        false -> []
    end,
    case Ts of
        [] ->
            No = [<<"No language model is set: no paper was read in full.">> || rse_cfg:get(llm_url) =:= undefined],
            {noreply, S#{notes := maps:get(notes, S) ++ No}, {continue, report}};
        _ ->
            Units = [{<<"fulltext">>, #{targets => T, label => iolist_to_binary(io_lib:format("~p papers in full, round ~p", [length(T), R + 1]))}}
                     || T <- deal(Ts, (length(Ts) + 6) div 7)]
                    ++ [{<<"versions">>, #{targets => V, label => iolist_to_binary(io_lib:format("published versions of ~p preprints, round ~p", [length(V), R + 1]))}}
                        || [_ | _] = V <- [rse_src_versions:targets([X || #{aliases := [A | _]} = X <- rse_records:list(Set), lists:keymember(A, 1, Ts)])]],
            %% kept with the job, as studies made before this rule were read in another order
            How = <<"Of the papers with the same grade, those read in full were taken in turn from equal parts of the period, the most cited of each part first, by the counts the indexes give. "
                    "Which of them were read is so a matter of this rule, not only of their worth.">>,
            Core = [<<"Up to a quarter of the places for reading went first to papers that two or more of the best papers found cite, whatever their grade above \"off the topic\".">>
                    || lists:any(fun(#{cited_in := [_, _ | _]}) -> true; (_) -> false end, rse_records:list(Set))],
            phase(reading, ["r", integer_to_list(R + 1), "-"], Units, S#{notes := lists:uniq(maps:get(notes, S) ++ [How | Core]), round := R + 1, tried := [A || {A, _, _} <- Ts] ++ Tried})
    end.

%% the places that have a site but no address, dealt out to units
enrich(#{set := Set, pot := Pot, spec := #{max_units := MaxU}} = S) ->
    Ts = [{A, W} || #{type := place, aliases := [A | _], fields := #{<<"website">> := W} = F} <- rse_records:list(Set),
                    not is_map_key(<<"email">>, F)],
    Left = max(0, atomics:get(Pot, 1)),
    N = min(MaxU, (length(Ts) + 9) div 10),
    Short = [iolist_to_binary(io_lib:format("~p places have a site to read and ~p requests were left (max_requests): "
                                            "not every site was read.", [length(Ts), Left])) || length(Ts) > Left],
    Units = [{<<"site">>, #{targets => T, label => iolist_to_binary(io_lib:format("~p web sites", [length(T)]))}}
             || Left > 0, T <- deal(lists:sublist(Ts, Left), N)],
    phase(enriching, "e", Units, S#{notes := maps:get(notes, S) ++ Short}).

deal(_, 0) -> [];
deal(L, N) -> [T || I <- lists:seq(0, N - 1), T <- [[X || {J, X} <- lists:enumerate(0, L), J rem N =:= I]], T =/= []].

phase(Status, Tag, Units0, #{id := Id, run := Run, finished := Fin, spec := Spec, pot := Pot} = S0) ->
    Units = [{Key, Src, U} || {Src, U} <- Units0, Key <- [key(Src, U)], not lists:member(Key, Fin)],
    S = save(S0#{status := Status, paused := false}),
    case min(length(Units), max(0, atomics:get(Pot, 1))) of
        0 -> next_phase(S);
        N ->
            Mgr = iolist_to_binary([Id, "-", Tag, integer_to_list(Run)]),
            #{sim_ns := Now} = ese_clock:now(),
            %% a paper read waits for the model, not for the net: more at once only wait longer
            Par = case Status of reading -> min(2, maps:get(parallel, Spec)); _ -> maps:get(parallel, Spec) end,
            Specs = [{Key, (maps:with([allow, deny], Spec))#{parallel => Par,
                         id => iolist_to_binary([Mgr, "-", integer_to_list(I)]), cluster_mgr => Mgr, manager_epoch => 1,
                         sim_ns => Now, job => Id, source => rse_source:module(Src), unit => U, pot => Pot}}
                     || {I, {Key, Src, U}} <- lists:enumerate(lists:sublist(Units, N))],
            Ids = [U || {_, #{id := U}} <- Specs],
            ets:insert(rse_live, [{Id, mgr, Mgr} | [{Id, entity, U} || U <- Ids]]),
            [{ok, _} = ese:start_entity(U) || {_, U} <- Specs],
            {ok, _} = ese_mgr_sup:start_mgr(#{id => Mgr, level => cluster, children => Ids, child_kind => entity,
                                              epoch => 1, fanout_limit => 100}),
            goal(Mgr, collect),
            {noreply, S#{mgr := Mgr, live := #{U => Key || {Key, #{id := U}} <- Specs}}}
    end.

key(Src, U) -> binary:encode_hex(crypto:hash(sha256, term_to_binary({Src, U}, [deterministic])), lowercase).

%% Down the hierarchy; the counts that come back ({goal_done, ...}) are not waited for.
goal(Mgr, Type) ->
    #{sim_ns := Now} = ese_clock:now(),
    G = iolist_to_binary(io_lib:format("~s-~p", [Type, erlang:unique_integer([positive])])),
    ese_mgr:set_goal(Mgr, #{goal_id => G, payload => #{goal_type => Type}, deadline_sim_ns => Now + 600_000_000_000}, self()).

report(#{id := Id, spec := Spec, set := Set, units := Us, notes := Notes} = S) ->
    Unasked = lists:sum([maps:get(queued, U, 0) || U <- maps:values(Us)]),
    More = [iolist_to_binary(io_lib:format("~p more requests were known of and not made: the job ended first, or its "
                                           "requests (max_requests) were spent.", [Unasked])) || Unasked > 0],
    Lost = [iolist_to_binary(["Papers to start from that no index asked had: ", lists:join(", ", L), "."]) || [_ | _] = L <- [rse_src_given:missing(Spec, Set)]],
    Job = #{id => Id, dir => dir(Id), spec => Spec, records => rse_records:list(Set), units => units(S), notes => Notes ++ More ++ Lost},
    {noreply, save(helper(report, writer(Job, S), S#{status := reporting}))}.

writer(Job, #{check := true}) -> fun() -> {ok, rse_report:check(Job)} end;
writer(Job, #{watch := none}) -> fun() -> _ = rse_report:write(Job), {ok, rse_report:check(Job)} end;
writer(#{dir := Dir, records := Recs0, units := Us} = Job, #{watch := #{round := N, every := E, began := B}, before := Before, set := Set, spec := #{topic := T}} = S) ->
    Gaps = gaps(S),
    fun() ->
        Ch = case N of 1 -> []; _ -> rse_watch:changes(Before, Set) end,
        %% nothing new: the report stands as it is, and the model is not asked
        Recs = case N > 1 andalso Ch =:= [] andalso rse_watch:fresh(Recs0, N) =:= [] andalso filelib:is_regular(filename:join(Dir, "report.md")) of
            true -> Recs0;
            false -> rse_report:write(Job)
        end,
        ok = keep_grades(Dir, Recs),
        Sum = fun(K) -> lists:sum([maps:get(K, U, 0) || U <- Us]) end,
        {ok, rse_watch:record(Dir, #{round => N, began => B, ended => erlang:system_time(second), every => E, topic => T, records => Recs,
                                     changes => Ch, requests => Sum(requests), failed => Sum(failed), gaps => Gaps}), rse_report:check(Job)}
    end.

%% the searches of this round that something was missing from
gaps(#{units := Us}) ->
    lists:usort([iolist_to_binary([case U of #{db := Db} -> Db; _ -> lists:last(string:split(atom_to_list(M), "_", all)) end, " did not answer all it was asked"])
                 || #{source := M, failed := F} = U <- maps:values(Us), M =/= rse_src_fulltext, M =/= rse_src_site, F > 0]).

units(#{units := Us, gave := Gave}) -> [U#{records => maps:get(Id, Gave, 0)} || Id := U <- Us].

%% -- the state, saved and shown -----------------------------------------------------------

save(#{id := Id, request := Req, spec := Spec, planned := P, run := Run, finished := Fin, status := St} = S) ->
    _ = case put(rse_status, St) of St -> ok; Was -> history(Was, S) end,
    J0 = (view(S))#{request => Req, run => Run, finished_units => Fin},
    J1 = case P of true -> J0#{plan => rse_plan:to_json(Spec)}; false -> J0 end,
    %% cut short, it is taken up again as what it is
    J = case maps:get(rewrite, S) andalso not lists:member(St, [done, needs_review, stopped, failed]) of true -> J1#{rewrite => true, check => maps:get(check, S)}; false -> J1 end,
    ok = write(filename:join(dir(Id), "job.json"), json:encode(J)),
    S.

%% each change of state; when the job ends or rests, its history to read
history(Was, #{id := Id, run := Run, status := St, set := Set, spec := Spec, notes := Notes} = S) ->
    _ = Was =:= undefined andalso rse_history:add(Id, run, #{run => Run, request => maps:get(request, S)}),
    M = case S of #{watch := #{round := N}} -> #{round => N}; _ -> #{} end,
    rse_history:add(Id, status, M#{status => St, records => rse_records:size(Set), notes => Notes, plan => case St of collecting -> rse_plan:to_json(Spec); _ -> null end}),
    _ = lists:member(St, [done, needs_review, stopped, failed, waiting]) andalso
        case rse_history:text(Id) of {ok, T} -> write(filename:join(dir(Id), "history.md"), T); error -> ok end,
    ok.

%% whole or not at all
write(File, Data) ->
    Tmp = File ++ ".tmp",
    ok = file:write_file(Tmp, Data),
    file:rename(Tmp, File).

view(S) -> maps:merge(view1(S), case S of
    #{watch := #{round := N, every := E, began := B, since := Si, done := D, due := Due, last := L} = W} ->
        (maps:with([until], W))#{round => N, every => E, began => B, since => null(Si), round_done => D, due => null(Due), last => L};
    _ -> #{}
end).
null(none) -> null;
null(X) -> X.

view1(#{id := Id, status := St, set := Set, units := Us, spec := #{topic := T, level := Lv}, notes := N, created := C, paused := P} = S) ->
    Sum = fun(K) -> lists:sum([maps:get(K, U, 0) || U <- maps:values(Us)]) end,
    #{id => Id, topic => T, level => Lv, status => St, paused => P, created => C, records => rse_records:size(Set), notes => N,
      requests => Sum(requests), failed => Sum(failed), refused => Sum(refused), review => maps:get(review, S, []),
      units => [maps:with([source, db, label, requests, records, failed, refused, retried, queued, inflight, done, errors], U)
                || U <- units(S)]}.
