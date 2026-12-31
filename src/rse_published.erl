%% rse_published.erl
%% A paper is often read as a preprint when a journal already has it, with other figures: ten times
%% less energy there, twenty-eight here. The published abstract is known (rse_src_versions); what it
%% says is told beside what is written from the preprint.
-module(rse_published).
-export([gains/1, beside/3, stale/2, missing/2, only_there/2]).

%% [{Kind, Factor, Words}]: "uses 28 times less energy than Transformer baselines"
gains(Abstract) ->
    A = plain(Abstract),
    case re:run(A, <<"(?<![0-9.,])([0-9]+(?:\\.[0-9]+)?)\\s*(?:\x{d7}|x\\b|times\\b|-?fold\\b)\\s*((?:higher|lower|less|more|fewer|faster|better|smaller|greater|reduc\\w+|improve\\w+)\\b[^.;,]{0,90}?)(?=\\s+and\\s|[.;,]|$)"/utf8>>, [global, unicode, {capture, [1, 2], binary}]) of
        {match, Ms} -> [{K, rse_rivals:number(F), <<F/binary, " times ", (string:trim(W))/binary>>} || [F, W] <- Ms, K <- lists:sublist(kinds(W), 1)];
        nomatch -> []
    end.

plain(B) -> re:replace(re:replace(B, <<"<[^<>]*>">>, <<" ">>, [global, unicode, {return, binary}]), <<"\\s+">>, <<" ">>, [global, unicode, {return, binary}]).

kinds(W) -> [K || {K, Re} <- [{energy, <<"(?i:\\benergy|\\bpower)|\\b[mnpu\x{b5}\x{3bc}]?J\\b"/utf8>>}, {speed, <<"(?i:throughput|speed|latency|faster)">>}, {memory, <<"(?i:\\bmemory)">>}], re:run(W, Re, [unicode, {capture, none}]) =:= match].

%% [{Kind, Factor}] that a sentence gives; a factor's own words say of what, else the sentence
told(S) ->
    case re:run(S, <<"(?<![0-9.,])([0-9]+(?:\\.[0-9]+)?)\\s*(?:\x{d7}|x\\b|times\\b|-?fold\\b)(?=([^;]{0,60}))"/utf8>>, [global, unicode, {capture, [1, 2], binary}]) of
        {match, Ms} -> [{K, rse_rivals:number(F)} || [F, W] <- Ms, K <- lists:sublist(case kinds(hd(re:split(W, <<"[0-9]\\s*(?:\x{d7}|x\\b|times\\b)"/utf8>>, [unicode, {return, binary}]))) of [] -> kinds(S); Ks -> Ks end, 1)];
        nomatch -> []
    end.

%% What the published version has of a kind of gain, where a text gives another factor of that kind and not
%% this one: [{Kind, Words}]
missing(S, Abstract) ->
    Told = told(S),
    [{K, W} || {K, F, W} <- lists:uniq(fun({K, _, _}) -> K end, gains(Abstract)), [_ | _] = Fs <- [[X || {K1, X} <- Told, K1 =:= K]],
               not lists:any(fun(X) -> abs(X - F) =< 0.04 * F end, Fs)].

%% Said at the end of the paragraph, once for each paper and kind. About(Sentence) -> [{Part, #{n, published}}];
%% Cite: with its reference (an abstract has none)
beside(T, About, Cite) ->
    {Ls, _} = lists:mapfoldl(fun(<<"#", _/binary>> = L, Seen) -> {L, Seen};
                                (L, Seen) ->
        New = [X || {N, K, _} = X <- stale(L, About), not is_map_key({N, K}, Seen)],
        {case New of
             [] -> L;
             _ -> iolist_to_binary([string:trim(L, trailing), [[" The published version of the paper reports ", W, [[" [", integer_to_binary(N), "]"] || Cite], "."] || {N, _, W} <- New]])
         end, lists:foldl(fun({N, K, _}, M) -> M#{{N, K} => true} end, Seen, New)}
    end, #{}, binary:split(T, <<"\n">>, [global])),
    iolist_to_binary(lists:join("\n", Ls)).

%% [{N, Kind, Words}]: what a paragraph gives only as the preprint has it
stale(L, About) ->
    lists:uniq([{N, K, W} || S <- rse_text:split(L), {X, #{n := N, published := [P]}} <- About(S), {K, W} <- missing(X, P), not told_in(W, L)]).

told_in(W, L) -> [F | _] = binary:split(W, <<" ">>), re:run(L, [<<"(?<![0-9.])">>, F, <<"\\s*(?:\x{d7}|x\\b|times)"/utf8>>], [unicode, {capture, none}]) =:= match.

%% For the table of versions: the clauses of the abstract that have the figures Ns, not the bare numbers
only_there(Abstract, Ns) ->
    Cl = re:split(plain(Abstract), <<"(?<=[^0-9])[.;,]\\s+|(?<=[0-9a-z%)])\\.\\s+(?=[A-Z])|\\s+and (?!by\\b)">>, [unicode, {return, binary}]),
    lists:uniq([rse_text:cut(string:trim(C, both, " .,;"), 170) || C <- Cl, lists:any(fun(N) -> lists:member(N, rse_text:numbers(C)) end, Ns)]).
