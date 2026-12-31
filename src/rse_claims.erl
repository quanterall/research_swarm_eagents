%% rse_claims.erl
%% What a written text says, held against what the study's own tables have. rse_rivals:wrong/2 finds
%% a figure, a factor or a win given to the wrong method; this finds what it does not see:
%%   sides   "iTransformer, which X beats in dynamic energy", when it is the other way round
%%   pairs   "less energy than ICON-LM (2.7 vs 6.5 mJ)", when 6.5 is no figure of ICON-LM
%%   turned  "RRSI (68.35), which beats CLS-RSI (77.11)", when the winner's figure is the worse one
%%   ranked  "the strongest baseline is Zero-Shot", when it is not, or is an oracle
%%   signed  "a 0.42 pp drop from FP32", when the paper has +0.42, and against something else
%%   ranges  "2.2-6.7x below the others", when at 2.2 the other is the better one
%% and it says what a text leaves out (fair/2), what a paper itself concedes (admits/1), which
%% papers a sentence speaks of where (parts/2), and takes out what is no part of a text (tidy/1).
-module(rse_claims).
-export([pairs/3, wrong/3, parts/2, fair/2, admits/1, tidy/1, estimated/2, read_in_full/2, mislabelled/2]).

%% [Why]: only what is certain
wrong(S, Gs, Rs) -> lists:uniq(turned(S, Gs) ++ ranked(S, Gs) ++ sides(S, Gs) ++ pairs(S, Gs, Rs) ++ signed(S, Rs) ++ ranges(S, Gs)).

%% -- who is better -----------------------------------------------------------------------------

%% "N (111 mJ), which X trails in total energy but beats in dynamic energy and latency"
sides(S, Gs) ->
    Names = lists:uniq([N || #{<<"rows">> := Rs} <- Gs, #{<<"own">> := false, <<"name">> := N} <- Rs]),
    [iolist_to_binary([N, " is ", case Won of true -> "the better"; false -> "the worse" end, " one in ", What, " in the paper's table"])
     || N <- Names,
        {match, Ms} <- [re:run(S, [rse_rivals:name(N), <<"(?:\\s*\\([^()]*\\))*,?\\s+(?:which|that|whom)\\s+([^;]{3,220})">>], [global, unicode, caseless, {capture, [1], binary}])],
        [Clause] <- Ms, {Won, Text} <- verbs(Clause), {Kind, Power, What} <- quantities(Text),
        Xs <- [[X || #{<<"kind">> := K, <<"power">> := P} = G <- Gs, K =:= Kind, Power =:= any orelse P =:= Power, X <- against(G, N)]], Xs =/= [],
        case Won of true -> lists:max(Xs) < 0.98; false -> lists:min(Xs) > 1.02 end].

%% "A (13.3), which beats B (68.9)", and "A reaches 13.3, beating B": both names stand in one table of
%% the paper, and there A is the worse one. With both figures in the sentence only the tables that have them count.
turned(S, Gs) ->
    Fs = rse_text:numbers(S),
    lists:uniq([iolist_to_binary([A, " is the worse one of the two in the paper's table: ", VA, " against ", VB, " of ", B])
     || #{<<"rows">> := Rs0} <- Gs, #{<<"name">> := A} <- Rs0, #{<<"name">> := B} <- Rs0, A =/= B, wins(S, A, B, [N || #{<<"name">> := N} <- Rs0]),
        Both <- [[{G, X, Y} || #{<<"rows">> := Rs} = G <- Gs, #{<<"name">> := A1, <<"value">> := X} <- Rs, A1 =:= A, #{<<"name">> := B1, <<"value">> := Y} <- Rs, B1 =:= B]],
        Of <- [case [T || {_, X, Y} = T <- Both, has(X, Fs), has(Y, Fs)] of [] -> Both; L -> L end],
        lists:all(fun({G, X, Y}) -> rse_rivals:worse(G, X, Y, 0.02) end, Of), {_, VA, VB} <- [hd(Of)]]).

has(V, Fs) -> lists:any(fun(F) -> about(F, V) end, Fs).

%% is A said to beat B? Only when nothing stands between that could turn it round
wins(S, A, B, Names) ->
    Aside = <<"(?:\\s*\\[[0-9, ]+\\])?(?:\\s*\\([^()]{0,90}\\))?">>,
    Direct = [rse_rivals:name(A), Aside, <<",?\\s*(?:(?:which|that)\\s+)?(?:beats?|outperforms?|surpass(?:es)?|exceeds?)\\s+(?:the\\s+)?">>, rse_rivals:name(B)],
    Reaching = [rse_rivals:name(A), Aside, <<"\\s+(?:achieves|reaches|attains|gets|scores|has)\\s+([^;:]{1,110}?),\\s+(?:beating|outperforming|surpassing|exceeding)\\s+(?:the\\s+)?">>, rse_rivals:name(B)],
    re:run(S, Direct, [unicode, caseless, {capture, none}]) =:= match orelse
        case re:run(S, Reaching, [unicode, caseless, {capture, [1], binary}]) of
            {match, [Between]} -> not lists:any(fun(N) -> re:run(Between, rse_rivals:name(N), [unicode, caseless, {capture, none}]) =:= match end, Names);
            nomatch -> false
        end.

%% "the strongest baseline in its tables is N"
ranked(S, Gs) ->
    Said = fun(N) -> re:run(S, [<<"\\b(?:strongest|best)\\s+(?:other|baseline|competitor|rival|competing method|other method)\\b[^.;:(]{0,60}?\\bis\\s+(?:the\\s+)?">>, rse_rivals:name(N)], [unicode, caseless, {capture, none}]) =:= match end,
    [case rse_rivals:rival(N) of
         false -> <<N/binary, " is a ceiling, or the paper's own method without a part, and no competitor">>;
         true -> iolist_to_binary([N, " is not the strongest other method in any table of the paper; ", lists:join(", ", lists:uniq(Best)), " is"])
     end || N <- lists:uniq([N || #{<<"rows">> := Rs} <- Gs, #{<<"own">> := false, <<"name">> := N} <- Rs]), Said(N),
            Best <- [[M || #{<<"rows">> := Rs} = G <- Gs, lists:any(fun(#{<<"name">> := X}) -> X =:= N end, Rs), {_, #{<<"name">> := M}, _} <- [rse_rivals:strongest(G)]]],
            not rse_rivals:rival(N) orelse Best =/= [] andalso not lists:member(N, Best)].

%% [{Is the paper's own said to win?, the words after "in"}]
verbs(C) ->
    Re = <<"\\b(trails?|loses to|lags(?: behind)?|beats?|outperforms?|surpass(?:es)?|exceeds?)\\b(?:\\s+it)?\\s+in\\s+(.*?)(?=\\b(?:trails?|loses to|lags|beats?|outperforms?|surpass(?:es)?|exceeds?)\\b|\\.(?:\\s|$)|$)">>,
    case re:run(C, Re, [global, unicode, caseless, {capture, [1, 2], binary}]) of
        {match, Ms} -> [{re:run(V, <<"^(?:trail|los|lag)">>, [caseless, {capture, none}]) =:= nomatch, T} || [V, T] <- Ms];
        nomatch -> []
    end.

quantities(T) ->
    Has = fun(Re) -> re:run(T, Re, [caseless, {capture, none}]) =:= match end,
    Total = Has(<<"\\btotal energy">>), Dynamic = Has(<<"\\bdynamic energy">>),
    [{<<"energy">>, <<"total">>, "total energy"} || Total] ++ [{<<"energy">>, <<"dynamic">>, "dynamic energy"} || Dynamic]
    ++ [{<<"energy">>, any, "energy"} || not Total, not Dynamic, Has(<<"\\benergy">>)]
    ++ [{<<"time">>, any, "speed"} || Has(<<"\\b(?:latency|speed|throughput)">>)] ++ [{<<"accuracy">>, any, "accuracy"} || Has(<<"\\baccura">>)].

%% how many times better the paper's best is than N, where a group has both
against(#{<<"rows">> := Rs} = G, N) ->
    case [R || #{<<"own">> := false, <<"name">> := M} = R <- Rs, rse_rivals:same(M, N)] of
        [] -> [];
        Of -> case rse_rivals:strongest(G#{<<"rows">> := [R || #{<<"own">> := true} = R <- Rs] ++ Of}) of {_, _, X} -> [X]; none -> [] end
    end.

%% -- figures set side by side ---------------------------------------------------------------------

%% "A vs B" beside a method's name, when A is the paper's own figure and B nobody's in that table
pairs(S, Gs, Rs) ->
    Known = [V || #{<<"rows">> := Rows} <- Gs, #{<<"value">> := V} <- Rows] ++ [V || R <- Rs, K <- [<<"against_value">>], #{K := V} <- [R]],
    Is = fun(F, Vs) -> lists:any(fun(V) -> about(F, V) end, Vs) end,
    %% "1,047" is one figure, not a 1
    Plain = re:replace(S, <<"(?<=[0-9]),(?=[0-9]{3}(?![0-9]))">>, <<>>, [global, {return, binary}]),
    case re:run(Plain, <<"(?<![0-9.,])([0-9]+(?:\\.[0-9]+)?)\\s*[^\\s0-9(),;]{0,10}\\s*(?:\\bvs\\.?|\\bversus|\\bagainst|\\bcompared (?:to|with))\\s+([0-9]+(?:\\.[0-9]+)?)(?![0-9])">>, [global, unicode, {capture, [1, 2], binary}]) of
        {match, Ms} ->
            lists:uniq([iolist_to_binary([B, " is not a figure of ", N, " in the paper's table (", N, " has ", V, ")"])
             || [X, Y] <- Ms, {A, B} <- [{X, Y}, {Y, X}], not Is(B, Known), #{<<"rows">> := Rows} <- Gs,
                Is(A, [V || #{<<"own">> := true, <<"value">> := V} <- Rows]),
                #{<<"own">> := false, <<"name">> := N, <<"value">> := V} <- Rows, re:run(S, rse_rivals:name(N), [unicode, caseless, {capture, none}]) =:= match]);
        nomatch -> []
    end.

%% 81 is 80.70, to the places given
about(F, V) ->
    case rse_rivals:number(V) of
        none -> false;
        X -> D = case binary:split(F, <<".">>) of [_, Dec] -> byte_size(Dec); _ -> 0 end,
             D =< 6 andalso abs(X - rse_rivals:number(F)) =< 0.5001 * math:pow(10, -D)
    end.

%% -- gains and losses in points -------------------------------------------------------------------

signed(S, Rs) ->
    Re = <<"([0-9]+(?:\\.[0-9]+)?)\\s*(?:pp|percentage points?|points?)\\s+(?:accuracy\\s+)?(drop|loss|decrease|degradation|gain|increase|improvement)\\b([^.;,()]{0,40})">>,
    Signed = [{F, P, R} || #{<<"value">> := V, <<"unit">> := U} = R <- Rs, re:run(U, <<"^(?:pp|%|points?|percentage)">>, [caseless, {capture, none}]) =:= match,
                           {match, [P, F]} <- [re:run(V, <<"^(\\+|-|\x{2212})([0-9.]+)$"/utf8>>, [unicode, {capture, [1, 2], binary}])]],
    case re:run(S, Re, [global, unicode, caseless, {capture, [1, 2, 3], binary}]) of
        {match, Ms} ->
            [W || [F, Word, After] <- Ms, Of <- [[{P, R} || {F1, P, R} <- Signed, F1 =:= F]], Of =/= [],
                  Down <- [re:run(Word, <<"^(?:drop|loss|decrease|degradation)">>, [caseless, {capture, none}]) =:= match],
                  W <- case [R || {P, R} <- Of, (P =:= <<"+">>) =/= Down] of
                      [] -> [{_, R} | _] = Of, [iolist_to_binary([F, " is a ", case Down of true -> "gain"; false -> "loss" end, " in the paper", versus(R)])];
                      Fit -> [iolist_to_binary([F, " is", versus(R), " in the paper"]) || R <- [hd(Fit)], lists:all(fun(X) -> other(After, X) end, Fit)]
                  end];
        nomatch -> []
    end.

versus(#{<<"against">> := A}) -> [" against ", A];
versus(_) -> [].

%% "from FP32", when the paper subtracts an INT8
other(After, #{<<"against">> := A}) ->
    case {rse_evidence:bits(After), rse_evidence:bits(A)} of {[_ | _] = X, [_ | _] = Y} -> X -- Y =:= X; _ -> false end;
other(_, _) -> false.

%% -- a range of factors ------------------------------------------------------------------------------

ranges(S, Gs) ->
    case re:run(S, <<"(?<![0-9.])([0-9]+(?:\\.[0-9]+)?)\\s*[-\x{2013}]\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(?:\x{d7}|x\\b|times\\b)\\s*([^.;,]{0,40})"/utf8>>, [global, unicode, {capture, [1, 2, 3], binary}]) of
        {match, Ms} ->
            All = [{N, X} || #{<<"kind">> := <<"energy">>, <<"rows">> := Rs} = G <- Gs, #{<<"own">> := false, <<"name">> := N} <- Rs, X <- against(G, N)],
            Near = fun(F, X) -> abs(X - F) =< 0.03 * F end,
            [iolist_to_binary([F, " times is by how much ", N, " is the better one"])
             || [A, B, Word] <- Ms, re:run(Word, <<"\\b(?:below|lower|less|better|under)\\b">>, [caseless, {capture, none}]) =:= match, F <- [A, B],
                X0 <- [rse_rivals:number(F)], not lists:any(fun({_, X}) -> Near(X0, X) end, All), {N, X} <- lists:sublist([{N, X} || {N, X} <- All, X < 1, Near(X0, 1 / X)], 1), X < 1];
        nomatch -> []
    end.

%% -- which paper a part of a sentence is about ----------------------------------------------------------

%% [{Part, N}] of a sentence with several references. Names: #{N => [the names of its method]}. A
%% reference beside its paper's name begins that paper's part, whichever stands first ("[1] IFICON is ...,
%% while [2] Firefly", "CLANE [9] runs ..., S4D [28] is"); else a part is the words that lead to a reference.
parts(S, Names) ->
    {match, Ms} = case re:run(S, <<"\\[[0-9][0-9, ]*\\]">>, [global, {capture, first}]) of nomatch -> {match, []}; M -> M end,
    Cites = [{At, L, [binary_to_integer(X) || X <- string:lexemes(binary:part(S, At, L), "[], ")]} || [{At, L}] <- Ms],
    Starts = lists:append([case Ns of [N] -> named(S, At, L, N, maps:get(N, Names, [])); _ -> [] end || {At, L, Ns} <- Cites]),
    case Starts of
        [] -> [{X, N} || X <- re:split(S, <<"(?<=\\])">>, [{return, binary}]), {match, [_ | _] = Cs} <- [re:run(X, <<"\\[([0-9][0-9, ]*)\\]">>, [global, {capture, [1], binary}])],
                         [N] <- [lists:usort([binary_to_integer(Z) || [C] <- Cs, Z <- string:lexemes(C, ", ")])]];
        _ ->
            %% a reference without a name begins a part too, of its own paper
            All = lists:usort(Starts ++ [{At, N} || {At, _, [N]} <- Cites, not lists:any(fun({B, M}) -> M =:= N andalso B =< At andalso At - B < 80 end, Starts)] ++ [{At, many} || {At, _, [_, _ | _]} <- Cites]),
            Ends = [E || {E, _} <- tl(All)] ++ [byte_size(S)],
            [{binary:part(S, From, To - From), N} || {{From, N}, To} <- lists:zip(All, Ends), N =/= many]
    end.

named(S, At, L, N, Names) ->
    After = binary:part(S, At + L, byte_size(S) - At - L), Before = binary:part(S, 0, At),
    Re = fun(X) -> re:replace(X, <<"[^\\p{L}\\p{N} ]">>, <<"\\\\&">>, [global, unicode, {return, binary}]) end,
    Is = [X || X <- Names, byte_size(X) > 2],
    case [B || X <- Is, {match, [{B, _}]} <- [re:run(Before, [<<"(?<![\\p{L}\\p{N}-])">>, Re(X), <<"[\\p{L}\\p{N}-]*\\s*$">>], [unicode, {capture, first}])]] of
        [_ | _] = Bs -> [{lists:min(Bs), N}];
        [] -> [{At, N} || lists:any(fun(X) -> re:run(After, [<<"^\\s*">>, Re(X)], [unicode, {capture, none}]) =:= match end, Is)]
    end.

%% -- what is left out ------------------------------------------------------------------------------------

%% A paragraph that tells of a paper's gain in energy, and not that another method in the paper's own
%% table needs less, or of what its authors concede, gets it said at its end; once a text for each.
%% About(Sentence) -> [{Part, #{n, rivals, admits}}]
fair(Text, About) ->
    {Ls, _} = lists:mapfoldl(fun(<<"#", _/binary>> = L, Seen) -> {L, Seen};
                                (L, Seen) ->
        Told = [{N, W, By} || S <- rse_text:split(L), {X, #{n := N, rivals := Gs, admits := As}} <- About(S),
                              {W, By} <- [{rse_rivals:better_one(X, Gs), other} | [{A, admits} || rse_rivals:gains(X), A <- lists:sublist(As, 1)]], W =/= <<>>],
        {Add, Seen1} = lists:foldl(fun({N, W, By}, {Acc, Sn}) ->
                                       case is_map_key({N, By}, Sn) orelse said(W, By, L) of
                                           true -> {Acc, Sn};
                                           false -> {Acc ++ [phrase(N, W, By)], Sn#{{N, By} => true}}
                                       end end, {[], Seen}, Told),
        {case Add of [] -> L; _ -> iolist_to_binary([string:trim(L, trailing), [[" ", A] || A <- Add]]) end, Seen1}
    end, #{}, binary:split(Text, <<"\n">>, [global])),
    iolist_to_binary(lists:join("\n", Ls)).

phrase(N, {Name, Q, V, Basis, Own}, other) ->
    iolist_to_binary(["In the paper's own table, however, ", Name, " needs less: ", V, " against ", Own, " (", Q, "; ", Basis, ") [", integer_to_binary(N), "]."]);
phrase(N, Quote, admits) -> iolist_to_binary(["Its authors concede: \"", string:trim(Quote, trailing, "."), "\" [", integer_to_binary(N), "]."]).

said({Name, _, _, _, _}, other, L) -> re:run(L, rse_rivals:name(Name), [unicode, caseless, {capture, none}]) =:= match andalso re:run(L, <<"\\b(?:less|lower|better|trails?|above|more|higher)\\b">>, [{capture, none}]) =:= match;
said(Q, admits, L) -> Ws = [W || W <- lists:uniq(string:lexemes(rse_text:norm(Q), " ")), byte_size(W) >= 7], In = rse_text:norm(L), length([W || W <- Ws, binary:match(In, W) =/= nomatch]) >= max(3, length(Ws) div 2).

%% The sentences in which a paper says itself where others do better
admits(Page) ->
    Flat = re:replace(Page, <<"\\s+">>, <<" ">>, [global, unicode, {return, binary}]),
    lists:sublist(lists:uniq([S || S <- rse_text:split(Flat), byte_size(S) < 400, re:run(S, <<"\\b(?:is|are) not competitive (?:with|to|against)\\b">>, [{capture, none}]) =:= match]), 2).

%% -- small ------------------------------------------------------------------------------------------------

%% the software's own remarks, copied into the text, and brackets whose references were taken out
tidy(T) ->
    lists:foldl(fun({Re, By}, X) -> re:replace(X, Re, By, [global, unicode, {return, binary}]) end, T,
                [{<<"\\s*\\((?:SOFTWARE (?:FOUND|ASKS))\\b(?:[^()]|\\([^()]*\\))*\\)">>, <<>>}, {<<"\\s*\\(\\s*(?:(?:e\\.g\\.|i\\.e\\.|see|cf\\.)[\\s,;]*|[,;][\\s,;]*)\\)">>, <<>>}]).

%% "[1], [5], [28] report only estimated energy": those that are not known to have only estimates go
estimated(S, Only) ->
    case re:run(S, <<"((?:\\[[0-9][0-9, ]*\\](?:,? and |,? )?){3,})(?=\\s*(?:\\w+ ){0,3}(?:only )?(?:simulated|estimated|computed)\\b)">>, [unicode, {capture, [1], binary}]) of
        {match, [L]} ->
            Ns = [binary_to_integer(X) || X <- string:lexemes(re:replace(L, <<"[^0-9]+">>, <<" ">>, [global, {return, binary}]), " ")],
            case [N || N <- Ns, lists:member(N, Only)] of
                Ns -> S;
                [] -> <<>>;
                Kept -> binary:replace(S, L, iolist_to_binary([lists:join(", ", [["[", integer_to_binary(N), "]"] || N <- Kept]), " "]))
            end;
        nomatch -> S
    end.

%% "reads 4 in full", when 40 were
read_in_full(T, N) ->
    lists:foldl(fun(Re, X) -> re:replace(X, Re, [<<"\\g{1}">>, integer_to_binary(N), <<"\\g{2}">>], [global, unicode, {return, binary}]) end, T,
                [<<"\\b(read(?:s|ing)? )[0-9]+((?: papers| of them)? in full\\b)">>, <<"()\\b[0-9]+((?: papers)?(?: were| are)? read in full\\b)">>]).

%% A calculation said to be against a method, with none of that method's figures in it
mislabelled(#{<<"says">> := W, <<"left">> := L}, Gs) ->
    Fs = rse_text:numbers(L),
    case re:run(W, <<"\\b(?:vs\\.?|versus|against|over|compared (?:to|with))\\s+(.+)$">>, [unicode, caseless, {capture, [1], binary}]) of
        {match, [Whom]} ->
            Own = [V || #{<<"rows">> := Rs} <- Gs, #{<<"own">> := true, <<"value">> := V} <- Rs],
            Of = [V || #{<<"rows">> := Rs} = G <- Gs, touches(G, Fs), #{<<"own">> := false, <<"name">> := N, <<"value">> := V} <- Rs, re:run(Whom, [<<"^">>, rse_rivals:name(N)], [unicode, caseless, {capture, none}]) =:= match],
            Of =/= [] andalso lists:any(fun(F) -> lists:any(fun(V) -> about(F, V) end, Own) end, Fs) andalso not lists:any(fun(F) -> lists:any(fun(V) -> about(F, V) end, Of) end, Fs);
        nomatch -> false
    end;
mislabelled(_, _) -> false.

touches(#{<<"rows">> := Rs}, Fs) -> lists:any(fun(#{<<"own">> := O, <<"value">> := V}) -> O andalso lists:any(fun(F) -> about(F, V) end, Fs) end, Rs).
