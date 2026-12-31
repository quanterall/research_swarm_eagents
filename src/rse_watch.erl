%% rse_watch.erl
%% Monitoring: a job with `every` (6h, 1d, 2w, 1m) runs its collection again and again, for
%% months if asked, until the day `until` or until its owner stops it. Each run is a round.
%%
%%   the records     are one set over all rounds; each has the round and the day it was first seen
%%   new             first seen in this round
%%   changed         the same address now says something else than at the end of the round before
%%   what is asked   papers: only those published since the last round that no source failed in,
%%                   less `overlap_days` (indexes are late); places and the web: everything again
%%
%% Between rounds the job is on the disk only (status `waiting`, `due`): it holds no process,
%% no place among the running jobs, and a restart of the service loses nothing. A round
%% missed while the service was down is run once when it is back.
%%
%% <job>/rounds.log has a line per round, updates.md the same to be read, newest first,
%% rounds/N/ the report as it was then.
-module(rse_watch).
-export([every/1, due/3, over/2, window/2, stamp/2, changes/2, fresh/2, record/2, day/1]).

-define(SHOWN, 50).                              %% new records and changes listed per round
-define(ROUNDS, 100).                            %% rounds in updates.md

%% <<"2w">> -> {2, $w} | error
every(B) when is_binary(B) ->
    case re:run(B, <<"^([1-9][0-9]{0,2})([hdwm])$">>, [{capture, all_but_first, binary}, dollar_endonly]) of
        {match, [N, <<U>>]} -> {binary_to_integer(N), U};
        nomatch -> error
    end;
every(_) -> error.

%% When the round after the one begun at Began is due (Unix seconds): in step with Began,
%% and after Now, so that a round that took longer, or was missed, is not followed by a heap.
due(Every, Began, Now) -> due(every(Every), Began, Now, 1).
due({N, U} = E, Began, Now, K) ->
    case step(Began, K * N, U) of
        T when T > Now -> T;
        _ -> due(E, Began, Now, K + 1)
    end.

step(T, N, $h) -> T + N * 3600;
step(T, N, $d) -> T + N * 86400;
step(T, N, $w) -> T + N * 7 * 86400;
step(T, N, $m) ->
    {{Y, M, D}, Time} = calendar:system_time_to_universal_time(T, second),
    I = Y * 12 + M - 1 + N,
    {Y1, M1} = {I div 12, I rem 12 + 1},
    calendar:datetime_to_gregorian_seconds({{Y1, M1, min(D, calendar:last_day_of_the_month(Y1, M1))}, Time}) - 62167219200.

%% is T after the last day?
over(T, #{until := U}) -> day(T) > U;
over(_, _) -> false.

day(T) ->
    {{Y, M, D}, _} = calendar:system_time_to_universal_time(T, second),
    iolist_to_binary(io_lib:format("~4..0b-~2..0b-~2..0b", [Y, M, D])).

%% the request of a round: from when papers are asked for
window(Spec, #{round := N, since := S}) when N > 1, is_integer(S) ->
    F = day(S - rse_cfg:get(overlap_days) * 86400),
    Spec#{from => max(F, maps:get(from, Spec, F))};
window(Spec, _) -> Spec.

stamp(R, none) -> R;
stamp(#{type := update} = R, #{round := N}) -> R#{round => N};
stamp(#{fields := F} = R, #{round := N, began := B}) -> R#{round => N, fields := F#{<<"first_seen">> => day(B)}}.

fresh(Recs, N) -> [R || #{round := M} = R <- Recs, M =:= N].

%% [{Record, Field, Was, Now}] between two sets, for what both have. A value that a page gives
%% in two ways in one round is compared as it was left at the end of each.
changes(Before, After) ->
    [{R, K, maps:get(K, F0, <<>>), V}
     || #{aliases := [A | _], fields := F0, type := T} <- rse_records:list(Before), {ok, #{fields := F1} = R} <- [rse_records:find(A, After)],
        K := V <- F1, not lists:member(K, [<<"first_seen">>, <<"match">>, <<"adequacy">>, <<"on_topic">>, <<"cited_by">>, <<"abstract">>,
                                           <<"summary">>, <<"url">>, <<"pdf_url">>, <<"pmcid">>, <<"open_access">>]),
        T =/= paper orelse is_map_key(K, F0), plain(maps:get(K, F0, <<>>)) =/= plain(V)].

plain(V) -> rse_text:norm(rse_text:to_bin(V)).

%% The round's entry, added to rounds.log once, and updates.md written from the log.
record(Dir, #{round := N, records := Recs, changes := Ch, topic := T, every := Every} = X) ->
    New = rse_rank:order(<<"match">>, fresh(Recs, N)),
    {On, Off} = lists:partition(fun rse_rank:on_topic/1, New),
    E = (maps:with([round, began, ended, requests, failed, gaps], X))#{
        records => length(Recs), new => length(On), off_topic => length(Off), changed => length(Ch),
        new_list => [item(R) || N > 1, R <- lists:sublist(On, ?SHOWN)],
        changed_list => [(item(R))#{field => K, was => cut(A), now => cut(B)} || {R, K, A, B} <- lists:sublist(Ch, ?SHOWN)]},
    Log = filename:join(Dir, "rounds.log"),
    Old = [O || #{<<"round">> := M} = O <- entries(Log), M < N],
    All = Old ++ [json:decode(iolist_to_binary(json:encode(E)))],
    ok = rse_job:write(Log, [[json:encode(O), "\n"] || O <- All]),
    ok = rse_job:write(filename:join(Dir, "updates.md"), unicode:characters_to_binary(md(T, Every, lists:reverse(All)))),
    Then = filename:join([Dir, "rounds", integer_to_list(N)]),
    ok = filelib:ensure_path(Then),
    _ = [file:copy(filename:join(Dir, F), filename:join(Then, filename:basename(F))) || F <- ["report.md", "paper/paper.pdf"]],
    #{new => length(On), changed => length(Ch)}.

entries(Log) ->
    case file:read_file(Log) of
        {ok, B} -> [json:decode(L) || L <- binary:split(B, <<"\n">>, [global, trim_all])];
        _ -> []
    end.

item(#{fields := F, sources := Ss}) ->
    #{title => cut(maps:get(<<"title">>, F, maps:get(<<"name">>, F, <<"(no name)">>))), date => maps:get(<<"date">>, F, <<>>),
      match => maps:get(<<"match">>, F, null), url => hd([U || #{url := U} <- Ss, is_binary(U)] ++ [<<>>])}.
cut(V) -> rse_text:cut(rse_text:to_bin(V), 200).

%% -- to be read ----------------------------------------------------------------------------------

md(T, Every, Es) ->
    Md = fun rse_report:md/1, N = fun integer_to_binary/1,
    ["# What is new: ", Md(T), "\n\nLooked for again every ", Every, ". ", "Rounds so far: ", N(length(Es)),
     [[", the last ", N(?ROUNDS), " below"] || length(Es) > ?ROUNDS], ". The report as it was after each is in rounds/.\n\n",
     [begin
          #{<<"round">> := I, <<"began">> := B, <<"requests">> := Q, <<"failed">> := Fa, <<"gaps">> := G, <<"records">> := R,
            <<"new">> := New, <<"off_topic">> := Off, <<"changed">> := C, <<"new_list">> := L, <<"changed_list">> := Cl} = E,
          ["## Round ", N(I), ", ", day(B), "\n\n",
           case I of
               1 -> ["The first collection: ", N(R), " records."];
               _ -> [N(New), " new, ", N(C), " changed values; ", N(R), " records in all.", [[" ", N(Off), " more were new and off the topic."] || Off > 0]]
           end, " ", N(Q), " requests, ", N(Fa), " failed.",
           [[" **Incomplete:** ", lists:join(", ", [Md(X) || X <- G]), ". Something new may have been missed; the next round looks again from the same day."] || G =/= []],
           "\n\n",
           [["- **new** ", linked(X), [[" (", D, ")"] || #{<<"date">> := D} <- [X], D =/= <<>>], "\n"] || X <- L],
           [["- and ", N(New - length(L)), " more new ones, in records.csv\n"] || I > 1, New > length(L)],
           [["- **changed** ", linked(X), ", ", Md(K), ": ", case Was of <<>> -> "none"; _ -> Md(Was) end, " → ", Md(Now), "\n"]
            || #{<<"field">> := K, <<"was">> := Was, <<"now">> := Now} = X <- Cl],
           [["- and ", N(C - length(Cl)), " more changed values\n"] || C > length(Cl)], "\n"]
      end || E <- lists:sublist(Es, ?ROUNDS)]].

linked(#{<<"title">> := T, <<"url">> := <<"http", _/binary>> = U}) -> ["[", rse_report:md(T), "](<", rse_report:url(U), ">)"];
linked(#{<<"title">> := T}) -> rse_report:md(T).
