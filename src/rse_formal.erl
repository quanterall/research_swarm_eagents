%% rse_formal.erl
%% The part of a paper that can be proved: the calculations and algebraic identities it
%% states, redone exactly and certified by Lean 4.
%%
%% The model only points at them, in a small language (numbers, names, + - * / ^ and
%% brackets), with words quoted from the paper. Here they are parsed, computed in exact
%% rationals, and written as Lean statements; lean-check (github.com/quanterall/erlang-lean4,
%% over its HTTP front) says whether Lean's kernel accepts the proofs. Nothing the model or
%% a paper wrote is ever part of the Lean source except through that parser.
%%
%%   calculation  Expression = Value, the value to the digits it is printed with
%%     holds      from the printed numbers
%%     rounding   not from them exactly, but from numbers that round to them
%%     differs    from no such numbers: the paper, or the reading of it, is to be looked at
%%   identity     Left = Right for all rationals (where no divisor is 0)
%%     holds      proved by Lean; unproved: equal at every point tried, no proof found
%%     differs    with a point where the sides differ
%%
%% What is certified is the statement written here, not that it says what the paper means.
%% With PQCF on the node (github.com/quanterall/pqcf), a polynomial identity that Lean's own
%% tactics leave open is tried with PQCF's certificate.
-module(rse_formal).
-export([check/1, grounded/3, configured/0, parse/1, calculation/1, identity/1]).

-define(MAX_TEXT, 300).
-define(MAX_BITS, 4096).
-define(BATCH, 12).
%% numbers of the units, not of the paper
-define(UNITS, [<<"10">>, <<"12">>, <<"24">>, <<"60">>, <<"100">>, <<"365">>, <<"1000">>, <<"3600">>, <<"86400">>, <<"1000000">>]).

configured() -> rse_cfg:get(lean_url) =/= undefined.

%% What a model pointed at in a text, kept when the text has its numbers and its quotation.
grounded(J, Text, Quoted) ->
    Have = ?UNITS ++ rse_text:numbers(Text),
    In = fun(B) -> rse_text:numbers(B) -- Have =:= [] end,
    [#{<<"kind">> => <<"calculation">>, <<"says">> => S, <<"left">> => E, <<"relation">> => R, <<"right">> => V, <<"quote">> => Q}
     || #{<<"says">> := S, <<"expression">> := E, <<"value">> := V0, <<"quote">> := Q} = C <- items(<<"calculations">>, J),
        V <- [rse_text:to_bin(V0)], R <- [maps:get(<<"relation">>, C, <<"=">>)], texts([S, E, V, Q, R]), In(E), In(V), Quoted(Q),
        calculation(#{<<"left">> => E, <<"relation">> => R, <<"right">> => V}) =/= error]
    ++ [#{<<"kind">> => <<"identity">>, <<"says">> => S, <<"left">> => L, <<"relation">> => <<"=">>, <<"right">> => R, <<"quote">> => Q}
        || #{<<"says">> := S, <<"left">> := L, <<"right">> := R, <<"quote">> := Q} <- items(<<"identities">>, J), texts([S, L, R, Q]), Quoted(Q),
           identity(#{<<"left">> => L, <<"right">> => R}) =/= error].

items(K, J) -> case J of #{K := L} when is_list(L) -> lists:sublist(L, 8); _ -> [] end.
texts(L) -> lists:all(fun(B) -> is_binary(B) andalso byte_size(B) =< 1000 end, L).

%% -- the checks --------------------------------------------------------------------------------

%% [Item] -> {[Item with result, lean (its statement) and certified], the Lean file}
check(Items) ->
    Done = [begin
                {Res, Prop, Proof, Note} = case I of #{<<"kind">> := <<"identity">>} -> identity(I); _ -> calculation(I) end,
                I#{result => Res, prop => Prop, proof => Proof, note => Note, name => <<"check_", (integer_to_binary(N))/binary>>}
            end || {N, I} <- lists:enumerate(Items)],
    Valid = case configured() of
        %% calculations take no time; an identity may take all it is given, so each goes alone
        true -> lists:append([valid(source(B)) || B <- batches([D || #{result := R} = D <- Done, R =/= points])]);
        false -> []
    end,
    Out = [settle(D#{certified => lists:member(maps:get(name, D), Valid)}) || D <- Done],
    {Out, iolist_to_binary(["-- Written by research-swarm-eagents. Checked with Lean 4 and Mathlib (github.com/quanterall/erlang-lean4).\nimport Mathlib\n\n",
                            [listed(D) || D <- Out]])}.

%% an identity is what Lean says it is, not what some points suggest
settle(#{result := points, name := N, note := Note} = D) ->
    case configured() andalso (valid(source([D])) =:= [N] orelse pqcf(D)) of
        true -> D#{result := holds, certified := true};
        {pqcf, Src} -> D#{result := holds, certified := true, pqcf => Src, note := <<Note/binary, " (certificate by PQCF)">>};
        false -> D#{result := unproved}
    end;
settle(D) -> D.

%% the reader's file has as theorems what was proved; the rest as remarks
listed(#{certified := false, name := N, prop := P}) -> ["-- not certified: ", N, " : ", P, "\n\n"];
listed(#{pqcf := S, name := N}) -> ["-- ", N, ", by PQCF (needs lean-check's PqcfCert)\n", S, "\n\n"];
listed(D) -> source([D]).

source(Ds) -> iolist_to_binary([["theorem ", N, " : ", P, " := by\n  ", T, "\n\n"] || #{name := N, prop := P, proof := T} <- Ds]).

batches([]) -> [];
batches(L) -> {A, B} = lists:split(min(?BATCH, length(L)), L), [A | batches(B)].

%% the names of the theorems lean-check accepts
valid(Source) -> valid(Source, 6).

%% it has no worker for up to a minute after one ran out of time: Lean loads Mathlib again
valid(Source, Tries) ->
    Url = lists:flatten([string:trim(rse_cfg:get(lean_url), trailing, "/"), "/check"]),
    Ms = rse_cfg:get(lean_timeout_ms),
    Ssl = case Url of "https" ++ _ -> [{ssl, httpc:ssl_verify_host_options(true)}]; _ -> [] end,
    R = httpc:request(post, {Url, [{"authorization", "Bearer " ++ token()}], "application/json", iolist_to_binary(json:encode(#{source => Source, timeout => Ms}))},
                      [{timeout, Ms + 60_000}, {connect_timeout, 10_000}, {autoredirect, false} | Ssl], [{body_format, binary}]),
    case R of
        {ok, {{_, 200, _}, _, B}} ->
            case json:decode(B) of
                #{<<"status">> := <<"unavailable">>} when Tries > 1 -> timer:sleep(rse_cfg:get(lean_pause_ms)), valid(Source, Tries - 1);
                V -> proved(V)
            end;
        {ok, {{_, C, _}, _, _}} -> logger:warning("[rse_formal] lean-check answered ~p", [C]), [];
        {error, W} -> logger:warning("[rse_formal] lean-check: ~0P", [W, 12]), []
    end.

%% Lean's three standard axioms and no other, whatever the service would let pass
proved(V) ->
    [N || #{<<"name">> := N, <<"status">> := <<"valid">>} = T <- maps:get(<<"theorems">>, V, []),
          is_list(maps:get(<<"axioms">>, T, none)), maps:get(<<"axioms">>, T) -- [<<"propext">>, <<"Classical.choice">>, <<"Quot.sound">>] =:= []].

token() ->
    case {os:getenv("LEAN_CHECK_TOKEN"), os:getenv("LEAN_CHECK_TOKEN_FILE")} of
        {T, _} when is_list(T), T =/= "" -> T;
        {_, F} when is_list(F), F =/= "" -> {ok, B} = file:read_file(F), binary_to_list(string:trim(B));
        _ -> ""
    end.

pqcf(#{<<"left">> := L, <<"right">> := R}) ->
    try
        {module, _} = code:ensure_loaded(pq_lean),
        {ok, A} = parse(L), {ok, B} = parse(R),
        [] = divisors(A) ++ divisors(B),
        {ok, Ea} = pq_symbolic:parse(plain(A)), {ok, Eb} = pq_symbolic:parse(plain(B)),
        {ok, #{source := S}} = pq_lean:identity(Ea, Eb, #{checker => none, name => <<"pqcf_identity">>}),
        [_] = valid(iolist_to_binary(S)),
        {pqcf, iolist_to_binary(S)}
    catch _:_ -> false
    end.

%% {Result, Prop, Proof, Note} | error
calculation(#{<<"left">> := L, <<"relation">> := Rel, <<"right">> := R}) ->
    case {parse(L), parse(R)} of
        {{ok, E}, {ok, V}} ->
            try calculated(E, Rel, V, vars(E) ++ vars(V)) catch throw:_ -> error end;
        _ -> error
    end.

calculated(_, _, _, [_ | _]) -> error;
%% a number set beside itself proves nothing
calculated({num, _, _}, <<"=">>, _, _) -> error;
calculated(E, <<"=">>, V, []) ->
    X = value(E, #{}), W = value(V, #{}), T = slack(V),
    {Lo, Hi} = range(E),
    Close = cmp(abs_r(sub(X, W)), T) =/= gt,
    P = ["|", lean(E), " - ", lean(V), "| ≤ ", rat(T)],
    Note = iolist_to_binary(["the printed numbers give ", dec(X)]),
    if
        Close -> {holds, u(P), <<"norm_num [abs_le]">>, Note};
        true ->
            Reach = cmp(Lo, add(W, T)) =/= gt andalso cmp(sub(W, T), Hi) =/= gt,
            {case Reach of true -> rounding; false -> differs end, u(["¬ (", P, ")"]), <<"norm_num [abs_le]">>, Note}
    end;
calculated(E, Rel, V, []) ->
    Sym = case Rel of <<"<">> -> "<"; <<">">> -> ">"; <<"<=">> -> "≤"; <<">=">> -> "≥"; _ -> throw(relation) end,
    C = cmp(value(E, #{}), value(V, #{})),
    Ok = lists:member({Rel, C}, [{<<"<">>, lt}, {<<">">>, gt}, {<<"<=">>, lt}, {<<"<=">>, eq}, {<<">=">>, gt}, {<<">=">>, eq}]),
    P = [lean(E), " ", Sym, " ", lean(V)],
    Note = iolist_to_binary(["the sides are ", dec(value(E, #{})), " and ", dec(value(V, #{}))]),
    case Ok of
        true -> {holds, u(P), <<"norm_num">>, Note};
        false -> {differs, u(["¬ (", P, ")"]), <<"norm_num">>, Note}
    end.

identity(#{<<"left">> := L, <<"right">> := R}) ->
    case {parse(L), parse(R)} of
        {{ok, A}, {ok, B}} when A =/= B ->
            Vs = lists:usort(vars(A) ++ vars(B)),
            Ds = lists:uniq(divisors(A) ++ divisors(B)),
            try points(A, B, Vs) of
                _ when Vs =:= []; length(Vs) > 10 -> error;
                none -> error;
                {differs, M, X, Y} ->
                    {differs, u([lean(subst(A, M)), " ≠ ", lean(subst(B, M))]), <<"norm_num">>,
                     iolist_to_binary(["at ", lists:join(", ", [[V, " = ", dec(N)] || V := N <- M]), " the sides are ", dec(X), " and ", dec(Y)])};
                same ->
                    Names = maps:from_list([{V, iolist_to_binary(["v", integer_to_list(I)])} || {I, V} <- lists:enumerate(Vs)]),
                    {points, u(["∀ ", lists:join(" ", [maps:get(V, Names) || V <- Vs]), " : ℚ, ",
                                [["(", lean(D, Names), " ≠ 0) → "] || D <- Ds], lean(A, Names), " = ", lean(B, Names)]),
                     <<"intros; first | ring1 | (field_simp; done) | (field_simp; ring1)">>,
                     iolist_to_binary(lists:join(", ", [[maps:get(V, Names), " is ", V] || V <- Vs]))}
            catch throw:_ -> error
            end;
        _ -> error
    end.

%% both sides at a few points where neither divides by 0
points(A, B, Vs) ->
    Try = [maps:from_list([{V, {1 + (I * 7 + J * 5) rem 23, 1 + (I + J) rem 4}} || {J, V} <- lists:enumerate(Vs)]) || I <- lists:seq(1, 8)],
    Got = [{M, X, Y} || M0 <- Try, M <- [maps:map(fun(_, {N, D}) -> norm(N, D) end, M0)], X <- [at(A, M)], Y <- [at(B, M)], X =/= none, Y =/= none],
    case {Got, [G || {_, X, Y} = G <- Got, X =/= Y]} of
        {[], _} -> none;
        {_, []} -> same;
        {_, [{M, X, Y} | _]} -> {differs, M, X, Y}
    end.
at(E, M) -> try value(E, M) catch throw:div0 -> none end.
subst({var, V}, M) -> {N, D} = maps:get(V, M), {num, {N, D}, {0, 1}};
subst({neg, A}, M) -> {neg, subst(A, M)};
subst({'^', A, N}, M) -> {'^', subst(A, M), N};
subst({Op, A, B}, M) when Op =/= num -> {Op, subst(A, M), subst(B, M)};
subst(E, _) -> E.

%% -- the small language ---------------------------------------------------------------------------

%% {ok, Expr} | error. Expr: {num, Value, Half of its last digit's unit} | {var, Name} | {neg, E}
%% | {'+' | '-' | '*' | '/', A, B} | {'^', E, 0..12}
parse(B0) when is_binary(B0), byte_size(B0) =< ?MAX_TEXT ->
    B = lists:foldl(fun({A, C}, X) -> binary:replace(X, A, C, [global]) end, B0,
                    [{<<"×"/utf8>>, <<"*">>}, {<<"·"/utf8>>, <<"*">>}, {<<"−"/utf8>>, <<"-">>}, {<<"–"/utf8>>, <<"-">>}, {<<"÷"/utf8>>, <<"/">>},
                     {<<"²"/utf8>>, <<"^2">>}, {<<"³"/utf8>>, <<"^3">>}, {<<"**">>, <<"^">>}]),
    try
        {E, []} = sum(tokens(B, start)),
        {ok, E}
    catch _:_ -> error
    end;
parse(_) -> error.

tokens(<<>>, _) -> [];
tokens(<<C, T/binary>>, P) when C =:= 32; C =:= $~ -> tokens(T, P);
tokens(<<C, T/binary>>, _) when C =:= $+; C =:= $-; C =:= $*; C =:= $/; C =:= $^; C =:= $(; C =:= $) -> [C | tokens(T, C)];
tokens(<<C, _/binary>> = B, _) when C >= $0, C =< $9 ->
    {match, [All, Int | R]} = re:run(B, <<"^([0-9]+(?:,[0-9]{3})*)(?:\\.([0-9]+))?(?:[eE]([+-]?[0-9]{1,3})(?![0-9A-Za-z]))?">>, [{capture, all, binary}]),
    Fr = case R of [F | _] -> F; [] -> <<>> end,
    Ex = case R of [_, X] -> binary_to_integer(X); _ -> 0 end,
    true = abs(Ex) =< 60,
    P = Ex - byte_size(Fr),
    N = binary_to_integer(<<(binary:replace(Int, <<",">>, <<>>, [global]))/binary, Fr/binary>>),
    %% a whole number is a count, exact; other numbers were rounded to their last digit
    Half = case Fr =:= <<>> andalso Ex =:= 0 of true -> {0, 1}; false -> mul({1, 2}, ten(P)) end,
    [{num, mul({N, 1}, ten(P)), Half} | tokens(binary:part(B, byte_size(All), byte_size(B) - byte_size(All)), num)];
tokens(<<C, _/binary>> = B, _) when C >= $a, C =< $z; C >= $A, C =< $Z ->
    {match, [All]} = re:run(B, <<"^[A-Za-z][A-Za-z0-9_]{0,30}">>, [{capture, all, binary}]),
    [{var, All} | tokens(binary:part(B, byte_size(All), byte_size(B) - byte_size(All)), var)].

ten(P) when P >= 0 -> {pow(10, P), 1};
ten(P) -> {1, pow(10, -P)}.

sum(T) -> {A, R} = product(T), sum(A, R).
sum(A, [C | T]) when C =:= $+; C =:= $- -> {B, R} = product(T), sum({case C of $+ -> '+'; _ -> '-' end, A, B}, R);
sum(A, R) -> {A, R}.
product(T) -> {A, R} = signed(T), product(A, R).
product(A, [C | T]) when C =:= $*; C =:= $/ -> {B, R} = signed(T), product({case C of $* -> '*'; _ -> '/' end, A, B}, R);
product(A, R) -> {A, R}.
signed([$- | T]) -> {A, R} = signed(T), {{neg, A}, R};
signed(T) -> power(T).
power(T) ->
    {A, R} = atom(T),
    case R of
        [$^, {num, {N, 1}, _} | R1] when N =< 12 -> {{'^', A, N}, R1};
        [$^ | _] -> error(exponent);
        _ -> {A, R}
    end.
atom([{num, _, _} = N | R]) -> {N, R};
atom([{var, _} = V | R]) -> {V, R};
atom([$( | T]) -> {E, [$) | R]} = sum(T), {E, R}.

vars({var, V}) -> [V];
vars({num, _, _}) -> [];
vars({neg, A}) -> vars(A);
vars({'^', A, _}) -> vars(A);
vars({_, A, B}) -> vars(A) ++ vars(B).

%% what must not be 0: every divisor that has a name in it, a product by its factors
divisors({'/', A, B}) -> factors(B) ++ divisors(A) ++ divisors(B);
divisors({neg, A}) -> divisors(A);
divisors({'^', A, _}) -> divisors(A);
divisors({Op, A, B}) when Op =/= num -> divisors(A) ++ divisors(B);
divisors(_) -> [].

value({num, V, _}, _) -> V;
value({var, V}, M) -> maps:get(V, M);
value({neg, A}, M) -> sub({0, 1}, value(A, M));
value({'^', A, N}, M) -> {X, Y} = value(A, M), small({pow(X, N), pow(Y, N)});
value({'+', A, B}, M) -> add(value(A, M), value(B, M));
value({'-', A, B}, M) -> sub(value(A, M), value(B, M));
value({'*', A, B}, M) -> mul(value(A, M), value(B, M));
value({'/', A, B}, M) -> divide(value(A, M), value(B, M)).

%% every value the expression can take when its numbers are what rounds to the printed ones
%% (never too narrow: a number used twice is taken as two)
range({num, V, H}) -> {sub(V, H), add(V, H)};
range({neg, A}) -> {L, H} = range(A), {sub({0, 1}, H), sub({0, 1}, L)};
range({'^', A, N}) -> times(lists:duplicate(N, range(A)));
range({'+', A, B}) -> {L, H} = range(A), {L1, H1} = range(B), {add(L, L1), add(H, H1)};
range({'-', A, B}) -> {L, H} = range(A), {L1, H1} = range(B), {sub(L, H1), sub(H, L1)};
range({'*', A, B}) -> times([range(A), range(B)]);
range({'/', A, B}) ->
    {L, H} = range(B),
    cmp(L, {0, 1}) =/= cmp(H, {0, 1}) andalso throw(div0),
    times([range(A), {divide({1, 1}, H), divide({1, 1}, L)}]).
times(Rs) -> lists:foldl(fun({L, H}, {A, B}) ->
                             Ps = lists:sort(fun(X, Y) -> cmp(X, Y) =/= gt end, [mul(A, L), mul(A, H), mul(B, L), mul(B, H)]),
                             {hd(Ps), lists:last(Ps)}
                         end, {{1, 1}, {1, 1}}, Rs).

%% how far a value may be off: half of its last digit; a whole number printed as a result was rounded too
slack({num, _, {0, 1}}) -> {1, 2};
slack({num, _, H}) -> H;
slack({neg, A}) -> slack(A);
%% 1.69 * 10^4
slack({'*', {num, _, H}, {'^', _, _} = P}) -> mul(H, abs_r(value(P, #{})));
slack(_) -> throw(value).

factors({'*', A, B}) -> factors(A) ++ factors(B);
factors({'^', A, N}) when N > 0 -> factors(A);
factors({neg, A}) -> factors(A);
factors(E) -> [E || vars(E) =/= []].

%% exact rationals {N, D}, D > 0, in lowest terms
norm(_, 0) -> throw(div0);
norm(N, D) when D < 0 -> norm(-N, -D);
norm(N, D) -> G = gcd(abs(N), D), small({N div G, D div G}).
gcd(A, 0) -> A;
gcd(A, B) -> gcd(B, A rem B).
small({N, D} = R) -> case max(abs(N), D) bsr ?MAX_BITS of 0 -> R; _ -> throw(too_big) end.
add({A, B}, {C, D}) -> norm(A * D + C * B, B * D).
sub({A, B}, {C, D}) -> norm(A * D - C * B, B * D).
mul({A, B}, {C, D}) -> norm(A * C, B * D).
divide({A, B}, {C, D}) -> norm(A * D, B * C).
abs_r({A, B}) -> {abs(A), B}.
cmp({A, B}, {C, D}) -> X = A * D, Y = C * B, if X < Y -> lt; X > Y -> gt; true -> eq end.
pow(_, 0) -> 1;
pow(X, N) -> X * pow(X, N - 1).

%% -- out ------------------------------------------------------------------------------------------------

lean(E) -> lean(E, #{}).
lean({num, V, _}, _) -> rat(V);
lean({var, V}, M) -> maps:get(V, M);
lean({neg, A}, M) -> ["(-", lean(A, M), ")"];
lean({'^', A, N}, M) -> ["(", lean(A, M), " ^ ", integer_to_list(N), ")"];
lean({Op, A, B}, M) -> ["(", lean(A, M), " ", atom_to_list(Op), " ", lean(B, M), ")"].
rat({N, 1}) -> ["(", integer_to_list(N), " : ℚ)"];
rat({N, D}) -> ["((", integer_to_list(N), " : ℚ) / ", integer_to_list(D), ")"].
u(X) -> unicode:characters_to_binary(X).

%% for PQCF's parser
plain(E) -> iolist_to_binary(plain1(E)).
plain1({num, {N, 1}, _}) -> integer_to_list(N);
plain1({num, {N, D}, _}) -> ["(", integer_to_list(N), "/", integer_to_list(D), ")"];
plain1({var, V}) -> V;
plain1({neg, A}) -> ["(-1*", plain1(A), ")"];
plain1({'^', A, N}) -> ["(", plain1(A), "^", integer_to_list(N), ")"];
plain1({Op, A, B}) -> ["(", plain1(A), atom_to_list(Op), plain1(B), ")"].

%% a rational to be read: six significant digits
dec({N, 1}) when abs(N) < 1_000_000_000 -> integer_to_list(N);
dec({N, D}) -> try io_lib:format("~.6g", [N / D]) catch _:_ -> "a number out of range" end.
