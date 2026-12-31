%% rse_final.erl
%% The last check of a study's report, on the text as it is to be given out: all of it, its abstract
%% and recommendations too, against the records and against itself. A report in which something is
%% found is not `done` but `needs_review`, and the job says what. It reads report.md itself, so a
%% report put right by hand is checked in the same way (rse_jobs, the order `check`).
-module(rse_final).
-export([check/2]).

%% [Problem], a line each: where, what, and the sentence
check(Md, Recs) ->
    Ls = [L || L <- binary:split(Md, <<"\n">>, [global])],
    Secs = sections(Ls),
    Refs = refs(Ls),
    Es = entries(Refs, Recs),
    Ctx = #{entries => Es, own => [], follows => #{}},
    Prose = [{H, [L || L <- B, not row(L)]} || {H, B} <- Secs, not software(H)],
    lists:uniq(lists:append([
        [say(H, "nothing stands under this heading", <<>>) || {H, B} <- Secs, H =/= <<>>, not parent(H, Secs), lists:all(fun(L) -> string:trim(L) =:= <<>> end, B)],
        [say(H, "the heading is cut short", <<>>) || {H, _} <- Secs, re:run(H, <<"\\s(?:via|and|or|of|for|with|the|a|an|in|on|to|by|from|through)\\s*$">>, [{capture, none}]) =:= match],
        [say(H, "this part was not written", <<>>) || {H, B} <- Secs, L <- B, binary:match(L, [<<"No language model answered, so this part">>, <<"Nothing that the papers' notes bear out was left to say">>]) =/= nomatch],
        repeated(Secs), again(Secs), argues(Secs), narrow(Secs), references(Ls, Refs), misnamed(Secs, Refs), counts(Ls, Recs), unused(Secs, Es),
        lists:append(rse_text:pmap(fun({H, B}) -> [say(H, W, S) || L <- B, {S, W} <- faults(Ctx, L)] end, Prose)),
        lists:append(rse_text:pmap(fun({H, B}) -> [say(H, W, S) || L <- B, row(L), C <- cells(H, L), {S, W} <- faults(Ctx, C)] end, Secs))])).

say(H, W, S) -> iolist_to_binary([case H of <<>> -> "Title"; _ -> H end, ": ", W, [[": \"", rse_text:cut(string:trim(S), 260), "\""] || S =/= <<>>]]).

%% [{Heading, [Line]}]
sections(Ls) ->
    {H, B, Out} = lists:foldl(fun(<<"#", _/binary>> = L, {H0, B0, O}) -> {string:trim(string:trim(L, leading, "#")), [], [{H0, lists:reverse(B0)} | O]};
                                 (L, {H0, B0, O}) -> {H0, [L | B0], O} end, {<<>>, [], []}, Ls),
    lists:reverse([{H, lists:reverse(B)} | Out]).

%% "4. Agreement ..." has its parts under it, and so has what stands before the first heading
parent(H, Secs) ->
    Rest = lists:dropwhile(fun({X, _}) -> X =/= H end, Secs),
    case re:run(H, <<"^(?:[0-9]+\\. |Appendix)">>, [{capture, none}]) of
        match -> case Rest of [_, {Next, _} | _] -> re:run(Next, <<"^(?:[0-9]+\\. |Appendix|References)">>, [{capture, none}]) =:= nomatch; _ -> false end;
        nomatch -> hd(Secs) =:= {H, element(2, hd(Secs))} orelse case Secs of [_, {H, _} | _] -> true; _ -> false end
    end.

row(L) -> case L of <<"|", _/binary>> -> true; _ -> false end.

%% the parts that the software wrote from the records, not the model
software(H) -> re:run(H, <<"^(?:[0-9]+\\. )?(?:How the literature|The studies side by side|Calculations redone|Limitations|References|Appendix$|Figures$|How it was)">>, [unicode, {capture, none}]) =:= match.

%% of the model's tables the cells that tell of papers: what can be built and why; the published side of ours
cells(H, L) ->
    Cs = [string:trim(C) || C <- string:split(string:trim(L, both, "| "), " | ", all)],
    case {re:run(H, <<"^[0-9]+\\. What can be implemented|^Appendix |our own|ours">>, [caseless, {capture, none}]), Cs} of
        {match, [_, _, _, _, _, _]} -> [iolist_to_binary([hd(Cs), " ", lists:nth(2, Cs)]) || binary:match(L, <<"---">>) =:= nomatch];
        {match, [_, P, _, _]} -> [P || binary:match(L, <<"---">>) =:= nomatch];
        _ -> [P || [_, P, _, _] <- [Cs], not software(H), binary:match(L, <<"---">>) =:= nomatch]
    end.

faults(Ctx, L) ->
    C = Ctx#{follows := rse_study:following(Ctx, L)},
    [{S, W} || S <- rse_text:split(L), W <- rse_study:faults(C, S) ++ ["a figure is joined with a size, or a way of measuring, that is not its own" || rse_study:mixed(C, S)]]
        ++ [{L, ["the published version has ", W, ", and this gives only the preprint's figure"]} || W <- rse_study:superseded(C, L)].

%% a sentence said twice, wherever
repeated(Secs) ->
    {_, Out} = lists:foldl(fun({H, S}, {Seen, O}) ->
                               K = rse_text:norm(S),
                               case byte_size(K) > 50 andalso Seen of
                                   #{K := H0} -> {Seen, [say(H, ["this stands in \"", H0, "\" too"], S) | O]};
                                   #{} -> {Seen#{K => H}, O};
                                   false -> {Seen, O}
                               end end, {#{}, []}, [{H, S} || {H, B} <- Secs, not software(H) orelse binary:match(H, <<"Limitations">>) =/= nomatch, L <- B, not row(L), S <- rse_text:split(L),
                                                               %% (what the software adds beside a gain, it adds where the gain is told)
                                                               re:run(S, <<"^(?:Its authors concede|In the paper's own table, however|The published version of the paper)">>, [{capture, none}]) =:= nomatch]),
    lists:reverse(Out).

%% and one said again in other words, in the same section (an abstract and a conclusion may be alike)
again(Secs) ->
    {_, Gs} = lists:foldl(fun({H, B}, {_, O}) when O =:= [] -> {H, [{H, [{H, B}]}]};
                             ({H, B}, {G, [{G, X} | O]}) ->
                                 case re:run(H, <<"^(?:[0-9]+\\. |Appendix|Abstract|References)">>, [{capture, none}]) of match -> {H, [{H, [{H, B}]}, {G, X} | O]}; nomatch -> {G, [{G, X ++ [{H, B}]} | O]} end
                          end, {none, []}, Secs),
    [say(H, ["this says again what stands in \"", H0, "\", \"", rse_text:cut(S0, 120), "\""], S)
     || {G, Parts} <- lists:reverse(Gs), not software(G), {{H0, S0}, {H, S}} <- rse_whole:alike([{H, S} || {H, B} <- Parts, L <- B, not row(L), S <- rse_text:split(L)])].

%% a part that reviews the report instead of being one of it
argues(Secs) -> [say(H, "this argues with the report instead of telling of the papers", S) || {H, B} <- Secs, not software(H), L <- B, not row(L), S <- rse_text:split(L), rse_whole:argues(S)].

narrow(Secs) ->
    [{Title, _} | _] = [X || {H, _} = X <- Secs, H =/= <<>>] ++ [{<<>>, []}],
    Themes = rse_whole:themes([["# ", H, "\n"] || {H, _} <- lists:takewhile(fun({H, _}) -> re:run(H, <<"^[0-9]+\\. ">>, [{capture, none}]) =:= nomatch end,
                                                                          case lists:dropwhile(fun({H, _}) -> re:run(H, <<"^[0-9]+\\. Analysis$">>, [{capture, none}]) =:= nomatch end, Secs) of [] -> []; [_ | R] -> R end)]),
    [say(<<>>, ["it is the name of one of the ", integer_to_binary(length(Themes)), " themes only, \"", X, "\""], <<>>) || X <- rse_whole:narrow(Title, Themes)].

%% [{N, Text}]
refs(Ls) ->
    After = lists:dropwhile(fun(L) -> L =/= <<"## References">> end, Ls),
    [{binary_to_integer(N), T} || L <- After, {match, [N, T]} <- [re:run(L, <<"^\\[([0-9]+)\\] (.+)$">>, [unicode, {capture, [1, 2], binary}])]].

references(Ls, Refs) ->
    Ns = [N || {N, _} <- Refs],
    Body = lists:takewhile(fun(L) -> L =/= <<"## References">> end, Ls),
    Cited = lists:usort([binary_to_integer(X) || L <- Body, {match, Ms} <- [re:run(L, <<"\\[([0-9][0-9, ]*)\\]">>, [global, {capture, [1], binary}])], [M] <- Ms, X <- string:lexemes(M, ", ")]),
    [say(<<"References">>, ["[", integer_to_binary(N), "] is cited and not in the list"], <<>>) || Refs =/= [], N <- Cited -- Ns]
        ++ [say(<<"References">>, "the numbers do not run from 1 without a gap", <<>>) || Ns =/= lists:seq(1, length(Ns))].

%% "[7] CLANE", when CLANE is the title of [8]
misnamed(Secs, Refs) ->
    Names = [{K, N} || {N, X} <- Refs, {match, [K]} <- [re:run(X, <<"\\. ([\\p{L}\\p{N}-]{4,}): ">>, [unicode, {capture, [1], binary}])]],
    [say(H, [K, " is [", integer_to_binary(N), "] in the references, not [", M, "]"], <<>>)
     || {K, N} <- Names, [K1 || {K1, _} <- Names, K1 =:= K] =:= [K], {H, B} <- Secs, not software(H), L <- B,
        {match, Ms} <- [re:run(L, [<<"(?<![\\p{L}\\p{N}-])">>, K, <<" \\[([0-9]+)\\]|(?<!, )\\[([0-9]+)\\] ">>, K, <<"(?![\\p{L}\\p{N}-])">>], [global, unicode, {capture, all_but_first, binary}])],
        Fs <- Ms, M <- Fs, M =/= <<>>, binary_to_integer(M) =/= N].

%% a study of sixty papers that speaks of forty has read the others for nothing, and may have left out what speaks against it
unused(Secs, Es) ->
    Read = [E || #{read := true} = E <- Es],
    Out = [N || #{n := N} <- rse_study:unused(Read, [[L, "\n"] || {H, B} <- Secs, not software(H), L <- B])],
    [say(<<"Analysis">>, [integer_to_binary(length(Out)), " of the ", integer_to_binary(length(Read)), " papers read in full are nowhere in the text: ", lists:join(", ", [["[", integer_to_binary(N), "]"] || N <- Out])], <<>>)
     || length(Read) >= 8, 4 * length(Out) > length(Read)].

%% what is counted must be one number everywhere, and the records' own
counts(Ls, Recs) ->
    True = [{<<"\\b([0-9]+)(?: papers)?(?: were| are| was)? read in full\\b">>, "read in full", length([1 || #{study := _} <- Recs])},
            {<<"\\bsearch found ([0-9]+) papers\\b|\\bof ([0-9]+) papers found\\b">>, "papers found", length(Recs)},
            {<<"\\b([0-9]+) (?:of them )?(?:were (?:judged to be )?)?on the topic\\b">>, "on the topic", [length([1 || R <- Recs, rse_rank:on_topic(R)]), length([1 || #{fields := #{<<"on_topic">> := true}} <- Recs])]},
            {<<"\\bmodel graded ([0-9]+) records\\b">>, "graded by the model", length([1 || #{fields := #{<<"on_topic">> := _} = F} <- Recs, not is_map_key(<<"given">>, F)])}],
    %% (on the topic: all that were kept, or those of them that the model graded)
    [say(<<"Counts">>, [F, " ", What, ", where the records have ", lists:join(" or ", [integer_to_binary(N) || N <- lists:uniq(Ns)])], L)
     || {Re, What, N0} <- True, Ns <- [lists:flatten([N0])], L <- Ls, not row(L), {match, Ms} <- [re:run(L, Re, [global, unicode, {capture, all_but_first, binary}])], M <- Ms, F <- M, F =/= <<>>, not lists:member(binary_to_integer(F), Ns)].

%% the numbered papers, as the report numbers them, with what the records know of each
entries(Refs, Recs) ->
    By = lists:sort(fun({A, _}, {B, _}) -> byte_size(A) >= byte_size(B) end, [{K, R} || #{type := paper, fields := #{<<"title">> := T}} = R <- Recs, K <- [rse_text:norm(T)], byte_size(K) > 8]),
    [#{n => N, rec => R, read => is_map_key(study, R)} || {N, X} <- Refs, K <- [rse_text:norm(X)], R <- lists:sublist([R || {T, R} <- By, binary:match(K, T) =/= nomatch], 1)].
