%% rse_whole.erl
%% Is a study's report one piece? Its parts are written by separate calls of the model, so one may
%% speak of another as of somebody else's text ("a limitation the analysis omits"), say again in other
%% words what stands above it, or name one theme where there are four. Used while the report is
%% written (rse_study), and on the text as it is given out (rse_final). Pure text, no model.
-module(rse_whole).
-export([argues/1, unargued/1, alike/1, once/1, themes/1, narrow/2]).

-define(OTHERS, <<"What else the papers show">>).
-define(ALIKE, 0.6).                             %% shared words of two sentences, of all that they have
-define(LEAST, 14).                              %% words: shorter ones may be alike by chance

%% -- a part that argues with the report ------------------------------------------------------

%% "the analysis overlooks", "not covered in the analysis"; not "the analysis draws on 60 papers"
argues(S) -> at(S) =/= nomatch.

at(S) ->
    It = "\\b(?:the|this) (?:above |preceding |existing |written |main )?(?:analysis|draft)(?:['\x{2019}]s?)?",
    Re = unicode:characters_to_binary(
        [It, " (?:(?:also|either|entirely|largely|directly|explicitly|only|itself|wrongly) )*(?:omit|overlook|ignore|neglect|miss(?:es|ed)\\b|impl(?:y|ies|ied|ication)|claim|state|assert|assume|suggest|conclu|says?\\b|said\\b|"
         "(?:does|did|do) not\\b|fail|leaves? out|left out|overstate|understate)"
         "|\\b(?:contradict|qualif|challeng|undermin|refut|omit|overlook|ignor|neglect|cover|acknowledg|mention|address|discuss|captur|reflect|stated|claimed|implied|absent|missing|left out)\\w*"
         "(?: (?:\\w+ ){0,2}?(?:by|in|from))? ", It, "(?![\\w-])(?! of\\b)"]),
    case re:run(S, Re, [caseless, unicode, {capture, first}]) of {match, [{P, _}]} -> P; nomatch -> nomatch end.

%% {Text, Changed}: the clause that argues goes, and what the sentence says of its paper stays;
%% where the two cannot be parted, the sentence goes
unargued(T) ->
    Ss = [S || S <- lists:uniq(rse_text:split(T)), argues(S)],
    T1 = lists:foldl(fun(S, A) -> case cut(S) of <<>> -> A; New -> binary:replace(A, S, New) end end, T, Ss),
    {T2, _} = rse_text:sentences(T1, fun(S) -> not argues(S) end),
    {T2, length(Ss)}.

cut(S) ->
    Head = binary:part(S, 0, at(S)),
    case re:run(Head, <<"^(.*\\S)(?:[,;] |\\s?[\x{2014}\x{2013}]\\s?)(?!.*(?:[,;] |[\x{2014}\x{2013}]))"/utf8>>, [unicode, dotall, {capture, [1], binary}]) of
        {match, [Keep]} ->
            Gone = binary:part(S, byte_size(Keep), byte_size(S) - byte_size(Keep)),
            Whole = cites(Keep) andalso not cites(Gone) andalso not argues(Keep)
                %% "While [5] gains, the analysis ...": the first half is no sentence
                andalso re:run(Keep, <<"^(?:[-*] )?(?:While|Although|Though|Whereas|If|Since|Because)\\b">>, [{capture, none}]) =:= nomatch
                andalso balanced(Keep),
            case Whole of true -> <<(string:trim(Keep, trailing, " .,;"))/binary, ".">>; false -> <<>> end;
        nomatch -> <<>>
    end.

balanced(S) -> length(binary:matches(S, <<"(">>)) =:= length(binary:matches(S, <<")">>)).
cites(S) -> re:run(S, <<"\\[[0-9][0-9, ]*\\]">>, [{capture, none}]) =:= match.

%% -- the same said again in other words ------------------------------------------------------

%% [{Earlier, Later}] of the sentences [{Where, Sentence}]; what is alike to the letter is not told here
alike(L) ->
    Ws = [{X, K, sets:from_list(string:lexemes(K, " "), [{version, 2}])} || {_, S} = X <- L, K <- [rse_text:norm(S)]],
    alike([W || {_, _, Set} = W <- Ws, sets:size(Set) >= ?LEAST], []).

alike([], Out) -> lists:reverse(Out);
alike([{X, K, A} | Rest], Out) ->
    alike(Rest, lists:reverse([{X, Y} || {Y, K1, B} <- Rest, K1 =/= K, near(A, B)]) ++ Out).

near(A, B) ->
    {Na, Nb} = {sets:size(A), sets:size(B)},
    %% the sizes alone rule out most pairs
    min(Na, Nb) >= ?ALIKE * max(Na, Nb) andalso begin N = sets:size(sets:intersection(A, B)), N >= ?ALIKE * (Na + Nb - N) end.

%% {Text, Removed}: a list's point that says an earlier one again goes
once(T) ->
    Ls = binary:split(T, <<"\n">>, [global]),
    Points = [{I, L} || {I, <<"- ", _/binary>> = L} <- lists:enumerate(Ls)],
    Again = lists:usort([J || {{_, A}, {J, B}} <- [{X, Y} || {I, _} = X <- Points, {J, _} = Y <- Points, I < J], rse_text:norm(A) =:= rse_text:norm(B)]
                        ++ [J || {_, {J, _}} <- alike(Points)]),
    {iolist_to_binary(lists:join("\n", [L || {I, L} <- lists:enumerate(Ls), not lists:member(I, Again)])), length(Again)}.

%% -- a title of one theme among several ------------------------------------------------------

%% the names of an analysis's themes, from its headings
themes(Text) ->
    [H || L <- binary:split(iolist_to_binary(Text), <<"\n">>, [global]), {match, [H0]} <- [re:run(L, <<"^#+ +(.+)$">>, [unicode, {capture, [1], binary}])],
          H <- [string:trim(H0, both, " *:.#")], H =/= <<>>, H =/= ?OTHERS].

%% [Theme]: the title is just the name of this one of several themes
narrow(Title, Themes) ->
    T = stems(Title),
    case Themes of
        [_, _ | _] -> [X || X <- Themes, S <- [stems(X)], length(S) >= 3, length(S -- T) * 5 =< length(S), length(T -- S) =< 3];
        _ -> []
    end.

%% the words that carry a meaning, by their beginnings: "verified" and "verification" are one
stems(B) ->
    Stop = [<<"what">>, <<"when">>, <<"where">>, <<"which">>, <<"they">>, <<"their">>, <<"that">>, <<"this">>, <<"than">>, <<"through">>, <<"between">>, <<"against">>, <<"using">>, <<"into">>, <<"them">>,
            <<"versus">>, <<"trade">>, <<"offs">>, <<"tradeoffs">>, <<"toward">>, <<"towards">>, <<"practical">>, <<"future">>, <<"directions">>, <<"based">>, <<"driven">>, <<"study">>, <<"comparative">>, <<"comes">>],
    lists:uniq([string:slice(W, 0, 6) || W <- rse_text:words(B), string:length(W) >= 4, not lists:member(W, Stop)]).
