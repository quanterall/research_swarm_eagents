%% rse_proof.erl
%% The last look at a written text before it is set: what a reader would see at once and a
%% program can settle. A heading with nothing under it goes; one cut short ("... Efficiency via")
%% loses its last word; a name listed twice in a row ("ePC, ePC") and a sentence said twice stand once.
-module(rse_proof).
-export([text/1, sections/1]).

%% {Sections, #{What => N}}
sections(Ss) ->
    lists:mapfoldl(fun({H, Bs}, M0) ->
        {Bs1, M1} = lists:mapfoldl(fun({text, T}, M) -> {T1, Found} = text(T), {{text, T1}, maps:merge_with(fun(_, A, B) -> A + B end, M, Found)};
                                      (B, M) -> {B, M} end, M0, Bs),
        {{H, Bs1}, M1} end, #{}, Ss).

%% {Text, #{empty | doubled | repeated => N}}, only what was found
text(T0) ->
    Re = <<"\\b(\\p{L}[\\p{L}\\p{N}\\x{2013}-]*(?: [\\p{L}\\p{N}-]+)?)((?:, | and |, and )\\1)+\\b(?![-\\x{2013}])">>,
    {T1, Doubled} = case re:run(T0, Re, [global, unicode, {capture, first}]) of
        {match, Ms} -> {re:replace(T0, Re, <<"\\1">>, [global, unicode, {return, binary}]), length(Ms)};
        nomatch -> {T0, 0}
    end,
    {Ls, {_, Repeated}} = lists:mapfoldl(fun line/2, {#{}, 0}, binary:split(T1, <<"\n">>, [global])),
    {Out, Empty} = filled([L || L <- Ls, L =/= gone]),
    {iolist_to_binary(lists:join("\n", Out)), #{K => N || {K, N} <- [{empty, Empty}, {doubled, Doubled}, {repeated, Repeated}], N > 0}}.

line(<<"#", _/binary>> = L, Acc) -> {L, Acc};
line(L, {Seen, N}) ->
    %% long sentences only: a short one may well come again
    {Ss, {S1, N1}} = lists:mapfoldl(fun(S, {Sn, K}) ->
        Key = rse_text:norm(S),
        case byte_size(Key) > 50 andalso is_map_key(Key, Sn) of
            true -> {gone, {Sn, K + 1}};
            false -> {S, {Sn#{Key => true}, K}}
        end end, {Seen, N}, case L of <<>> -> []; _ -> rse_text:split(L) end),
    case {N1, [S || S <- Ss, S =/= gone]} of
        {N, _} -> {L, {S1, N}};
        {_, []} -> {gone, {S1, N1}};
        {_, Left} -> {iolist_to_binary(lists:join(" ", Left)), {S1, N1}}
    end.

filled([<<"#", _/binary>> = H | T]) ->
    {Blank, Rest} = lists:splitwith(fun(L) -> string:trim(L) =:= <<>> end, T),
    Bare = case Rest of [] -> true; [<<"#", _/binary>> | _] -> true; _ -> false end,
    {Out, N} = filled(Rest),
    case Bare of true -> {Out, N + 1}; false -> {[heading(H) | Blank] ++ Out, N} end;
filled([L | T]) -> {Out, N} = filled(T), {[L | Out], N};
filled([]) -> {[], 0}.

heading(H) -> string:trim(re:replace(H, <<"(?:\\s+(?:via|and|or|of|for|with|the|a|an|in|on|to|by|from|through))+\\s*$">>, <<>>, [{return, binary}])).
