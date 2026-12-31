%% rse_text.erl
%% Text out of web pages, and what research looks for in it: links, addresses, numbers.
%% Everything here is a pure function of untrusted input; no atom is made from it.
-module(rse_text).
-export([html/1, title/1, links/2, emails/1, phones/1, resolve/2, utf8/1, to_bin/1, norm/1, words/1, phrase/1, phrases/1, cut/2,
         entities/1, json/1, document/2, numbers/1, grounded/2, sentences/2, split/1, uncited/1, pmap/2, today/0, day/1, str/1]).

%% UTF-8 as it is; anything else read as Latin-1, so that no page fails for its encoding.
utf8(B) ->
    case unicode:characters_to_binary(B) of
        U when is_binary(U) -> U;
        _ -> unicode:characters_to_binary(B, latin1)
    end.

to_bin(B) when is_binary(B) -> B;
to_bin(A) when is_atom(A) -> atom_to_binary(A);
to_bin(T) when is_tuple(T) -> iolist_to_binary(lists:join(" ", [to_bin(E) || E <- tuple_to_list(T)]));
to_bin(X) -> iolist_to_binary(io_lib:format("~0tp", [X])).

%% The page's readable text, a line per block.
html(Bin) ->
    B = re(utf8(Bin), <<"<!--.*?-->|<(script|style|noscript|svg|template)\\b.*?</\\1\\s*>">>, <<" ">>),
    B1 = re(B, <<"<(br|/p|/div|/li|/tr|/h[1-6]|/td|/th|/section|/article|/title|/dd|/dt)\\b[^>]*>">>, <<"\n">>),
    B2 = entities(re(B1, <<"<[^>]*>">>, <<" ">>)),
    B3 = re(B2, <<"[ \\t\\x{a0}\\r]+">>, <<" ">>),
    string:trim(re(B3, <<" ?\\n[ \\n]*">>, <<"\n">>)).

title(Bin) ->
    case re:run(utf8(Bin), <<"<title[^>]*>(.*?)</title">>, [caseless, dotall, unicode, {capture, [1], binary}]) of
        {match, [T]} -> string:trim(re(entities(T), <<"\\s+">>, <<" ">>));
        _ -> <<>>
    end.

re(B, Re, With) -> re:replace(B, Re, With, [global, caseless, dotall, unicode, {return, binary}]).

entities(B) ->
    case binary:split(B, <<"&">>, [global]) of
        [_] -> B;
        [H | T] -> iolist_to_binary([H | [entity(P) || P <- T]])
    end.

entity(P) ->
    case binary:split(P, <<";">>) of
        [E, R] when byte_size(E) =< 8 ->
            case char(E) of none -> [<<"&">>, P]; C -> [<<C/utf8>>, R] end;
        _ -> [<<"&">>, P]
    end.

char(<<"amp">>) -> $&; char(<<"lt">>) -> $<; char(<<"gt">>) -> $>; char(<<"quot">>) -> $";
char(<<"apos">>) -> $'; char(<<"nbsp">>) -> 32;
char(<<"#x", H/binary>>) -> code(H, 16);
char(<<"#X", H/binary>>) -> code(H, 16);
char(<<"#", D/binary>>) -> code(D, 10);
char(_) -> none.

code(B, Base) ->
    try binary_to_integer(B, Base) of
        N when N >= 32, N < 16#D800; N > 16#DFFF, N =< 16#10FFFF; N =:= 10 -> N;
        _ -> none
    catch _:_ -> none
    end.

%% [{Url, Text}] of the page's links, http(s) only, resolved against its address.
links(Bin, Base) ->
    case re:run(utf8(Bin), <<"<a\\s[^>]*?href\\s*=\\s*[\"']([^\"'>]+)[\"'][^>]*>(.*?)</a">>,
                [global, caseless, dotall, unicode, {capture, [1, 2], binary}]) of
        {match, Ms} -> [{U, html(T)} || [H, T] <- Ms, U <- [resolve(Base, entities(H))], U =/= none];
        _ -> []
    end.

%% A link's address, absolute and without its fragment; none unless it is http(s).
resolve(Base, Ref0) ->
    Ref = string:trim(Ref0),
    try uri_string:resolve(escape(Ref), Base, [return_map]) of
        #{scheme := S, host := H} = U when (S =:= <<"http">> orelse S =:= <<"https">>), H =/= <<>> ->
            case uri_string:recompose(maps:remove(fragment, U)) of B when is_binary(B) -> B; _ -> none end;
        _ -> none
    catch _:_ -> none
    end.

%% characters no URI may hold (spaces, letters beyond ASCII), as browsers send them
escape(B) -> << <<(case C > 32 andalso C < 127 of true -> <<C>>; false -> <<"%", (binary:encode_hex(<<C>>))/binary>> end)/binary>>
                || <<C>> <= B >>.

emails(Bin) ->
    Text = entities(utf8(Bin)),
    case re:run(Text, <<"(?<![\\w.%+-])[a-z0-9][a-z0-9._%+-]{0,63}@(?:[a-z0-9-]+\\.)+[a-z]{2,24}(?![\\w-])">>,
                [global, caseless, {capture, first, binary}]) of
        {match, Ms} -> uniq([string:lowercase(E) || [E] <- Ms, real_email(string:lowercase(E))]);
        _ -> []
    end.

%% not an image's name (logo@2x.png), nor a template's example
real_email(E) ->
    [_, Dom] = binary:split(E, <<"@">>),
    Ext = lists:last(binary:split(Dom, <<".">>, [global])),
    not lists:member(Ext, [<<"png">>, <<"jpg">>, <<"jpeg">>, <<"gif">>, <<"svg">>, <<"webp">>, <<"js">>, <<"css">>])
        andalso not lists:member(Dom, [<<"example.com">>, <<"example.org">>, <<"domain.com">>, <<"email.com">>,
                                       <<"yourdomain.com">>, <<"sentry.io">>, <<"wixpress.com">>, <<"sentry.wixpress.com">>]).

%% The numbers a page itself marks as telephones (tel: links).
phones(Bin) ->
    case re:run(utf8(Bin), <<"href\\s*=\\s*[\"']\\s*tel:([^\"']+)[\"']">>, [global, caseless, {capture, [1], binary}]) of
        {match, Ms} -> uniq([P || [P0] <- Ms, P <- [phone(uri_string:percent_decode(P0))], P =/= none]);
        _ -> []
    end.

phone(P) when is_binary(P) ->
    N = << <<C>> || <<C>> <= P, (C >= $0 andalso C =< $9) orelse C =:= $+ >>,
    case byte_size(N) of L when L >= 7, L =< 17 -> N; _ -> none end;
phone(_) -> none.

uniq(L) -> lists:uniq(L).

%% For comparing: lower case, letters and digits only, single spaces.
norm(B) -> string:trim(re(string:lowercase(utf8(B)), <<"[^\\p{L}\\p{N}]+">>, <<" ">>)).

%% the words that carry a query's meaning
words(B) ->
    Stop = [<<"the">>, <<"and">>, <<"for">>, <<"with">>, <<"from">>, <<"all">>, <<"of">>, <<"in">>, <<"on">>, <<"to">>,
            <<"a">>, <<"an">>, <<"by">>, <<"or">>, <<"about">>, <<"latest">>, <<"recent">>, <<"new">>, <<"papers">>,
            <<"paper">>, <<"research">>, <<"studies">>],
    lists:uniq([W || W <- string:lexemes(norm(B), " "), not lists:member(W, Stop)]).

%% The query's words as one phrase, without an "AI" that few texts have there
%% ("brain-inspired AI" -> "brain inspired").
phrase(Q) ->
    Ws = words(Q),
    Core = Ws -- [<<"ai">>, <<"artificial">>, <<"intelligence">>],
    iolist_to_binary(lists:join(" ", case Core of [_, _ | _] -> Core; _ -> Ws end)).

%% "neural network AND plasma": two phrases, both wanted
phrases(Q) -> [P || Part <- binary:split(Q, <<" AND ">>, [global]), P <- [phrase(Part)], P =/= <<>>].

%% A page's text by its type: {ok, Text} | {error, Why}. PDFs through eagent's reader, when
%% eagent is on the node.
document(Type, B) ->
    case {binary:match(Type, <<"html">>), binary:match(Type, <<"text/">>), binary:match(Type, <<"pdf">>)} of
        {nomatch, nomatch, nomatch} -> {error, not_text};
        {nomatch, nomatch, _} ->
            case code:ensure_loaded(eagent_pdf) of
                {module, _} -> try {ok, eagent_pdf:text(B)} catch _:_ -> {error, unreadable_pdf} end;
                _ -> {error, pdf_needs_eagent}
            end;
        {nomatch, _, _} -> {ok, utf8(B)};
        _ -> {ok, html(B)}
    end.

%% The numbers in a text that say something (two digits, or a fraction): 1,250.50 is 1250.5; the
%% digits of a name (ZCU104) are none.
numbers(B) ->
    case re:run(B, <<"(?<![A-Za-z0-9.])[0-9][0-9,]*(?:\\.[0-9]+)?">>, [global, {capture, first, binary}]) of
        {match, Ms} -> lists:usort([N || [M] <- Ms, N <- [number(binary:replace(M, <<",">>, <<>>, [global]))], byte_size(N) > 1]);
        _ -> []
    end.
number(N) ->
    case binary:match(N, <<".">>) of
        nomatch -> N;
        _ -> string:trim(string:trim(N, trailing, "0"), trailing, ".")
    end.

%% A model's text without the sentences whose numbers its material does not have:
%% {Text, Removed}. Material(Cited) gives the text to look in for a sentence that cites [n]s.
grounded(Text, Material) -> sentences(Text, fun(S) -> borne_out(S, Material) end).

%% A document's own reference numbers taken out: its [1] is not our [1]. A page has them as "[ 27 ]"
%% too. No list numbers from 0: "[0, 6]" is a range.
uncited(B) -> re:replace(B, <<"\\s?\\[\\s*[1-9][0-9]*(?:\\s*(?:,|-|–)\\s*[1-9][0-9]*)*\\s*\\]"/utf8>>, <<>>, [global, unicode, {return, binary}]).

in_sentences(L) ->
    re:split(L, <<"(?<=[.!?])(?<!\\bal\\.)(?<!e\\.g\\.)(?<!i\\.e\\.)(?<!vs\\.)(?<!Fig\\.)(?<!Eq\\.)\\s+(?=[\\p{Lu}\\[(])">>, [unicode, {return, binary}]).

%% Of a long sentence that is not all right, the parts between semicolons that are; and one
%% that is spoilt only by its last words ("... - none of them shows it") without these.
kept(S, IsOk) ->
    case IsOk(S) of
        true -> [S];
        false ->
            Cut = re:replace(S, <<"\\s*[\\x{2014}\\x{2013};,]\\s*(?:and |but |so |yet )?(?:none|no (?:paper|study|work)s?)\\b[^\\x{2014}]*$">>, <<".">>, [unicode, caseless, {return, binary}]),
            case Cut =/= S andalso IsOk(Cut) of
                true -> [Cut];
                false ->
                    Parts = binary:split(S, <<"; ">>, [global]),
                    case [P || P <- Parts, IsOk(P)] of
                        [_ | _] = Ps when length(Parts) > 1, hd(Ps) =:= hd(Parts) -> [<<(string:trim(iolist_to_binary(lists:join("; ", Ps)), trailing, ".;"))/binary, ".">>];
                        _ -> []
                    end
            end
    end.

%% all of them, without the headings
split(Text) -> [S || L <- binary:split(Text, <<"\n">>, [global]), not is_heading(L), S <- in_sentences(L), S =/= <<>>].
is_heading(<<"#", _/binary>>) -> true;
is_heading(_) -> false.

%% The sentences for which Ok says true, headings kept: {Text, Removed}
sentences(Text, IsOk) ->
    {Ls, Bad} = lists:mapfoldl(fun(L, Bad0) ->
        case L of
            <<"#", _/binary>> -> {L, Bad0};
            _ ->
                Ss = in_sentences(L),
                Ok = lists:append([kept(S, IsOk) || S <- Ss]),
                {iolist_to_binary(lists:join(" ", Ok)), Bad0 + length([1 || S <- Ss, not IsOk(S)])}
        end end, 0, binary:split(Text, <<"\n">>, [global])),
    {string:trim(iolist_to_binary(lists:join("\n", Ls))), Bad}.

borne_out(S, Material) ->
    Re = <<"\\[[0-9][0-9, ]*\\]">>,
    Cited = case re:run(S, Re, [global, {capture, first, binary}]) of
        {match, Ms} -> lists:usort([binary_to_integer(N) || [M] <- Ms, N <- string:lexemes(M, "[], ")]);
        _ -> []
    end,
    case numbers(re:replace(S, Re, <<>>, [global, {return, binary}])) of
        [] -> true;
        Ns -> Ns -- numbers(iolist_to_binary(Material(Cited))) =:= []
    end.

today() -> day(erlang:system_time(second)).
day(S) -> {{Y, M, D}, _} = calendar:system_time_to_universal_time(S, second), iolist_to_binary(io_lib:format("~b-~2..0b-~2..0b", [Y, M, D])).
str(X) -> unicode:characters_to_list(to_bin(iolist_to_binary(X))).

%% F over the list, all at once, in order (the model's gate says how many run together)
pmap(F, L) ->
    Me = self(),
    Refs = [begin Ref = make_ref(), spawn_link(fun() -> Me ! {Ref, F(X)} end), Ref end || X <- L],
    [receive {Ref, R} -> R end || Ref <- Refs].

%% At most N characters, on a character's boundary.
cut(B, N) -> case string:length(B) > N of true -> string:slice(B, 0, N); false -> B end.

%% The JSON object in a model's answer, whatever it wrote around it.
json(B) ->
    case {binary:match(B, <<"{">>), binary:matches(B, <<"}">>)} of
        {{S, _}, [_ | _] = Es} ->
            {E, _} = lists:last(Es),
            case E > S of
                true ->
                    J = binary:part(B, S, E - S + 1),
                    try {ok, #{} = json:decode(J)}
                    catch _:_ ->
                        %% a formula in a quotation (\alpha, \( ) is no escape of JSON's
                        try {ok, #{} = json:decode(escapes(J))}
                        catch _:_ ->
                            try {ok, #{} = json:decode(quotes(escapes(J), out))}
                            catch _:_ -> error end
                        end
                    end;
                false -> error
            end;
        _ -> error
    end.

%% a double quote inside a text ("a" and "b" as one value): only one that a , : } or ] follows ends the text
quotes(<<$\\, C, R/binary>>, in) -> <<$\\, C, (quotes(R, in))/binary>>;
quotes(<<$", R/binary>>, out) -> <<$", (quotes(R, in))/binary>>;
quotes(<<$", R/binary>>, in) ->
    case re:run(R, <<"^\\s*([:}\\]]|,\\s*[\"{\\[0-9tfn-])">>, [{capture, none}]) of
        match -> <<$", (quotes(R, out))/binary>>;
        nomatch -> <<$\\, $", (quotes(R, in))/binary>>
    end;
quotes(<<C, R/binary>>, At) -> <<C, (quotes(R, At))/binary>>;
quotes(<<>>, _) -> <<>>.

%% a backslash that begins no escape stands for itself
escapes(<<$\\, C, R/binary>>) when C =:= $"; C =:= $\\; C =:= $/; C =:= $b; C =:= $f; C =:= $n; C =:= $r; C =:= $t -> <<$\\, C, (escapes(R))/binary>>;
escapes(<<$\\, $u, H:4/binary, R/binary>>) ->
    case re:run(H, <<"^[0-9a-fA-F]{4}$">>, [{capture, none}]) of match -> <<$\\, $u, H/binary, (escapes(R))/binary>>; nomatch -> <<"\\\\u", (escapes(<<H/binary, R/binary>>))/binary>> end;
escapes(<<$\\, R/binary>>) -> <<"\\\\", (escapes(R))/binary>>;
escapes(<<C, R/binary>>) -> <<C, (escapes(R))/binary>>;
escapes(<<>>) -> <<>>.
