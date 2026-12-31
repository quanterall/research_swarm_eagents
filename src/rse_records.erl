%% rse_records.erl
%% A job's records as one set: two that share an alias (a DOI, an OSM id, a name at a web
%% site) are one thing seen twice, and become one record with both their sources. A field
%% keeps the first value it got; `evidence` says which address gave it.
-module(rse_records).
-export([find/2, new/0, add/3, size/1, list/1, paper/3, csv/1, columns/1, json/1, relevant/2, from_json/1, put/2]).

new() -> #{recs => #{}, alias => #{}, next => 1}.
size(#{recs := R}) -> map_size(R).
find(A, #{recs := R, alias := Al}) -> case Al of #{A := K} -> {ok, maps:get(K, R)}; _ -> error end.
list(#{recs := R}) -> [V || {_, V} <- lists:sort(maps:to_list(R))].

%% {New | merged | full, Set}: a new thing is refused when the set holds Max already.
add(#{aliases := As, fields := F, sources := [Src | _]} = Rec, Max, #{recs := Rs, alias := Al, next := N} = S) ->
    Ev = maps:map(fun(_, _) -> maps:get(url, Src, null) end, F),
    R0 = Rec#{evidence => maps:merge(Ev, maps:get(evidence, Rec, #{}))},
    case lists:usort([K || A <- As, {ok, K} <- [maps:find(A, Al)]]) of
        [] when map_size(Rs) >= Max -> {full, S};
        [] -> {new, S#{recs := Rs#{N => R0}, alias := index(As, N, Al), next := N + 1}};
        %% it may join records held apart until now
        [K | Others] ->
            M = lists:foldl(fun merge/2, maps:get(K, Rs), [maps:get(O, Rs) || O <- Others] ++ [R0]),
            {merged, S#{recs := (maps:without(Others, Rs))#{K => M}, alias := index(maps:get(aliases, M), K, Al)}}
    end.

index(As, K, Al) -> lists:foldl(fun(A, M) -> M#{A => K} end, Al, As).

%% records of the set given back with more in them
put(Recs, #{recs := Rs, alias := Al} = S) ->
    S#{recs := lists:foldl(fun(#{aliases := [A | _]} = R, M) -> M#{maps:get(A, Al) := R} end, Rs, [R || #{aliases := [_ | _]} = R <- Recs])}.

merge(#{fields := F2, sources := S2, aliases := A2, evidence := E2} = New, #{fields := F1, sources := S1, aliases := A1,
                                                                       evidence := E1} = R) ->
    %% a later round of a monitored job: the address that gave a value now gives another
    Now = case maps:get(round, New, 1) > maps:get(round, R, 1) of
        true -> #{K => V || K := V <- F2, K =/= <<"first_seen">>, #{K := U} <- [E1], U =/= null, U =:= maps:get(K, E2, null)};
        false -> #{}
    end,
    Cited = lists:uniq(maps:get(cited_in, R, []) ++ maps:get(cited_in, New, [])),
    (maps:merge(maps:with([study], New), case Cited of [] -> R; _ -> R#{cited_in => Cited} end))#{fields := maps:merge(maps:merge(F2, F1), Now), evidence := maps:merge(E2, E1), sources := lists:uniq(S1 ++ S2),
       aliases := lists:uniq(A1 ++ A2)}.

%% A paper, from any of the paper sources: empty fields left out, its aliases made here.
paper(Source, Url, F0) ->
    F = maps:filter(fun(_, V) -> V =/= <<>> andalso V =/= null andalso V =/= undefined andalso V =/= [] end, F0),
    Title = rse_text:norm(maps:get(<<"title">>, F, <<>>)),
    #{type => paper, fields => F, sources => [#{source => Source, url => Url}],
      aliases => [<<"doi:", (string:lowercase(D))/binary>> || #{<<"doi">> := D} <- [F]]
                 ++ [<<"arxiv:", A/binary>> || #{<<"arxiv_id">> := A} <- [F]]
                 %% a short title ("Editorial") names many papers
                 ++ [<<"title:", Title/binary>> || string:length(Title) >= 25]}.

%% Does the record have the query's phrase, or, of a query of three words and more, at least
%% two thirds of them? (For a search that returns whatever shares any word with the query;
%% two words apart, "vesicle-inspired ... brain", mean something else.)
relevant(Query, #{fields := F}) ->
    Have = rse_text:norm(iolist_to_binary([[maps:get(K, F, <<>>), " "] || K <- [<<"title">>, <<"abstract">>]])),
    %% of phrases joined by AND, each
    lists:all(fun(P) ->
                  Words = rse_text:words(P),
                  Hit = length([W || W <- Words, binary:match(Have, W) =/= nomatch]),
                  binary:match(Have, P) =/= nomatch orelse (length(Words) > 2 andalso 3 * Hit >= 2 * length(Words))
              end, rse_text:phrases(Query)).

%% -- out ------------------------------------------------------------------------------

columns(Recs) ->
    N = lists:foldl(fun(#{fields := F}, A) -> maps:fold(fun(K, _, B) -> maps:update_with(K, fun(X) -> X + 1 end, 1, B) end, A, F) end,
                    #{}, Recs),
    First = [K || K <- [<<"name">>, <<"title">>], is_map_key(K, N)],
    First ++ [K || {_, K} <- lists:sort([{-C, K} || K := C <- maps:without(First, N)])].

csv(Recs) ->
    Cols = columns(Recs),
    [line(Cols ++ [<<"sources">>])
     | [line([maps:get(C, F, <<>>) || C <- Cols] ++ [[maps:get(url, S) || S <- Ss]]) || #{fields := F, sources := Ss} <- Recs]].

line(Cells) -> [lists:join(",", [cell(C) || C <- Cells]), "\r\n"].

cell(L) when is_list(L) -> cell(iolist_to_binary(lists:join("; ", [rse_text:to_bin(X) || X <- L])));
cell(V) ->
    B = guard(rse_text:to_bin(V)),
    case re:run(B, <<"[\",\\r\\n]">>) of
        nomatch -> B;
        _ -> ["\"", binary:replace(B, <<"\"">>, <<"\"\"">>, [global]), "\""]
    end.

%% a page's text must not become a spreadsheet's formula; a telephone (+30 ...) is not one
guard(<<C, _/binary>> = B) when C =:= $=; C =:= $@; C =:= $\t -> <<"'", B/binary>>;
guard(<<C, D, _/binary>> = B) when (C =:= $+ orelse C =:= $-), not (D >= $0 andalso D =< $9), D =/= $(, D =/= 32 -> <<"'", B/binary>>;
guard(B) -> B.

json(#{} = R) -> iolist_to_binary(json:encode(maps:with([type, fields, sources, aliases, evidence, study, cited_in, round], R))).

%% a line of a job's log, read back
from_json(Line) ->
    #{<<"type">> := T, <<"fields">> := F, <<"sources">> := Ss, <<"aliases">> := As} = J = json:decode(Line),
    maps:merge(maps:from_list([{study, X} || #{<<"study">> := X} <- [J]] ++ [{cited_in, X} || #{<<"cited_in">> := X} <- [J]] ++ [{round, X} || #{<<"round">> := X} <- [J]]), #{type => case T of <<"paper">> -> paper; <<"place">> -> place; <<"update">> -> update; _ -> item end,
      fields => F, aliases => As, evidence => maps:get(<<"evidence">>, J, #{}),
      sources => [#{source => S, url => U} || #{<<"source">> := S, <<"url">> := U} <- Ss]}).
