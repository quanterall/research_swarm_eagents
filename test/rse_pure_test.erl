%% The parts that are pure functions: text, records, rules, robots, plans, citations.
-module(rse_pure_test).
-include_lib("eunit/include/eunit.hrl").

text_test() ->
    ?assertEqual(<<"A & B\nC é"/utf8>>, rse_text:html(<<"<style>p{}</style><p>A &amp; B</p>  <div>C&nbsp;&#233;</div><!-- x -->">>)),
    ?assertEqual([<<"info@a.gr">>, <<"x.y@b.co.uk">>],
                 rse_text:emails(<<"Info@a.gr, logo@2x.png you@example.com x.y@b.co.uk info@a.gr a@b">>)),
    ?assertEqual([<<"+302810000001">>], rse_text:phones(<<"<a href=\"tel:+30 281-0000001\"> <a href='tel:12'>">>)),
    ?assertEqual([{<<"https://a.gr/contact">>, <<"Contact">>}],
                 rse_text:links(<<"<a class=x href=\"/contact#top\"><b>Contact</b></a><a href='mailto:a@b.gr'>m</a><a href='javascript:x()'>j</a>">>,
                                <<"https://a.gr/en/">>)),
    ?assertEqual(none, rse_text:resolve(<<"https://a.gr/">>, <<"file:///etc/passwd">>)),
    ?assertEqual(<<"https://a.gr/%CE%B1">>, rse_text:resolve(<<"https://a.gr/">>, <<"/α"/utf8>>)),
    ?assertEqual({ok, #{<<"a">> => 1}}, rse_text:json(<<"ok ```json {\"a\": 1} ``` done">>)),
    ?assertEqual(error, rse_text:json(<<"} no {">>)),
    ?assertEqual([<<"brain">>, <<"inspired">>, <<"ai">>], rse_text:words(<<"The latest papers about brain-inspired AI">>)).

private_test() ->
    [?assert(rse_fetch:private_name(H)) || H <- [<<"127.0.0.1">>, <<"10.0.0.6">>, <<"192.168.1.1">>, <<"172.20.0.1">>, <<"169.254.169.254">>,
        <<"[::1]">>, <<"[::ffff:10.0.0.1]">>, <<"[fd00::1]">>, <<"localhost">>, <<"db.internal">>, <<"100.64.0.1">>, <<"0.0.0.0">>, <<"2130706433">>]],
    [?assertNot(rse_fetch:private_name(H)) || H <- [<<"8.8.8.8">>, <<"example.com">>, <<"172.32.0.1">>, <<"notlocalhost">>]].

rules_test() ->
    St = #{left => 2, inflight => 0, parallel => 2, allow => [], deny => [<<"bad.com">>]},
    R = fun(T, S) -> element(1, rse_rules:checks(#{}, maps:merge(St, S), T, rse_rules:default_policy())) end,
    ?assertEqual([], R(#{url => <<"https://a.gr/">>}, #{})),
    ?assertEqual([bad_scheme, no_host], R(#{url => <<"file:///etc/passwd">>}, #{})),
    ?assertEqual([private_address], R(#{url => <<"http://127.0.0.1:8104/">>}, #{})),
    ?assertEqual([], R(#{url => <<"http://127.0.0.1:8104/">>, trusted => true}, #{})),
    ?assertEqual([domain_not_allowed], R(#{url => <<"https://www.bad.com/">>}, #{})),
    ?assertEqual([], R(#{url => <<"https://notbad.com/">>}, #{})),
    ?assertEqual([domain_not_allowed], R(#{url => <<"https://a.gr/">>}, #{allow => [<<"b.gr">>]})),
    ?assertEqual([budget_spent, too_many_at_once], R(#{url => <<"https://a.gr/">>}, #{left => 0, inflight => 2})),
    ?assertEqual({error, [malformed]}, rse_rules:schema(#{type => request, payload => #{}}, #{})).

robots_test() ->
    T = <<"User-agent: other\nDisallow: /\n\nUser-agent: a\nUser-agent: *\nDisallow: /p # x\nAllow: /p/ok\nDisallow: /*.pdf$\n">>,
    R = rse_gate:parse_robots(T, "research-collector/0.1"),
    [?assertEqual({P, W}, {P, rse_gate:allowed(P, R)}) || {P, W} <- [{<<"/">>, true}, {<<"/p/x">>, false}, {<<"/p/ok/1">>, true},
        {<<"/a/b.pdf">>, false}, {<<"/a/b.pdf?x">>, true}]],
    ?assertNot(rse_gate:allowed(<<"/">>, rse_gate:parse_robots(<<"User-agent: Research-Collector\nDisallow: /">>, "research-collector/0.1"))),
    ?assert(rse_gate:allowed(<<"/x">>, rse_gate:parse_robots(<<"User-agent: *\nDisallow:">>, "a"))).

records_test() ->
    P = fun(S, F) -> rse_records:paper(S, <<"u-", S/binary>>, F) end,
    T = <<"A long enough title about brains">>,
    S0 = rse_records:new(),
    {new, S1} = rse_records:add(P(<<"a">>, #{<<"title">> => T, <<"arxiv_id">> => <<"1">>, <<"doi">> => <<>>}), 9, S0),
    {new, S2} = rse_records:add(P(<<"b">>, #{<<"title">> => <<"Short">>, <<"doi">> => <<"10.1/X">>}), 9, S1),
    {full, _} = rse_records:add(P(<<"b">>, #{<<"title">> => <<"Short">>}), 2, S2),
    %% one that is both of them joins the two
    {merged, S3} = rse_records:add(P(<<"c">>, #{<<"title">> => T, <<"doi">> => <<"10.1/x">>, <<"venue">> => <<"V">>}), 2, S2),
    [#{fields := F, sources := Ss, evidence := E} = R] = rse_records:list(S3),
    ?assertMatch(#{<<"title">> := T, <<"doi">> := <<"10.1/X">>, <<"venue">> := <<"V">>}, F),
    ?assertEqual(<<"u-c">>, maps:get(<<"venue">>, E)),
    ?assertEqual(3, length(Ss)),
    ?assertEqual(maps:with([fields, sources, aliases, evidence, type], R), rse_records:from_json(rse_records:json(R))).

csv_test() ->
    R = #{type => item, aliases => [], sources => [#{source => <<"web">>, url => <<"u">>}],
          fields => #{<<"name">> => <<"=HYPERLINK(1)">>, <<"phone">> => <<"+30 281">>, <<"x">> => <<"a,\"b\"">>}},
    ?assertEqual(<<"name,phone,x,sources\r\n'=HYPERLINK(1),+30 281,\"a,\"\"b\"\"\",u\r\n">>, iolist_to_binary(rse_records:csv([R]))).

plan_test() ->
    {error, Es} = rse_plan:normalise(#{<<"topik">> => 1, <<"max_records">> => 0, <<"from">> => <<"2026-02-30">>}),
    ?assertEqual(4, length(Es)),
    {error, [<<"from is after to">>]} = rse_plan:normalise(#{<<"topic">> => <<"x">>, <<"from">> => <<"2026-02-02">>, <<"to">> => <<"2026-01-01">>}),
    {ok, S} = rse_plan:normalise(#{<<"topic">> => <<"x">>, <<"sources">> => [<<"arxiv">>, <<"crossref">>],
                                   <<"queries">> => [<<"a">>, <<"b">>], <<"max_units">> => 3}),
    {Us, [_]} = rse_plan:units(S),
    ?assertEqual([{<<"arxiv">>, <<"a">>}, {<<"crossref">>, <<"a">>}, {<<"arxiv">>, <<"b">>}], [{D, maps:get(query, U)} || {D, U} <- Us]),
    %% a plan written to disk reads back the same
    ?assertEqual({ok, S}, rse_plan:normalise(json:decode(iolist_to_binary(json:encode(rse_plan:to_json(S)))))).

overpass_query_test() ->
    Q = rse_src_osm:query(<<"X\"];node(1);out;[\"">>, #{<<"tourism">> => <<"hotel">>}, 5),
    ?assertEqual(nomatch, binary:match(Q, <<"\"];node(1)">>)),
    ?assertMatch({_, _}, binary:match(rse_src_osm:query(<<"GR">>, #{<<"a">> => <<"b">>}, 5), <<"ISO3166-1\"=\"GR\"">>)),
    N = rse_src_osm:query(<<"Cr\"ete (x), GR">>, #{<<"a">> => <<"b">>}, 5),
    ?assertMatch({_, _}, binary:match(N, <<"of )?Crete .x.$\",i">>)),
    ?assertMatch({_, _}, binary:match(N, <<"ISO3166-1\"=\"GR\"">>)),
    ?assertMatch({error, _}, rse_src_osm:handle(#{}, #{body => <<"{\"elements\":[]}">>}, #{})).

phrase_test() ->
    ?assertEqual(<<"brain inspired">>, rse_text:phrase(<<"brain-inspired AI">>)),
    ?assertEqual(<<"generative ai">>, rse_text:phrase(<<"generative AI">>)).

relevant_test() ->
    R = fun(T) -> rse_records:paper(<<"x">>, <<"u">>, #{<<"title">> => T}) end,
    ?assert(rse_records:relevant(<<"brain-inspired AI">>, R(<<"A Brain-Inspired Chip">>))),
    ?assertNot(rse_records:relevant(<<"brain inspired">>, R(<<"Physics-inspired mixing for brain tumours">>))),
    ?assert(rse_records:relevant(<<"spiking neural network hardware">>, R(<<"Neural hardware with spiking units">>))).

port_test() ->
    P = fun(U) -> rse_fetch:port(uri_string:parse(U), 80) end,
    ?assertEqual([80, 80, 8080], [P(U) || U <- [<<"http://a.gr/">>, <<"http://a.gr:/x">>, <<"http://a.gr:8080/">>]]).

grounded_test() ->
    M = fun([]) -> <<"it has 1,250.50 and 2026">>; ([1]) -> <<"only 77">>; (_) -> <<>> end,
    ?assertEqual({<<"It has 1250.5. In 2026 it ended.">>, 1}, rse_text:grounded(<<"It has 1250.5. It has 77 too. In 2026 it ended.">>, M)),
    ?assertEqual({<<"There are 77 [1].">>, 1}, rse_text:grounded(<<"There are 77 [1]. There are 2026 [1].">>, M)),
    ?assertEqual({<<"## 99 heads\n- one">>, 0}, rse_text:grounded(<<"## 99 heads\n- one">>, M)).

formal_test() ->
    C = fun(L, R) -> rse_formal:calculation(#{<<"left">> => L, <<"relation">> => <<"=">>, <<"right">> => R}) end,
    R = fun(X) -> element(1, X) end,
    %% as printed in papers of the first trial
    ?assertEqual([holds, holds, holds, holds], [R(C(A, B)) || {A, B} <- [{<<"26/31*100">>, <<"83.9">>}, {<<"1440/0.0853">>, <<"1.69e4">>},
                                                  {<<"1440/0.0423">>, <<"3.40×10^4"/utf8>>}, {<<"(0.0247 - 0.0143)/0.0247*100">>, <<"42">>}]]),
    ?assertEqual({holds, <<"|(((26 : ℚ) / (31 : ℚ)) * (100 : ℚ)) - ((839 : ℚ) / 10)| ≤ ((1 : ℚ) / 20)"/utf8>>, <<"norm_num [abs_le]">>, <<"the printed numbers give 83.8710">>}, C(<<"26/31*100">>, <<"83.9">>)),
    %% 0.3 may be 0.34: 34 is within rounding, 40 is not
    ?assertEqual([rounding, differs, differs], [R(C(A, B)) || {A, B} <- [{<<"0.3*100">>, <<"34">>}, {<<"0.3*100">>, <<"40">>}, {<<"26/31*100">>, <<"85.9">>}]]),
    %% nothing to compute, a name, a division by 0, a number too large, and no way into Lean
    [?assertEqual({X, error}, {X, C(X, <<"1">>)}) || X <- [<<"5">>, <<"x+1">>, <<"1/0">>, <<"1/(0.1-0.1)">>, <<"(((9^12)^12)^12)^12">>, <<"1+1 := by sorry">>, <<"1 + #eval 1">>, <<"">>, <<"2^99">>, <<"1..2">>]],
    %% deep powers take no time
    ?assertMatch({holds, _, _, _}, C(iolist_to_binary([lists:duplicate(60, "("), "1", lists:duplicate(60, "^9)")]), <<"1">>)),
    I = fun(L, X) -> rse_formal:identity(#{<<"left">> => L, <<"right">> => X}) end,
    ?assertMatch({points, <<"∀ v1 v2 : ℚ, ((v1 + v2) ≠ 0) → (((v1 ^ 2) - (v2 ^ 2)) / (v1 + v2)) = (v1 - v2)"/utf8>>, _, <<"v1 is a, v2 is b">>}, I(<<"(a^2-b^2)/(a+b)">>, <<"a-b">>)),
    ?assertMatch({differs, _, <<"norm_num">>, <<"at a = ", _/binary>>}, I(<<"(a+b)^2">>, <<"a^2+b^2">>)),
    ?assertEqual([error, error, error], [I(<<"a">>, <<"a">>), I(<<"1+1">>, <<"2">>), I(<<"sin(a)">>, <<"a">>)]),
    %% kept only with the text's own numbers and words
    J = #{<<"calculations">> => [#{<<"says">> => <<"s">>, <<"expression">> => E, <<"value">> => V, <<"quote">> => <<"q">>} || {E, V} <- [{<<"26/31*100">>, <<"83.9">>}, {<<"27/31*100">>, <<"87.1">>}, {<<"26/31*100">>, 83.9}]]},
    ?assertEqual(2, length(rse_formal:grounded(J, <<"26 of 31, 83.9%">>, fun(_) -> true end))),
    ?assertEqual([], rse_formal:grounded(J, <<"26 of 31, 83.9%">>, fun(_) -> false end)).

watch_test() ->
    T = fun(D) -> calendar:datetime_to_gregorian_seconds({D, {9, 0, 0}}) - 62167219200 end,
    Day = fun(E, D, Now) -> rse_watch:day(rse_watch:due(E, T(D), T(Now))) end,
    ?assertEqual({2, $w}, rse_watch:every(<<"2w">>)),
    ?assertEqual([error, error, error, error], [rse_watch:every(X) || X <- [<<"0d">>, <<"5s">>, <<"d">>, 3]]),
    ?assertEqual([<<"2026-02-28">>, <<"2026-03-31">>, <<"2027-01-31">>],
                 [Day(<<"1m">>, {2026, 1, 31}, {2026, 1, 31}), Day(<<"1m">>, {2026, 1, 31}, {2026, 3, 1}), Day(<<"12m">>, {2026, 1, 31}, {2026, 2, 1})]),
    %% weeks missed are one round, on the usual day
    ?assertEqual(<<"2026-02-05">>, Day(<<"1w">>, {2026, 1, 1}, {2026, 1, 30})),
    ?assertEqual([true, false, false], [rse_watch:over(T({2026, 5, 2}), S) || S <- [#{until => <<"2026-05-01">>}, #{until => <<"2026-05-02">>}, #{}]]),
    N = fun(J) -> rse_plan:normalise(J#{<<"topic">> => <<"t">>}) end,
    ?assertMatch({ok, #{every := <<"1w">>}}, N(#{<<"every">> => <<"1w">>, <<"until">> => <<"2027-01-01">>})),
    [?assertMatch({error, [_]}, N(J)) || J <- [#{<<"until">> => <<"2027-01-01">>}, #{<<"every">> => <<"1w">>, <<"to">> => <<"2027-01-01">>}, #{<<"every">> => <<"often">>}]],
    %% another address does not change a value, the same one does, and only in a later round
    R = fun(U, V, I) -> #{type => place, aliases => [<<"a">>], fields => #{<<"name">> => <<"A">>, <<"phone">> => V}, sources => [#{source => <<"osm">>, url => U}], round => I} end,
    Add = fun(X, S) -> element(2, rse_records:add(X, infinity, S)) end,
    S1 = Add(R(<<"u">>, <<"9">>, 1), Add(R(<<"u">>, <<"1">>, 1), rse_records:new())),
    ?assertEqual([], rse_watch:changes(S1, Add(R(<<"w">>, <<"2">>, 2), S1))),
    ?assertMatch([{_, <<"phone">>, <<"1">>, <<"2">>}], rse_watch:changes(S1, Add(R(<<"u">>, <<"2">>, 2), S1))).

names_test() ->
    Who = #{1 => <<"ann smith bob lee">>, 2 => any},
    Ok = fun(S) -> rse_study:rightly_named(S, Who) end,
    ?assertEqual([true, false, true, true], [Ok(S) || S <- [<<"Smith et al. [1] show it.">>, <<"Burrows et al. [1] show it.">>, <<"Burrows et al. [2].">>, <<"The Hall [1] thruster.">>]]),
    ?assertEqual(<<"As in Roy and by Lee, x[i] is [a].">>, rse_text:uncited(<<"As in Roy [3] and by Lee [1, 4-6], x[i] is [a].">>)),
    ?assertEqual({<<"Smith et al. [1] has 77. So.">>, 0}, rse_text:grounded(<<"Smith et al. [1] has 77. So.">>, fun(_) -> <<"77">> end)),
    ?assertEqual(#{<<"title">> => <<"On X">>, <<"abstract">> => <<"A.">>}, rse_study:parts(<<"## Title: On X\n## Abstract\nA.\n">>)),
    ?assertEqual(#{<<"title">> => <<"On PINNs: A Study">>, <<"abstract">> => <<"A.">>}, rse_study:parts(<<"## On PINNs: A Study  \n\n## Abstract  \nA.\n">>)),
    ?assertEqual([true, true, false], [rse_study:sweeping(X) || X <- [<<"None report errors.">>, <<"So no study does it.">>, <<"It has no noise [1].">>]]).

notes_test() ->
    T = <<"We train the net on Foo. The accu-\nracy of the spiking network reaches 91.5 percent on the held out part of Foo after ten epochs.">>,
    F = fun(S, Q) -> rse_src_fulltext:notes(#{<<"question">> => <<"q">>, <<"findings">> => [#{<<"statement">> => S, <<"quote">> => Q}]}, T) end,
    Q = <<"The accuracy of the spiking network reaches 91.5 percent on the held out part of Foo">>,
    ?assertMatch({ok, #{<<"findings">> := [_], <<"dropped">> := 0}}, F(<<"It reaches 91.5 percent.">>, Q)),
    ?assertEqual(none, F(<<"It reaches 95.1 percent.">>, Q)),
    ?assertEqual(none, F(<<"It is good.">>, <<"The network is better than all of the other networks on Foo">>)),
    ?assertEqual(none, F(<<"It is good.">>, <<"on Foo">>)).

no_address_test() ->
    ?assertEqual(#{<<"name">> => <<"A">>}, rse_src_web:grounded(#{<<"name">> => <<"A">>, <<"email">> => <<"[email protected]">>}, [<<"name">>, <<"email">>],
                                                                rse_text:norm(<<"A [email protected]">>))).

phrases_test() ->
    Q = <<"physics-informed neural network AND plasma">>,
    ?assertEqual([<<"physics informed neural network">>, <<"plasma">>], rse_text:phrases(Q)),
    R = fun(T) -> rse_records:paper(<<"x">>, <<"u">>, #{<<"title">> => T}) end,
    ?assert(rse_records:relevant(Q, R(<<"A physics-informed neural network for plasma sheaths">>))),
    ?assertNot(rse_records:relevant(Q, R(<<"A physics-informed neural network for bridges">>))),
    [#{url := U}] = rse_src_arxiv:start(#{query => Q, max => 10}),
    ?assertNotEqual(nomatch, binary:match(uri_string:percent_decode(U), <<"all:\"physics+informed+neural+network\"+AND+all:\"plasma\"">>)).

rank_test() ->
    R = fun(F, Ss) -> #{type => paper, fields => F, sources => [#{source => S, url => <<"http://", S/binary, ".org">>} || S <- Ss]} end,
    Spec = #{topic => <<"spiking networks">>},
    ?assertEqual(100, rse_rank:words_match(R(#{<<"title">> => <<"Networks, spiking">>}, []), Spec)),
    ?assertEqual(50, rse_rank:words_match(R(#{<<"title">> => <<"Social networks">>}, []), Spec)),
    ?assertEqual(32, rse_rank:adequacy(R(#{<<"date">> => <<"2026">>, <<"doi">> => <<"1">>}, [<<"arxiv">>, <<"fulltext">>]), Spec)),
    ?assertEqual(52, rse_rank:adequacy(R(#{<<"date">> => <<"2026">>, <<"doi">> => <<"1">>}, [<<"arxiv">>, <<"crossref">>]), Spec)),
    P = fun(T, M, A, On) -> #{fields => #{<<"title">> => T, <<"match">> => M, <<"adequacy">> => A, <<"on_topic">> => On}} end,
    ?assertEqual([<<"c">>, <<"b">>, <<"a">>, <<"d">>],
                 [T || #{fields := #{<<"title">> := T}} <- rse_rank:order(<<"match">>, [P(<<"a">>, 33, 90, true), P(<<"b">>, 67, 10, true), P(<<"c">>, 67, 20, true), P(<<"d">>, 0, 99, false)])]).

%% of one grade, papers are read from the whole period, the most cited of each part first
to_read_test() ->
    P = fun(T, D, C, F) -> #{type => paper, aliases => [T], sources => [],
                             fields => maps:merge(#{<<"title">> => T, <<"date">> => D, <<"cited_by">> => C, <<"match">> => 100, <<"on_topic">> => true,
                                                    <<"arxiv_id">> => <<"2501.00001">>}, F)} end,
    Without = fun(K, #{fields := F} = R) -> R#{fields := maps:remove(K, F)} end,
    Names = fun(L) -> [T || #{fields := #{<<"title">> := T}} <- L] end,
    N1 = P(<<"n1">>, <<"2026-03-01">>, 0, #{}),
    All = [N1, P(<<"n2">>, <<"2026-03-20">>, 0, #{}), P(<<"n3">>, <<"2026-03-10">>, 1, #{}),
           P(<<"o1">>, <<"2025-01-10">>, 5, #{}), P(<<"o2">>, <<"2025-02-10">>, 50, #{}),
           P(<<"m1">>, <<"2025-08-10">>, 7, #{}), P(<<"m2">>, <<"2025-08-20">>, 0, #{})],
    ?assertEqual([<<"n3">>, <<"m1">>, <<"o2">>, <<"n2">>, <<"m2">>, <<"o1">>, <<"n1">>], Names(rse_rank:to_read(All))),
    ?assertEqual(rse_rank:to_read(All), rse_rank:to_read(lists:reverse(All))),
    %% the grade goes first, then the model's word before the request's words, whatever the citations
    Words = Without(<<"on_topic">>, P(<<"w">>, <<"2025-05-01">>, 999, #{})),
    Low = P(<<"low">>, <<"2025-05-01">>, 999, #{<<"match">> => 67}),
    Off = P(<<"off">>, <<"2025-05-01">>, 999, #{<<"match">> => 0, <<"on_topic">> => false}),
    ?assertEqual([<<"n1">>, <<"w">>, <<"low">>, <<"off">>], Names(rse_rank:to_read([Off, Low, Words, N1]))),
    %% no date, a year only, a count that is none, a coming issue: none is lost
    Odd = [P(<<"u">>, <<>>, 1, #{}), P(<<"y">>, <<"2025">>, null, #{}), P(<<"f">>, <<"2099-01-01">>, 0, #{}), P(<<"x">>, <<"n.d.">>, 0, #{})],
    ?assertEqual(lists:sort(Names(Odd ++ All)), lists:sort(Names(rse_rank:to_read(Odd ++ All)))),
    ?assertEqual([], rse_rank:to_read([])),
    %% one very old paper does not push all the others into one part
    Many = [P(integer_to_binary(I), <<"2026-0", (integer_to_binary(1 + I rem 9))/binary, "-01">>, I, #{}) || I <- lists:seq(1, 60)],
    First = lists:sublist(rse_rank:to_read([P(<<"old">>, <<"1950-01-01">>, 9, #{}) | Many]), 3),
    ?assertEqual([2, 1, 0], [(binary_to_integer(binary:part(D, 5, 2)) - 1) div 3 || #{fields := #{<<"date">> := D}} <- First]),
    %% a second round goes on where the first stopped; what has no open text takes no turn; the owner's come first
    Recs = [Without(<<"arxiv_id">>, P(<<"c">>, <<"2026-03-05">>, 500, #{})) | All],
    Targets = fun(Rs, Tried) -> [A || {A, _, _} <- rse_study:targets(#{read => 3}, Rs, Tried)] end,
    ?assertEqual([<<"n3">>, <<"m1">>, <<"o2">>], Targets(Recs, [])),
    ?assertEqual([<<"n2">>, <<"m2">>, <<"o1">>], Targets(Recs, Targets(Recs, []))),
    ?assertEqual([<<"mine">>, <<"n3">>, <<"m1">>], Targets([P(<<"mine">>, <<"2019-01-01">>, 0, #{<<"given">> => true}) | Recs], [])).

%% of more records than a model can grade the promising ones are asked about; what several of the best papers cite is read first
promising_test() ->
    Spec = #{topic => <<"spiking networks">>, queries => [<<"spiking networks">>]},
    P = fun(I, T, Abs, C) -> rse_records:paper(<<"arxiv">>, <<"u">>, #{<<"title">> => T, <<"abstract">> => Abs, <<"cited_by">> => C, <<"arxiv_id">> => integer_to_binary(I)}) end,
    Fill = [P(I, <<"Cooking">>, <<"soup">>, 9) || I <- lists:seq(1, 3000)],
    Best = P(9001, <<"Spiking networks">>, <<"x">>, 0), Less = P(9002, <<"Else">>, <<"spiking networks">>, 500),
    Order = [maps:get(<<"arxiv_id">>, F) || {_, #{fields := F}} <- rse_rank:promising(lists:enumerate(Fill ++ [Less, Best]), Spec)],
    ?assertEqual([<<"9001">>, <<"9002">>, <<"1">>], lists:sublist(Order, 3)),
    %% of 4 to be read one is of those that two of the best papers cite, however it was graded: the one with the request's words
    G = fun(I, T, M, C, By) -> #{fields := F} = R = P(I, T, <<>>, C), R1 = R#{fields := F#{<<"match">> => M, <<"on_topic">> => M > 0}}, case By of [] -> R1; _ -> R1#{cited_in => By} end end,
    Two = [<<"a">>, <<"b">>],
    Rs = [G(I, iolist_to_binary(["A good paper on something ", integer_to_list(I)]), 100, 50 - I, []) || I <- lists:seq(11, 16)]
        ++ [G(1, <<"A tool that everybody uses">>, 33, 900, [<<"c">> | Two]), G(2, <<"The first of the spiking networks">>, 33, 5, Two), G(3, <<"Spiking networks once more">>, 33, 70, [<<"a">>]), G(4, <<"Spiking networks of cooks">>, 0, 70, Two)],
    To = fun(N) -> [A || {A, _, _} <- rse_study:targets(Spec#{read => N}, Rs, [])] end,
    ?assertEqual([<<"arxiv:2">>, <<"arxiv:11">>, <<"arxiv:12">>, <<"arxiv:13">>], To(4)),
    ?assertEqual([<<"arxiv:11">>, <<"arxiv:12">>, <<"arxiv:13">>], To(3)),
    %% found by two of them, a record keeps both, through the log too
    {new, S1} = rse_records:add((P(7, <<"One">>, <<>>, 1))#{cited_in => [<<"a">>]}, 9, rse_records:new()),
    {merged, S2} = rse_records:add((P(7, <<"One">>, <<>>, 1))#{cited_in => [<<"b">>]}, 9, S1),
    [R7] = rse_records:list(S2),
    ?assertMatch(#{cited_in := [<<"a">>, <<"b">>]}, rse_records:from_json(rse_records:json(R7))).

%% sentences a study of 2026-12-27 was given out with, and ones that were right
turned_test() ->
    G = fun(B, Own, Rs) -> #{<<"kind">> => <<"accuracy">>, <<"quantity">> => <<"success">>, <<"unit">> => <<"%">>, <<"better">> => B, <<"data">> => <<>>, <<"power">> => <<>>, <<"how">> => <<"measured">>,
                             <<"rows">> => [#{<<"name">> => N, <<"own">> => lists:member(N, Own), <<"value">> => V, <<"hardware">> => <<>>} || {N, V} <- Rs]} end,
    Rsi = [G(<<"higher">>, [<<"CLS-RSI">>], [{<<"CLS-RSI">>, <<"77.11">>}, {<<"RRSI">>, <<"68.35">>}, {<<"GEPA">>, <<"66.70">>}]), G(<<"higher">>, [<<"CLS-RSI">>], [{<<"CLS-RSI">>, <<"60">>}, {<<"RRSI">>, <<"61.5">>}])],
    Rua = [G(<<"higher">>, [<<"EmbodiedEvo">>], [{<<"EmbodiedEvo">>, <<"68.9">>}, {<<"RPent">>, <<"67.2">>}, {<<"Zero-Shot">>, <<"13.3">>}]), G(<<"lower">>, [<<"EmbodiedEvo">>], [{<<"EmbodiedEvo">>, <<"48.4">>}, {<<"RPent">>, <<"55.1">>}])],
    Rvd = [G(<<"higher">>, [<<"RVD (ours)">>], [{<<"RVD (ours)">>, <<"44.8">>}, {<<"Pairwise prompted selector">>, <<"40.1">>}, {<<"Oracle coverage">>, <<"57.1">>}])],
    Poic = [G(<<"higher">>, [<<"PoIC (ours)">>], [{<<"PoIC (ours)">>, <<"0.840">>}, {<<"Majority vote">>, <<"-0.203">>}, {<<"\x{2212} grounded channel"/utf8>>, <<"1.623">>}, {<<"Judge">>, <<"0.2">>}])],
    [?assertMatch({S, [_ | _]}, {S, rse_claims:wrong(S, Gs, [])}) || {S, Gs} <- [
        {<<"The strongest baseline in CLS-RSI's tables is RRSI (68.35), which beats CLS-RSI (77.11) by 12.8%.">>, Rsi},
        {<<"The strongest baseline in RUA-Arena's tables is Zero-Shot (13.3), which beats EmbodiedEvo (68.9) by 5.2x.">>, Rua},
        {<<"Zero-Shot [2] reaches 13.3%, beating EmbodiedEvo (68.9%).">>, Rua}, {<<"RPent outperforms EmbodiedEvo.">>, Rua},
        {<<"The strongest baseline in RVD's tables is Oracle coverage (57.1 on AppWorld), which beats RVD (44.8) by 1.3x.">>, Rvd},
        {<<"Its strongest baseline in Table 1 is \x{2212} grounded channel (1.623)."/utf8>>, Poic}, {<<"Majority vote beats PoIC.">>, Poic}]],
    [?assertEqual({S, []}, {S, rse_claims:wrong(S, Gs, [])}) || {S, Gs} <- [
        {<<"CLS-RSI (77.11) beats RRSI (68.35).">>, Rsi}, {<<"RRSI beats CLS-RSI on one benchmark.">>, Rsi}, {<<"RRSI (61.5) beats CLS-RSI (60) there.">>, Rsi},
        {<<"EmbodiedEvo achieves 68.9%, beating Zero-Shot (13.3%).">>, Rua}, {<<"The strongest baseline is RPent (67.2).">>, Rua}, {<<"Zero-Shot never beats EmbodiedEvo.">>, Rua},
        {<<"Zero-Shot reaches 13.3% and EmbodiedEvo 68.9%, beating RPent.">>, Rua},
        {<<"RVD beats the Pairwise prompted selector (44.8 vs 40.1), below the Oracle coverage of 57.1.">>, Rvd}, {<<"PoIC (0.840) beats Majority vote (-0.203).">>, Poic}]],
    ?assertMatch({#{<<"value">> := <<"44.8">>}, #{<<"name">> := <<"Pairwise prompted selector">>}, _}, rse_rivals:strongest(hd(Rvd))),
    ?assertMatch({_, #{<<"name">> := <<"Judge">>}, _}, rse_rivals:strongest(hd(Poic))),
    [?assert(rse_rivals:rival(N)) || N <- [<<"Nomad">>, <<"No-U-Turn sampler">>, <<"GPT-5">>, <<"Commonly used">>]].

tex_test() ->
    ?assertEqual(<<"\\textbackslash{}input\\{x\\} 5\\% \\ensuremath{\\alpha}\\ensuremath{_{2}} Ivan \\'"/utf8>>,
                 <<(rse_doc:escape(<<"\\input{x} 5% α₂ Иван "/utf8>>))/binary, "\\'">>),
    D = #{title => <<"T">>, authors => [<<"A">>], date => <<"2026-01-01">>, note => <<>>, abstract => <<"x">>, keywords => <<>>, refs => [#{n => 1, text => <<"R">>, url => <<"https://a.b/c_d%20e}">>, label => <<"l">>, note => <<>>}],
          sections => [{<<"S">>, [{text, <<"a **b** [1, 2]\n- c\n- d\n\n### e\n![x](http://evil)">>}, {table, <<"C">>, [{<<"h">>, 0.5}], [[<<"a|b & c">>]]}, {bars, <<"B">>, [{<<"m">>, 3}]}]}]},
    T = rse_doc:tex(D),
    [?assertNotEqual({X, nomatch}, {X, binary:match(T, X)}) || X <- [<<"\\textbf{b} \\cite{p1,p2}">>, <<"\\begin{itemize}\n\\item c\n\\item d\n\\end{itemize}">>, <<"\\subsection{e}">>,
        <<"\\href{https://a.b/c\\_d\\%20e\\%20}">>, <<"\\ensuremath{|}b \\& c">>]],
    ?assertEqual(nomatch, binary:match(unicode:characters_to_binary(rse_doc:md(D)), <<"](http">>)).

study_plan_test() ->
    N = fun(M) -> rse_plan:normalise(M#{<<"topic">> => <<"t">>, <<"level">> => <<"study">>}) end,
    ?assertMatch({ok, #{read := 20, compare := true}}, N(#{})),
    ?assertMatch({error, [_]}, N(#{<<"kind">> => <<"places">>})),
    ?assertMatch({error, [_]}, N(#{<<"own">> => [#{<<"title">> => <<"x">>}]})),
    ?assertMatch({error, [_]}, N(#{<<"own">> => [#{<<"title">> => <<"x">>, <<"text">> => <<"y">>, <<"url">> => <<"javascript:x">>}]})).

citations_test() ->
    ?assertEqual({<<"a [1, 2] b  c [x] [3]">>, 2}, rse_report:citations(<<"a [1, 2, 9] b [12] c [x] [3]">>, 3)).

figures_test() ->
    N = rse_text:norm(<<"Room 12, Sofia. Call +359 2 111">>),
    ?assertEqual(#{<<"city">> => <<"Sofia">>, <<"summary">> => <<"mine">>},
                 rse_src_web:grounded(#{<<"city">> => <<"Sofia">>, <<"phone">> => <<"+359 2 112">>, <<"summary">> => <<"mine">>,
                                        <<"room">> => 1, <<"extra">> => <<"Sofia">>}, [<<"city">>, <<"phone">>, <<"summary">>, <<"room">>], N)).

atom_feed_no_entities_test() ->
    ?assertEqual(error, rse_src_arxiv:entries(<<"<!DOCTYPE f [<!ENTITY e SYSTEM \"file:///etc/hostname\">]><feed><entry><id>&e;</id></entry></feed>">>)).

%% -- papers to start from --

given_test() ->
    A = <<"arxiv:2612.36394">>,
    [?assertEqual({X, A}, {X, rse_src_given:id(X)}) || X <- [<<"2612.36394">>, <<"arXiv:2612.36394v2">>, <<"https://arxiv.org/abs/2612.36394">>, <<"https://arxiv.org/pdf/2612.36394v1.pdf">>,
                                                             <<"https://doi.org/10.48550/arXiv.2612.36394">>]],
    N = <<"doi:10.1038/s43588-026-01089-4">>,
    [?assertEqual({X, N}, {X, rse_src_given:id(X)}) || X <- [<<"https://www.nature.com/articles/s43588-026-01089-4">>, <<"10.1038/S43588-026-01089-4">>, <<"https://doi.org/10.1038/s43588-026-01089-4">>,
                                                             <<"https://link.springer.com/article/10.1038/s43588-026-01089-4?x=1">>]],
    ?assertEqual(<<"arxiv:q-bio/0702001">>, rse_src_given:id(<<"q-bio/0702001">>)),
    [?assertEqual({X, error}, {X, rse_src_given:id(X)}) || X <- [<<"Firefly">>, <<"https://example.org/x">>, <<"10.1/a b">>, 7]],
    {error, [_]} = rse_plan:normalise(#{<<"topic">> => <<"t">>, <<"start_from">> => [<<"2612.36394">>], <<"kind">> => <<"web">>}),
    {error, [_]} = rse_plan:normalise(#{<<"topic">> => <<"t">>, <<"start_from">> => [<<"Firefly">>]}).

%% -- OpenAlex without a key: later pages by number --

openalex_pages_test() ->
    os:unsetenv("RSE_OPENALEX_KEY"),
    U = #{db => <<"openalex">>, query => <<"q">>, max => 1000},
    B = json:encode(#{results => [#{id => <<"W1">>, title => <<"T">>}], meta => #{next_cursor => <<"Ils0">>}}),
    Next = fun(T) -> {ok, [_], [T1]} = rse_src_papers:handle(T, #{body => iolist_to_binary(B)}, #{}), T1 end,
    [T0] = rse_src_papers:start(U),
    Has = fun(#{url := X}, P) -> binary:match(X, P) =/= nomatch end,
    ?assert(Has(T0, <<"cursor=">>)),
    T1 = Next(T0), ?assert(Has(T1, <<"&page=2">>)), ?assert(Has(Next(T1), <<"&page=3">>)),
    os:putenv("RSE_OPENALEX_KEY", "k"),
    ?assert(Has(Next(T0), <<"cursor=Ils0">>)),
    os:unsetenv("RSE_OPENALEX_KEY").

%% Crossref with a cursor is in order of relevance only when asked: else its first page is about anything
crossref_order_test() ->
    [#{url := X}] = rse_src_papers:start(#{db => <<"crossref">>, query => <<"q">>, max => 10}),
    ?assertNotEqual(nomatch, binary:match(X, <<"sort=relevance">>)).

%% a formula in the model's JSON is not lost with all that stands beside it
json_with_tex_test() ->
    ?assertEqual({ok, #{<<"q">> => <<"rate \\alpha_1 \\( x \\) \"so\" \\ done">>, <<"n">> => 1}},
                 rse_text:json(<<"Here: {\"q\": \"rate \\alpha_1 \\( x \\) \\\"so\\\" \\\\ done\", \"n\": 1}">>)),
    ?assertEqual(error, rse_text:json(<<"{\"q\": \"cut">>)),
    %% two quotations given as one value
    ?assertEqual({ok, #{<<"l">> => [#{<<"q">> => <<"a 93.0\" and \"b, 2">>, <<"n">> => 1}, #{<<"q">> => <<"x\" \" vs \" \"y">>}]}},
                 rse_text:json(<<"{\"l\": [{\"q\": \"a 93.0\" and \"b, 2\", \"n\": 1},\n {\"q\": \"x\" \" vs \" \"y\"\n }]}">>)).

%% a paper's reading waits long for the model: its worker is given up much later than another's
lost_worker_test() ->
    Src = #{targets => [{<<"a">>, <<"T">>, [{<<"http://x/1">>, page}]}]},
    [T] = rse_src_fulltext:start(Src),
    D = fun(Task) -> {ok, #{inflight := In}} = rse_unit:advance(#{}, 3 * 3_600_000 * 1_000_000,
                         #{inflight => #{1 => {Task#{id => 1, attempt => 1, not_before => 0}, 0}}, queue => [], now => 0, retried => 0, errors => #{}}), map_size(In) end,
    ?assertEqual({1, 0}, {D(T), D(maps:remove(lost_ms, T))}).

%% -- what is kept of a sentence that is not all right --

clauses_test() ->
    Ok = fun(S) -> binary:match(S, [<<"bad">>, <<"none">>]) =:= nomatch end,
    ?assertEqual({<<"- **Name**: good [1]; fine [3].">>, 1}, rse_text:sentences(<<"- **Name**: good [1]; bad [2]; fine [3].">>, Ok)),
    ?assertEqual({<<"- It is not shown: one is small [1].">>, 1}, rse_text:sentences(<<"- It is not shown: one is small [1]\x{2014}none is large."/utf8>>, Ok)),
    ?assertEqual({<<"Yes.">>, 1}, rse_text:sentences(<<"Yes. All bad; fine.">>, Ok)),
    ?assertEqual([<<"12.5">>], rse_text:numbers(<<"ZCU104 and DVS128 and W4 at 12.50">>)).

short_key_test() ->
    T = <<"We build a spiking network of many small parts and it learns well. ">>,
    J = #{<<"appro">> => <<"A spiking network.">>, <<"readiness">> => <<"Run on a chip. Code is at https://github.com/made/up.">>,
          <<"findings">> => [#{<<"statement">> => <<"It learns.">>, <<"quote">> => <<"many small parts and it learns well">>}]},
    {ok, N} = rse_src_fulltext:notes(J, T),
    ?assertMatch(#{<<"approach">> := <<"A spiking network.">>, <<"readiness">> := <<"Run on a chip.">>}, N).

sweeping_test() ->
    [?assert(rse_study:sweeping(S)) || S <- [<<"[2] and [17] are the only papers to report real hardware runs.">>, <<"The largest SNNs reported use ~11M parameters.">>,
                                             <<"only Firefly and TriSpark demonstrate real deployment">>, <<"No paper does it.">>]],
    [?assertNot(rse_study:sweeping(S)) || S <- [<<"Firefly runs on an FPGA [2].">>, <<"The largest model of the paper has 2.7B parameters [36].">>, <<"It only reports estimates [1].">>]].

%% -- the errors an outside reader found in the second trial's report, and one that was none --

evidence_test() ->
    Fill = iolist_to_binary(lists:duplicate(60, "and other words follow here without any number at all ")),
    Text = <<"We test models up to 2.7B parameters and the gap narrows as they grow. ", Fill/binary,
             "Table 3 MatMul-free LM on Loihi 2 with 370M parameters gives 59.4 tokens per second at 70.8 mJ per token against 720 for Qwen2-500M. ", Fill/binary,
             "IFICON needs 2.7 mJ per prompt with the binary clock at float32 prices. ", Fill/binary,
             "The integer version with 8-bit weights needs 0.71 mJ with unary counts and 0.28 mJ with the clock, an estimate for 45 nm. ">>,
    R = fun(V, Size, How, Q) -> #{<<"kind">> => <<"energy">>, <<"what">> => <<"energy">>, <<"value">> => V, <<"unit">> => <<"mJ">>, <<"of">> => <<"the model">>, <<"size">> => Size, <<"how">> => How, <<"quote">> => Q} end,
    Loihi = <<"370M parameters gives 59.4 tokens per second at 70.8 mJ per token">>,
    Int = <<"needs 0.71 mJ with unary counts and 0.28 mJ with the clock">>,
    [A] = rse_evidence:check([R(<<"70.8">>, <<"370M">>, <<"measured">>, Loihi)], Text),
    ?assertMatch(#{<<"size">> := <<"370M">>, <<"how">> := <<"measured">>}, A),
    %% the largest model of another experiment is not the size of this figure
    [B] = rse_evidence:check([R(<<"70.8">>, <<"2.7B">>, <<"measured">>, Loihi)], Text),
    ?assertNot(is_map_key(<<"size">>, B)),
    %% a table's row quoted with words left out, and with TeX in the text
    [D] = rse_evidence:check([(R(<<"70.8">>, <<"370M">>, <<"measured">>, <<"Ours (370M, system) ... 70.8 ... Energy">>))#{<<"precision">> => <<"INT8">>}],
                             <<"Ours (2.7B) 1 Table Ours (370M, system \\dagger ) 59.4 59.4 \\mathbf{70.8} 70.8 Energy counts"/utf8>>),
    ?assertMatch(#{<<"size">> := <<"370M">>}, D),
    ?assertNot(is_map_key(<<"precision">>, D)),                    %% nothing there says 8 bits
    ?assertEqual([], rse_evidence:check([R(<<"70.8">>, <<>>, <<"measured">>, <<"Ours (13B, chip) ... 70.8">>)], Text)),
    %% the wrong words quoted: the figure is found by its unit and its baseline's figure, or not at all
    T2 = <<"The clock needs 2.4 times less compute energy than the dense one. ", Fill/binary, "\nWith integers it needs less (0.28 against 0.67 mJ), so we say.\n", Fill/binary>>,
    Wrong = (R(<<"0.28">>, <<"4.80M">>, <<"estimated">>, <<"The clock needs 2.4 times less compute energy than the dense one">>))#{<<"against_value">> => <<"0.67">>},
    ?assertMatch([#{<<"value">> := <<"0.28">>, <<"against_value">> := <<"0.67">>, <<"quote">> := <<"With integers it needs less (0.28 against 0.67 mJ), so we say.">>} = E] when not is_map_key(<<"size">>, E),
                 rse_evidence:check([Wrong], T2)),
    ?assertEqual([], rse_evidence:check([Wrong#{<<"against_value">> := <<"0.12">>}, Wrong#{<<"unit">> := <<"GB">>}, Wrong#{<<"value">> := <<"0.2">>}], T2)),
    %% an estimate is none measured; a figure that is not there, or words that are not, are nothing
    [C] = rse_evidence:check([R(<<"0.28">>, <<>>, <<"measured">>, Int)], Text),
    ?assertMatch(#{<<"how">> := <<"estimated">>}, C),
    ?assertEqual([], rse_evidence:check([R(<<"70.9">>, <<>>, <<"measured">>, Loihi), R(<<"0.28">>, <<>>, <<"measured">>, <<"these words are not in the paper at all">>), 7], Text)),
    ?assert(rse_evidence:mixed(<<"The 2.7B-parameter model runs on Loihi 2 at 70.8 mJ/token [1].">>, [A])),
    ?assert(rse_evidence:mixed(<<"Models with 2.7 billion parameters run at 70.8 mJ [1].">>, [A])),
    ?assertNot(rse_evidence:mixed(<<"The 370M model runs on Loihi 2 at 70.8 mJ/token [1].">>, [A])),
    ?assertNot(rse_evidence:mixed(<<"Tested up to 2.7B parameters, the 370M model runs at 70.8 mJ/token [1].">>, [A])),
    ?assert(rse_evidence:mixed(<<"It was measured at 0.28 mJ per prompt [1].">>, [C])),
    %% within 0.42 of another INT8, not of FP32
    F = #{<<"value">> => <<"+0.42">>, <<"precision">> => <<"int8">>, <<"against">> => <<"multiply-using int8">>},
    ?assert(rse_evidence:doubtful(<<"Its INT8 accuracy matches FP32 within 0.42 points [1].">>, [F])),
    ?assertNot(rse_evidence:doubtful(<<"It is within 0.42 points of the INT8 version with multipliers [1].">>, [F])),
    ?assertNot(rse_evidence:doubtful(<<"INT8 stays within 0.9 points of FP32 [1].">>, [F])),
    %% right as it was: 0.28 mJ is the 8-bit version with the clock
    ?assertNot(rse_evidence:mixed(<<"IFICON is estimated at 0.28 mJ per prompt at 8-bit with binary clock coding [1].">>, [C])),
    ?assertNot(rse_evidence:mixed(<<"IFICON reports 0.28 mJ per prompt at 8-bit with binary clock coding [1].">>, [C])).

proof_test() ->
    ?assertEqual({<<"Variants (ePC, DKP-PC) and REACT run.">>, #{doubled => 2}}, rse_proof:text(<<"Variants (ePC, ePC, DKP-PC) and REACT, REACT run.">>)),
    ?assertEqual({<<"PC, PC-net and SNN, SNNs.">>, #{}}, rse_proof:text(<<"PC, PC-net and SNN, SNNs.">>)),
    ?assertEqual({<<"## A\n- one\n\n## B\ntwo">>, #{empty => 1}}, rse_proof:text(<<"## A\n- one\n\n## Open questions\n\n## B\ntwo">>)),
    ?assertEqual({<<"one">>, #{empty => 1}}, rse_proof:text(<<"one\n## Scalability and Training Efficiency via">>)),
    ?assertEqual({<<"## Scalability and Training Efficiency\none">>, #{}}, rse_proof:text(<<"## Scalability and Training Efficiency via  \none">>)),
    L = <<"This is a rather long sentence that says one thing about the papers [1].">>,
    ?assertEqual({<<L/binary, " Short.">>, #{repeated => 1}}, rse_proof:text(<<L/binary, " ", L/binary, " Short.">>)).

other_scripts_test() ->
    ?assertEqual(<<"Jin, [non-Latin text], Wang [?]">>, rse_doc:escape(<<"Jin, 君愷 吉, Wang ☃"/utf8>>)),
    ?assertEqual(<<"[non-Latin text] on CIFAR?">>, rse_doc:escape(<<"数据集 on CIFAR?"/utf8>>)).

versions_test() ->
    R = fun(F) -> #{aliases => [<<"arxiv:1">>], fields => F} end,
    P = #{<<"arxiv_id">> => <<"2406.02528">>, <<"doi">> => <<"10.1038/x">>},
    ?assertEqual([{<<"arxiv:1">>, <<"10.1038/x">>}], rse_src_versions:targets([R(P), R(maps:remove(<<"doi">>, P)), R(P#{<<"doi">> := <<"10.48550/arxiv.1">>})])),
    ?assertMatch({ok, [#{type := update, fields := #{<<"published_abstract">> := <<"28 times less">>}}], []},
                 rse_src_versions:handle(#{for => <<"a">>, url => <<"u">>}, #{body => <<"{\"abstract\":\"28 times\\n less\"}">>}, #{})).

%% -- the errors found in the fourth trial's report, sentence by sentence --

rivals_test() ->
    Text = <<"Table 1 (PTB): Firefly (FP32) 73,094 87.18 5.33 / 3.13 Mamba (4L-46D) 75,557 81.90 125.38 iTransformer 837,506 83.89 58.52 "
             "Table 3: Firefly (Mul-Free) 87.41 0.44 183 80.70 Firefly 86.99 3.70 112 421.46 SpikeMamba (our port) 77.91 3.57 109 389.02 "
             "Including the static FPGA rail, PTB Mul-Free uses 594 mJ total (86% static). On Jetson Orin, baselines use dynamic / total energy "
             "37/111 (iTransformer), 217/466 (MTST), 234/488 (Reformer). ">>,
    Row = fun(N, O, V) -> #{<<"name">> => N, <<"own">> => O, <<"value">> => V, <<"hardware">> => case O of true -> <<"MindCore SoC">>; false -> <<>> end} end,
    G = fun(K, P, B, Rs) -> #{<<"kind">> => K, <<"quantity">> => <<K/binary, " per inference">>, <<"unit">> => <<"mJ">>, <<"better">> => B, <<"data">> => <<"PTB">>, <<"power">> => P, <<"how">> => <<"measured">>, <<"rows">> => Rs} end,
    MF = <<"Firefly (Mul-Free)">>,
    Gs = rse_rivals:check([
        G(<<"energy">>, <<"total">>, <<"lower">>, [Row(MF, true, <<"594">>), Row(<<"iTransformer">>, false, <<"111">>), Row(<<"MTST">>, false, <<"466">>), Row(<<"Reformer">>, false, <<"999">>)]),
        G(<<"energy">>, <<"dynamic">>, <<"lower">>, [Row(MF, true, <<"80.70">>), Row(<<"Firefly">>, false, <<"421.46">>), Row(<<"SpikeMamba (our port)">>, false, <<"389.02">>),
                                                     Row(<<"iTransformer">>, false, <<"37">>), Row(<<"MTST">>, false, <<"217">>), Row(<<"Reformer">>, false, <<"234">>)]),
        G(<<"accuracy">>, <<>>, <<"higher">>, [Row(MF, true, <<"87.41">>), Row(<<"Firefly">>, false, <<"86.99">>), Row(<<"SpikeMamba (our port)">>, false, <<"77.91">>), Row(<<"Mamba (4L-46D)">>, false, <<"389.02">>)]),
        #{<<"rows">> => 7}, G(<<"energy">>, <<"total">>, <<"lower">>, [Row(<<"Nowhere">>, true, <<"594">>)])], <<"Firefly: Multiplier-Free Models">>, Text),
    [Total, Dynamic, Acc] = Gs,
    Of = fun(#{<<"rows">> := Rs}) -> [{N, V, O} || #{<<"name">> := N, <<"value">> := V, <<"own">> := O} <- Rs] end,
    %% 594 is found by "Mul-Free"; 999 is nowhere; another row's figure is not taken; a variant is its own
    ?assertEqual([{MF, <<"594">>, true}, {<<"iTransformer">>, <<"111">>, false}, {<<"MTST">>, <<"466">>, false}], Of(Total)),
    ?assert(lists:member({<<"Firefly">>, <<"421.46">>, true}, Of(Dynamic))),
    ?assertNot(lists:keymember(<<"Mamba (4L-46D)">>, 1, Of(Acc))),
    L = rse_rivals:line(Total),
    ?assertMatch({_, _}, binary:match(L, <<"STRONGEST OTHER: iTransformer, 5.4 times better than the paper's best">>)),
    ?assertMatch({_, _}, binary:match(L, <<"total power">>)),
    ?assertMatch([[<<"[2]">>, _, <<"measured, total power">>, _, <<"iTransformer: 111">>, <<"**the other**, 5.4 times">>] | _], rse_rivals:table([{2, Gs}])),
    W = fun(S) -> rse_rivals:wrong(S, Gs) end,
    ?assertMatch([_ | _], W(<<"Firefly beats SpikeMamba (86.99%, 421.46 mJ) [2]."/utf8>>)),
    ?assertMatch([_ | _], W(<<"Its energy is 2.2\x{d7} lower than MTST/Reformer [2]."/utf8>>)),
    ?assertMatch([_ | _], W(<<"Firefly is 5.4 times more energy-efficient than iTransformer [2].">>)),
    ?assertMatch([_ | _], W(<<"In energy Firefly outperforms iTransformer [2].">>)),
    [?assertEqual({S, []}, {S, W(S)}) || S <- [
        <<"Firefly beats SpikeMamba (77.91%, 389.02 mJ) [2].">>, <<"Firefly reaches 87.41% against SpikeMamba (87.41% vs 77.91%) [2].">>,
        <<"Its dynamic energy is 2.7\x{d7} lower than MTST [2]."/utf8>>, <<"It needs 2.2\x{d7} more dynamic energy than iTransformer [2]."/utf8>>,
        <<"The accuracy of Firefly surpasses SpikeMamba [2].">>, <<"SpikeMamba was ported [2].">>]],
    ?assertMatch(<<"iTransformer needs less", _/binary>>, rse_rivals:unsaid(<<"Energy falls 2.7\x{d7} against MTST [2]."/utf8>>, Gs)),
    ?assertEqual(<<>>, rse_rivals:unsaid(<<"Energy falls 2.7\x{d7} against MTST, though iTransformer needs less [2]."/utf8>>, Gs)),
    ?assertEqual(<<>>, rse_rivals:unsaid(<<"Accuracy rises 3% [2].">>, Gs)),
    ?assertNot(rse_rivals:measured([Total#{<<"how">> := <<"estimated">>}])),
    %% a count of operations is no energy; the paper's own reference numbers and its data are not names and hardware; said twice is once
    Ops = <<"IFICON needs 6.9\x{d7}10^9 ACs and 6.5 mJ per prompt. ICON-linear needs 13.3 mJ and is as in Foo. IFICON runs at 6.9% of capacity."/utf8>>,
    Two = fun(P, V) -> G(<<"energy">>, P, <<"lower">>, [(Row(<<"IFICON [7]">>, true, V))#{<<"hardware">> := <<"PTB">>}, Row(<<"ICON-linear">>, false, <<"13.3">>)]) end,
    ?assertEqual([], rse_rivals:check([Two(<<"total">>, <<"6.9">>)], Ops)),
    ?assertMatch([#{<<"rows">> := [#{<<"name">> := <<"IFICON">>, <<"hardware">> := <<>>} | _]}], rse_rivals:check([Two(<<"total">>, <<"6.5">>), Two(<<"dynamic">>, <<"6.5">>)], Ops)),
    %% names and figures in two lines
    ?assertMatch([_], rse_rivals:check([G(<<"energy">>, <<"computed">>, <<"lower">>, [Row(<<"Ours">>, true, <<"1.2">>), Row(<<"ResNet">>, false, <<"3.4">>), Row(<<"VGG">>, false, <<"5.6">>)])],
                                       <<"Method Ours ResNet VGG Energy (mJ) 1.2 3.4 5.6">>)).

kinds_test() ->
    R = #{<<"kind">> => <<"energy">>, <<"what">> => <<"final prediction energy">>, <<"value">> => <<"0.168">>, <<"how">> => <<"measured">>},
    ?assertMatch(#{<<"kind">> := <<"other">>}, rse_evidence:settled(R)),
    [?assertMatch({U, #{<<"kind">> := <<"energy">>}}, {U, rse_evidence:settled(R#{<<"unit">> => U})}) || U <- [<<"mJ">>, <<"\x{3bc}J per sample"/utf8>>, <<"%">>, <<"\x{d7}"/utf8>>, <<"W">>, <<"pJ/SOP">>]],
    ?assertMatch(#{<<"kind">> := <<"other">>}, rse_evidence:settled(R#{<<"kind">> := <<"speed">>, <<"unit">> => <<"epochs">>})),
    ?assertMatch(#{<<"how">> := <<"from synthesis">>}, rse_evidence:settled(R#{<<"unit">> => <<"LUTs">>, <<"quote">> => <<"Post-implementation utilization per SPC is 93 LUTs">>})),
    %% 6.9 is a count of operations there
    T = <<"With float32 prices IFICON needs 6.9\x{d7}10^9 ACs and 6.5 mJ per prompt, most of it in the synaptic accumulates"/utf8>>,
    E = fun(V) -> #{<<"kind">> => <<"energy">>, <<"what">> => <<"compute energy">>, <<"value">> => V, <<"unit">> => <<"mJ">>, <<"how">> => <<"estimated">>, <<"quote">> => T} end,
    ?assertEqual([], rse_evidence:check([E(<<"6.9">>)], T)),
    ?assertMatch([#{<<"value">> := <<"6.5">>}], rse_evidence:check([E(<<"6.5">>)], T)).

%% -- what the rewritten fourth report still had wrong, sentence by sentence --

claims_test() ->
    Row = fun(N, O, V) -> #{<<"name">> => N, <<"own">> => O, <<"value">> => V, <<"hardware">> => <<>>} end,
    G = fun(K, P, B, Rs) -> #{<<"kind">> => K, <<"quantity">> => <<K/binary, " per sample">>, <<"unit">> => <<"mJ">>, <<"better">> => B, <<"data">> => <<>>, <<"power">> => P, <<"how">> => <<"measured">>, <<"rows">> => Rs} end,
    Fire = [G(<<"energy">>, <<"total">>, <<"lower">>, [Row(<<"Firefly (Mul-Free)">>, true, <<"594">>), Row(<<"iTransformer">>, false, <<"111">>), Row(<<"MTST">>, false, <<"466">>)]),
            G(<<"energy">>, <<"dynamic">>, <<"lower">>, [Row(<<"Firefly (Mul-Free)">>, true, <<"80.70">>), Row(<<"Firefly">>, true, <<"421.46">>), Row(<<"iTransformer">>, false, <<"37">>), Row(<<"MTST">>, false, <<"217">>), Row(<<"Medformer">>, false, <<"537">>)]),
            G(<<"accuracy">>, <<>>, <<"higher">>, [Row(<<"Firefly">>, true, <<"87.41">>), Row(<<"SpikeMamba">>, false, <<"77.91">>)])],
    Pp = [#{<<"value">> => V, <<"unit">> => <<"pp">>, <<"against">> => A} || {V, A} <- [{<<"-0.19">>, <<"Firefly (FP32)">>}, {<<"+0.42">>, <<"Firefly (int8)">>}]],
    Ific = [G(<<"energy">>, <<"computed">>, <<"lower">>, [Row(<<"IFICON">>, true, <<"2.7">>), Row(<<"ICON-linear (float32)">>, false, <<"13.3">>), Row(<<"ICON-LM (float32)">>, false, <<"84">>)]),
            G(<<"accuracy">>, <<>>, <<"lower">>, [Row(<<"IFICON">>, true, <<"0.065">>), Row(<<"ICON-LM (published)">>, false, <<"0.015">>)])],
    F = fun(S) -> rse_claims:wrong(S, Fire, Pp) end, I = fun(S) -> rse_claims:wrong(S, Ific, []) ++ rse_rivals:wrong(S, Ific) end,
    [?assertMatch({S, [_ | _]}, {S, F(S)}) || S <- [
        <<"Its strongest baseline is iTransformer (111 mJ), which Firefly trails in total energy but beats in dynamic energy and latency.">>,
        <<"Firefly has only 0.42 pp drop vs. FP32.">>, <<"It has a 0.42 pp gain over FP32.">>, <<"Its 0.19 pp gain is small.">>,
        <<"Its energy is 2.2\x{2013}6.7\x{d7} below other SNNs."/utf8>>]],
    [?assertEqual({S, []}, {S, F(S)}) || S <- [
        <<"Its strongest baseline is iTransformer (111 mJ), which Firefly trails in total energy and in dynamic energy.">>, <<"It is compared with MTST, which it beats in dynamic energy but trails in total energy.">>,
        <<"Multiplier-free int8 has a 0.42 pp gain over int8.">>, <<"It has a 0.19 pp drop vs FP32.">>, <<"Its dynamic energy is 2.7\x{2013}6.7\x{d7} below MTST and Medformer."/utf8>>, <<"iTransformer needs less (81 vs 37 mJ).">>]],
    [?assertMatch({S, [_ | _]}, {S, I(S)}) || S <- [
        <<"IFICON trails ICON-LM in accuracy but beats it in energy (2.7 mJ vs 6.5 mJ float32).">>, <<"IFICON trades 4.3\x{d7} lower accuracy for 5\x{d7} lower energy vs. ICON-LM."/utf8>>]],
    [?assertEqual({S, []}, {S, I(S)}) || S <- [
        <<"IFICON needs 4.9\x{d7} less energy than ICON-linear (2.7 vs 13.3 mJ)."/utf8>>, <<"IFICON is 4.3\x{d7} less accurate than ICON-LM (0.065 vs 0.015)."/utf8>>]],
    C = fun(W, L) -> rse_claims:mislabelled(#{<<"says">> => W, <<"left">> => L}, Ific) end,
    ?assert(C(<<"Energy saving of IFICON vs ICON-linear (float32)">>, <<"6.5/2.7">>)),
    ?assertNot(C(<<"Energy saving of IFICON vs ICON-linear">>, <<"13.3/2.7">>)),
    ?assertNot(C(<<"Error of IFICON vs IFICON-QIF">>, <<"0.073/0.065">>)),
    %% what is left out is said once, and not when it is there
    About = fun(S) -> [{S, #{n => 2, rivals => Fire, admits => [<<"Running it is not competitive with GPU systems for offline processing of large data in parallel.">>]}}] end,
    T = rse_claims:fair(<<"## A theme\nEnergy falls 2.7\x{d7} against MTST [2].\nEnergy falls 2.7\x{d7} again [2]."/utf8>>, About),
    ?assertMatch([_, _], binary:split(T, <<"iTransformer needs less: 111 against 594 mJ">>, [global])),
    ?assertMatch([_, _], binary:split(T, <<"concede: \"Running it is not competitive">>, [global])),
    Said = <<"Energy falls 2.7\x{d7} against MTST, iTransformer needs less, and for offline processing of data in parallel it is not competitive with GPU systems [2]."/utf8>>,
    ?assertEqual(Said, rse_claims:fair(Said, About)).

%% "Its energy ..." is about the paper named before it
following_test() ->
    Row = fun(N, O, V) -> #{<<"name">> => N, <<"own">> => O, <<"value">> => V, <<"hardware">> => <<>>} end,
    G = #{<<"kind">> => <<"energy">>, <<"quantity">> => <<"dynamic energy">>, <<"unit">> => <<"mJ">>, <<"better">> => <<"lower">>, <<"data">> => <<>>, <<"power">> => <<"dynamic">>, <<"how">> => <<"measured">>,
          <<"rows">> => [Row(<<"Firefly">>, true, <<"80.70">>), Row(<<"iTransformer">>, false, <<"37">>)]},
    Ctx = #{follows => #{}, entries => [#{n => 2, read => true, rec => #{fields => #{<<"title">> => <<"Firefly: Models">>}, study => #{<<"rivals">> => [G]}}}]},
    S = <<"Its dynamic energy is 81 mJ, 5.2\x{d7} lower than its own variant and 2.2\x{d7} lower than iTransformer (37 mJ)."/utf8>>,
    Fs = rse_study:following(Ctx, <<"Firefly [2] runs on a board. ", S/binary, "\nIts line is another.">>),
    ?assertEqual(#{S => 2}, Fs),
    ?assertEqual([], rse_study:faults(Ctx, S)),
    ?assertMatch([_ | _], rse_study:faults(Ctx#{follows := Fs}, S)).

power_test() ->
    G = fun(H) -> #{<<"kind">> => <<"energy">>, <<"quantity">> => <<"total energy">>, <<"unit">> => <<"mJ">>, <<"better">> => <<"lower">>, <<"power">> => <<"total">>, <<"how">> => <<"measured">>,
        <<"rows">> => [#{<<"name">> => <<"Ours">>, <<"own">> => true, <<"value">> => <<"5.88">>, <<"hardware">> => H}, #{<<"name">> => <<"Other">>, <<"own">> => false, <<"value">> => <<"7.49">>, <<"hardware">> => H}]} end,
    P = fun(H, T) -> [#{<<"power">> := X, <<"how">> := Y}] = rse_rivals:check([G(H)], <<"Ours 5.88 Other 7.49. ", T/binary>>), {X, Y} end,
    ?assertEqual({<<>>, <<"measured">>}, P(<<"Loihi 2">>, <<"Energy per token was measured.">>)),
    ?assertEqual({<<"total">>, <<"measured">>}, P(<<"Loihi 2">>, <<"It includes the static power.">>)),
    ?assertEqual({<<"computed">>, <<"estimated">>}, P(<<"NVIDIA RTX 3090">>, <<"With 4.6 pJ a MAC, total energy is low.">>)),
    ?assertEqual({<<"computed">>, <<"estimated">>}, P(<<"22nm process">>, <<"The total energy is low.">>)),
    ?assertEqual({<<>>, <<>>}, P(<<"NVIDIA RTX 3090">>, <<"The total energy is low.">>)),
    ?assertEqual({<<"total">>, <<"measured">>}, P(<<"NVIDIA RTX 3090">>, <<"The total energy was read with nvidia-smi.">>)).

untitled_test() ->
    ?assertMatch(#{<<"title">> := <<"Spikes on Chips">>, <<"abstract">> := <<"This study compares them.">>, <<"conclusion">> := <<"Done.">>},
                 rse_study:parts(<<"## Spikes on Chips\n\nThis study compares them [2].\n\n## Keywords\na, b\n\n## Conclusion\nDone.">>)),
    ?assert(rse_study:sweeping(<<"However, all hardware measurements exclude static power.">>)).

%% whose words are whose, in a sentence with several references
parts_test() ->
    Names = #{1 => [<<"IFICON">>], 2 => [<<"Firefly">>], 9 => [<<"CLANE">>]},
    ?assertEqual([{<<"[1] IFICON is less accurate, while ">>, 1}, {<<"[2] Firefly is exact.">>, 2}], rse_claims:parts(<<"Mixed: [1] IFICON is less accurate, while [2] Firefly is exact.">>, Names)),
    ?assertEqual([{<<"Firefly [2] is exact, ">>, 2}, {<<"CLANE [9] learns.">>, 9}], rse_claims:parts(<<"Firefly [2] is exact, CLANE [9] learns.">>, Names)),
    ?assertEqual([{<<"One is exact [3]">>, 3}, {<<", one learns [4]">>, 4}], rse_claims:parts(<<"One is exact [3], one learns [4].">>, Names)).

tidy_test() ->
    ?assertEqual(<<"It ran on Loihi 2; so did that.">>, rse_claims:tidy(<<"It ran on Loihi 2 (e.g.,,,); so did that (SOFTWARE FOUND: [28] was measured (Oheo Gulch) there).">>)),
    ?assertEqual(<<"On FPGA (e.g., Firefly).">>, rse_claims:tidy(<<"On FPGA (e.g., Firefly).">>)),
    ?assertEqual(<<"It reads 40 in full.">>, rse_claims:read_in_full(<<"It reads 4 in full.">>, 40)),
    ?assertEqual(<<"[2] measures, but [1], [5], [6] report only simulated or estimated energy.">>,
                 rse_claims:estimated(<<"[2] measures, but [1], [5], [28], [6] report only simulated or estimated energy.">>, [1, 5, 6])),
    ?assertEqual([<<"4.21">>], rse_study:figures_of(<<"<tex-math>4.21</tex-math> <graphic href=\"li-ieq3-3672901.gif\"/>">>)),
    ?assertMatch([_], rse_claims:admits(<<"It is fast. Running it on Loihi 2 is not competitive\nwith GPU systems for offline use. It is 1.5 times faster.">>)),
    %% power out of the design tool's report was not measured
    R = [#{<<"kind">> => <<"energy">>, <<"how">> => <<"measured">>}],
    ?assertMatch([#{<<"how">> := <<"from synthesis">>}], rse_evidence:from_reports(R, <<"Power consumption estimates are then obtained from the Vivado's implementation reports.">>)),
    %% a range with a dash that is not ASCII is a value too
    Our = <<"our initial 1\x{2013}2B parameter models ran on the board here"/utf8>>,
    ?assertMatch([_], rse_evidence:check([#{<<"kind">> => <<"other">>, <<"what">> => <<"size">>, <<"value">> => <<"1\x{2013}2B"/utf8>>, <<"quote">> => Our}], Our)),
    ?assertEqual(R, rse_evidence:from_reports(R, <<"Power was measured on the board. Built with Vivado 2025.2.">>)).

dataset_size_test() ->
    Rs = [#{<<"value">> => <<"80.44">>, <<"size">> => <<"26.58M">>, <<"how">> => <<"measured">>}],
    ?assertNot(rse_evidence:mixed(<<"It reaches 80.44% on ImageNet-1K [15].">>, Rs)),
    ?assert(rse_evidence:mixed(<<"The 1.5M model reaches 80.44% on ImageNet-1K [15].">>, Rs)).

%% a table that calls the paper's method by its network
by_device_test() ->
    Row = fun(N, O, V, H) -> #{<<"name">> => N, <<"own">> => O, <<"value">> => V, <<"hardware">> => H} end,
    [#{<<"rows">> := Rs}] = rse_rivals:check([#{<<"kind">> => <<"energy">>, <<"quantity">> => <<"energy">>, <<"unit">> => <<"mJ">>, <<"better">> => <<"lower">>, <<"power">> => <<"total">>, <<"how">> => <<"measured">>,
        <<"rows">> => [Row(<<"CLANE (Loihi 2)">>, true, <<"3.78">>, <<"Loihi 2">>), Row(<<"2D CNN + GRU (Orin)">>, false, <<"427">>, <<"Orin Nano">>), Row(<<"3D CNN (Orin)">>, false, <<"2.0">>, <<"Orin Nano">>)]}],
        <<"CLANE is new. Orin Nano 2D CNN + GRU 73.0 80 427 34.2 Orin Nano 3D CNN 74.9 9.0 2.0 0.018 Loihi 2 Spiking 2D CNN 70.4 4.79 3.78 0.018">>),
    ?assertEqual([<<"3.78">>, <<"427">>, <<"2.0">>], [V || #{<<"value">> := V} <- Rs]).

numbered_test() ->
    Ps = [{7, <<"Learning on chips">>, <<"a text">>}, {8, <<"CLANE: Continual Learning">>, <<"CLANE is ...">>}, {9, <<"A survey">>, <<"it speaks of CLANE">>}],
    ?assertEqual(<<"CLANE [8] and CLANE [8]; CLANE [9]; others [7].">>, rse_study:numbered(<<"CLANE [7] and CLANE [8]; CLANE [9]; others [7].">>, Ps)),
    ?assertEqual([<<"28">>], rse_study:figures_of(<<"28 times less, https://doi.org/10.1145/3672901.55 and doi:10.1145/3672901">>)).

%% what a second outside review found: words on something else taken for the learning rule
traits_of_the_field_test() ->
    Learnt = fun(Q) -> #{<<"learning">> := L} = rse_traits:check(#{<<"learning">> => [#{<<"rule">> => <<"surrogate">>, <<"quote">> => Q}]}, Q), length(L) end,
    [?assertEqual({0, Q}, {Learnt(Q), Q}) || Q <- [
        <<"The search treats predicted performance and estimated novelty as two objectives, using surrogate predictions to select candidates for expensive training">>,
        <<"With surrogate gradient methods like spatio-temporal backpropagation (STBP), SNNs have shown notable performance in learning complex patterns.">>,
        <<"the introduction of surrogate gradient methods has made the training of large-scale SNN models feasible">>]],
    [?assertEqual({1, Q}, {Learnt(Q), Q}) || Q <- [
        <<"Gradients are propagated through (5) with an arctangent surrogate of width 2.">>,
        <<"Its learned layers remain spike-mediated through surrogate-trained i-LIF neurons and discrete bounded outputs.">>,
        <<"we use a surrogate derivative approach where the change in spike time is approximated as a constant">>,
        <<"To handle non-differentiable functions during backpropagation, we use the straight-through estimator (STE) as a surrogate function for the gradient.">>,
        <<"With surrogate gradients, which have shown good results, we train our network end to end.">>]].

%% the number that a paper gives another in its own list is not that paper's number in ours
uncited_baseline_test() ->
    Q = <<"REACT needs 2.8 mJ where Garl-TTC [25] needs 197 mJ on EvTTC">>,
    [R] = rse_evidence:check([#{<<"kind">> => <<"energy">>, <<"what">> => <<"energy">>, <<"value">> => <<"2.8">>, <<"unit">> => <<"mJ">>, <<"of">> => <<"REACT">>, <<"how">> => <<"estimated">>,
                                <<"against">> => <<"Garl-TTC [25]">>, <<"against_value">> => <<"197">>, <<"quote">> => Q}], Q),
    ?assertMatch(#{<<"against">> := <<"Garl-TTC">>, <<"against_value">> := <<"197">>}, R).

%% a page has the numbers with spaces, "SA-PINN [ 27 ]", and so a study called [27] what was its [59]
uncited_spaces_test() ->
    ?assertEqual(<<"SA-PINN and Wang; on [0, 6] and x[i].">>, rse_text:uncited(<<"SA-PINN [ 27 ] and Wang [ 3 , 41 ]; on [0, 6] and x[i].">>)).

%% 5.3e-04 was read as 5.3, and lost against 0.81
exponents_test() ->
    [?assertEqual({V, true}, {V, abs(rse_rivals:number(V) - X) < 1.0e-9 * X}) || {V, X} <- [
        {<<"5.3e-04">>, 5.3e-4}, {<<"1.79E-01">>, 0.179}, {<<"2.1e−2 ± 1.21e−2"/utf8>>, 0.021}, {<<"1.76 \\times 10^{-3}">>, 1.76e-3}, {<<"3×10⁻⁴"/utf8>>, 3.0e-4}, {<<"10^{-5}">>, 1.0e-5},
        {<<"~10⁻²"/utf8>>, 0.01}, {<<"2x10^5">>, 2.0e5}, {<<"1,047">>, 1047}, {<<"8 x">>, 8}, {<<"3.5 times">>, 3.5}, {<<"44.8">>, 44.8}, {<<"0.0295±0.0070"/utf8>>, 0.0295}, {<<"4 edges">>, 4}]],
    ?assertEqual(none, rse_rivals:number(<<"none">>)),
    G = #{<<"better">> => <<"lower">>, <<"rows">> => [#{<<"name">> => N, <<"own">> => O, <<"value">> => V} || {N, O, V} <- [{<<"W-PINN">>, true, <<"5.3e-04">>}, {<<"PIRBN">>, false, <<"0.81">>}, {<<"PINN">>, false, <<"9e-1">>}]]},
    {_, #{<<"name">> := <<"PIRBN">>}, X} = rse_rivals:strongest(G), ?assert(X > 1000).

%% "216 against 1,047 s" is not 216 against 1
thousands_test() ->
    G = #{<<"kind">> => <<"time">>, <<"quantity">> => <<"execution time">>, <<"unit">> => <<"s">>, <<"better">> => <<"lower">>,
          <<"rows">> => [#{<<"name">> => <<"SPINN">>, <<"own">> => true, <<"value">> => <<"216">>}, #{<<"name">> => <<"PINN">>, <<"own">> => false, <<"value">> => <<"1047">>}]},
    ?assertEqual([], rse_claims:pairs(<<"It ran faster than a PINN, 216 against 1,047 s [1].">>, [G], [])),
    ?assertMatch([<<"900 is not a figure of PINN", _/binary>>], rse_claims:pairs(<<"It ran faster than a PINN, 216 against 900 s [1].">>, [G], [])).

%% papers read that the analysis is silent on are taken up, or named
whole_test() ->
    Es = [#{n => N, read => N < 4} || N <- lists:seq(1, 4)], Me = self(),
    Ask = fun(Left, _) -> Me ! [N || #{n := N} <- Left], {<<"## Rest\nThree finds no gain [3].">>, 2} end,
    ?assertEqual({<<"## A\nOne wins [1].\n\n## What else the papers show\nThree finds no gain [3].">>, 2}, rse_study:whole(Ask, Es, <<"## A\nOne wins [1].">>, <<"- Two [2, 1]">>)),
    ?assertEqual([3], receive X -> X after 0 -> none end),
    ?assertEqual({<<"All [1, 2, 3]">>, 0}, rse_study:whole(Ask, Es, <<"All [1, 2, 3]">>, <<>>)),
    ?assertEqual({<<"One [1]">>, 1}, rse_study:whole(fun(_, _) -> {<<>>, 1} end, Es, <<"One [1]">>, <<>>)),
    %% what argues with the analysis goes, and the papers lost with it are asked for once more, alone
    Argue = fun([#{n := 2}, _], _) -> {<<"The analysis omits much. Two finds no gain [2], a limit the analysis overlooks. The analysis ignores that three fails [3].">>, 0};
               ([#{n := 3}], _) -> {<<"Three fails [3].">>, 0} end,
    ?assertEqual({<<"One [1]\n\n## What else the papers show\nTwo finds no gain [2].\n\nThree fails [3].">>, 3}, rse_study:whole(Argue, Es, <<"One [1]">>, <<>>)).

argues_test() ->
    [?assert(rse_whole:argues(S)) || S <- [<<"The analysis omits several key findings."/utf8>>, <<"This contradicts the analysis\x{2019}s implication that all is well."/utf8>>,
        <<"Other papers address domains not covered in the analysis.">>, <<"It fails [2]\x{2014}yet the analysis does not mention it at all."/utf8>>]],
    [?assertNot(rse_whole:argues(S)) || S <- [<<"The analysis draws on 60 papers read in full.">>, <<"The analysis uses 720 outcome series from 55 studies [3].">>,
        <<"It then extends the analysis to physics-informed settings [4].">>, <<"so the analysis below quantifies only the spike-related component">>, <<"The paper's error analysis does not cover long runs [2].">>]],
    U = fun(S) -> element(1, rse_whole:unargued(S)) end,
    ?assertEqual(<<"[55] verifies the kernel in part."/utf8>>, U(<<"[55] verifies the kernel in part\x{2014}yet the analysis does not mention it."/utf8>>)),
    %% no half sentence, and no paper lost unseen
    ?assertEqual(<<>>, U(<<"While [5] gains much, the analysis claims it does not.">>)),
    ?assertEqual(<<>>, U(<<"[5] gains much, which the analysis ignores, as it does [6].">>)).

%% the same said again in other words
alike_test() ->
    A = <<"- Papers that use branch-and-bound for neural network verification (e.g., DEEPSPLIT [39], GenBaB [50]) agree that refined branching heuristics improve coverage over baseline propagation methods.">>,
    B = <<"- Papers that use branch-and-bound for network verification (e.g., DEEPSPLIT, GenBaB [39, 50]) agree that refined branching heuristics improve coverage over baseline methods.">>,
    C = <<"- Papers that use reinforcement learning for theorem proving in Lean (e.g., STP [23]) agree that feedback from the proof assistant improves sample efficiency over models that are only fine-tuned.">>,
    ?assertEqual([{{x, A}, {z, B}}], rse_whole:alike([{x, A}, {y, C}, {z, B}])),
    ?assertEqual({<<"## H\n", A/binary, "\n", C/binary>>, 1}, rse_whole:once(<<"## H\n", A/binary, "\n", C/binary, "\n", B/binary>>)).

%% the first of the three parts was taken for a title, and so always written twice
headed_parts_test() ->
    ?assertEqual(#{<<"where the papers agree">> => <<"- Yes [1].">>, <<"open questions">> => <<"- Which [2]?">>}, rse_study:headed_parts(<<"## Where the papers agree  \n- Yes [1].\n\n## Open questions\n- Which [2]?">>)).

%% a title, abstract and conclusion that speak of one theme of three
covering_test() ->
    Names = [<<"Automated Proof Search with Language Models">>, <<"Verified Software">>, <<"Verification of Neural Networks">>],
    Front = #{<<"title">> => <<"Automated Proof Search with Language Models in Lean">>, <<"abstract">> => <<"Old.">>, <<"conclusion">> => <<"Ends.">>, <<"keywords">> => <<"a">>},
    ?assertEqual([hd(Names)], rse_whole:narrow(maps:get(<<"title">>, Front), Names)),
    ?assertEqual([], rse_whole:narrow(maps:get(<<"title">>, Front), [hd(Names)])),
    ?assertEqual([], rse_whole:narrow(<<"What Is Proved and What Is Trusted: Formal Verification with Machine Learning">>, Names)),
    New = Front#{<<"title">> := <<"Proofs">>, <<"abstract">> := <<"New.">>, <<"conclusion">> := <<"Not asked for.">>}, Me = self(),
    Again = fun(W) -> Me ! iolist_to_binary(W), {New, 1} end,
    ?assertEqual({Front#{<<"title">> := <<"Proofs">>, <<"abstract">> := <<"New.">>}, 1}, rse_study:covering(Again, fun(_) -> #{<<"abstract">> => [2, 3, 9, <<"x">>], <<"conclusion">> => []} end, Names, Front)),
    ?assertMatch({_, _}, binary:match(receive X -> X after 0 -> <<>> end, <<"abstract said nothing of: Verified Software; Verification of Neural Networks">>)),
    %% nothing amiss, no answer, or one theme only: as it was
    Good = Front#{<<"title">> := <<"Proofs">>},
    ?assertEqual({Good, 0}, rse_study:covering(Again, fun(_) -> #{} end, Names, Good)),
    ?assertEqual({Front, 0}, rse_study:covering(Again, fun(_) -> #{<<"abstract">> => [1]} end, [hd(Names)], Front)),
    ?assertEqual({Front, 0}, rse_study:covering(fun(_) -> {#{}, 0} end, fun(_) -> #{} end, Names, Front)),
    %% and the last check says so
    Md = fun(T) -> iolist_to_binary(["# ", T, "\n\n## Abstract\n\nSo.\n\n## 1. Analysis\n\n", [["### ", N, "\n\nSo.\n\n"] || N <- Names], "## 2. Gaps\n\nThis is a gap the analysis overlooks.\n"]) end,
    ?assertEqual([<<"Title: it is the name of one of the 3 themes only, \"Automated Proof Search with Language Models\"">>, <<"2. Gaps: this argues with the report instead of telling of the papers: \"This is a gap the analysis overlooks.\"">>],
                 lists:sort(fun(A, _) -> binary:match(A, <<"Title">>) =/= nomatch end, rse_final:check(Md(maps:get(<<"title">>, Front)), []))),
    ?assertMatch([<<"2. Gaps", _/binary>>], rse_final:check(Md(<<"Proofs">>), [])).

flow_test() ->
    P = fun(F) -> #{type => paper, fields => F} end,
    Ps = [(P(#{<<"given">> => true, <<"on_topic">> => true}))#{study => #{}}, P(#{<<"on_topic">> => true}), P(#{<<"on_topic">> => true}), P(#{})],
    ?assertEqual([<<"10">>, <<"1">>, <<"8">>, <<"1">>, <<"6">>, <<"4">>, <<"1">>, <<"2">>, <<"3">>], [N || [_, N] <- rse_study:flow(10, Ps, 3)]),
    %% found = chosen + graded + matched by words; and found = left out + kept
    ?assertEqual(7, length(rse_study:flow(10, [P(#{<<"on_topic">> => true})], 1))).

%% how a paper is trained and what it ran on, as an outside review found them wrong
traits_test() ->
    Text = <<"The network introduces a novel spike-time-driven backpropagation mechanism that needs no floating point. It was implemented on a Xilinx Artix-7 FPGA at 100 MHz. "
             "The on-device execution on the STM32F303CC is the object of a later study and not claimed here.">>,
    T = rse_traits:check(#{<<"learning">> => [#{<<"rule">> => <<"spike-time">>, <<"quote">> => <<"introduces a novel spike-time-driven backpropagation mechanism">>},
                                              #{<<"rule">> => <<"surrogate">>, <<"quote">> => <<"introduces a novel spike-time-driven backpropagation mechanism">>},
                                              #{<<"rule">> => <<"local">>, <<"quote">> => <<"it learns with STDP on the chip">>}],
                           <<"ran_on">> => [#{<<"level">> => <<"fpga">>, <<"device">> => <<"Xilinx Artix-7">>, <<"quote">> => <<"It was implemented on a Xilinx Artix-7 FPGA">>},
                                            #{<<"level">> => <<"device">>, <<"device">> => <<"STM32F303CC">>, <<"quote">> => <<"object of a later study and not claimed here">>},
                                            #{<<"level">> => <<"planned">>, <<"device">> => <<"STM32F303CC">>, <<"quote">> => <<"object of a later study and not claimed here">>}]}, Text),
    ?assertMatch(#{<<"learning">> := [#{<<"rule">> := <<"spike-time">>}], <<"ran_on">> := [#{<<"level">> := <<"fpga">>}, #{<<"level">> := <<"planned">>}]}, T),
    Q = fun(L, H) -> #{<<"learning">> => [#{<<"rule">> => R, <<"quote">> => <<"so">>} || R <- L], <<"ran_on">> => [#{<<"level">> => V, <<"device">> => D, <<"quote">> => <<"so">>} || {V, D} <- H]} end,
    Of = [{1, Q([<<"surrogate">>], [])}, {3, Q([<<"adjoint">>], [{<<"simulated">>, <<>>}])}, {4, Q([<<"straight-through">>], [{<<"chip">>, <<"Loihi 2">>}])},
          {14, Q([<<"gradient-free">>], [])}, {17, T}, {28, Q([], [{<<"chip">>, <<"Loihi 2">>}])}],
    W = fun(S) -> [hd(binary:split(X, <<" ">>)) || X <- rse_traits:wrong(S, Of)] end,
    ?assertEqual([<<"[17]">>], W(<<"[1] relies on surrogate gradients, and [14] EGGROLL and [17] Multiplication-Free avoid gradients entirely.">>)),
    ?assertEqual([<<"[17]">>], W(<<"Surrogate gradients are used in [1] and [4]; gradient-free methods include [14] EGGROLL and [17] X (spike-time learning).">>)),
    ?assertEqual([<<"[4]">>, <<"[17]">>], W(<<"[3] uses adjoint gradients without surrogates, whereas [4] and [17] avoid gradients.">>)),
    ?assertEqual([], W(<<"[3] uses adjoint-based gradients without surrogates, whereas [1] and [4] rely on surrogate gradients.">>)),
    ?assertEqual([<<"[3]">>, <<"[17]">>], W(<<"[3] relies on surrogate gradients, while [17] is simulation-only.">>)),
    ?assertEqual([<<"[3]">>], W(<<"The model runs on neuromorphic hardware [3].">>)),
    ?assertEqual([<<"[17]">>], W(<<"It was implemented on Loihi 2 [17].">>)),
    ?assertEqual([], W(<<"It was implemented on an FPGA [17] and could later be deployed on neuromorphic hardware [3].">>)),
    ?assertEqual([], W(<<"Unlike surrogate gradients, it needs no floating point [17]. It has not been deployed on hardware [3].">>)),
    ?assertEqual([<<"[28] ran on a chip: Loihi 2 too">>], rse_traits:missed(<<"Only [4] was deployed on Loihi 2 hardware.">>, Of)),
    ?assertMatch([_], rse_traits:missed(<<"Papers [1] and [3] do so, but only [4] demonstrates deployment on real neuromorphic hardware (Loihi 2).">>, Of)),
    ?assertEqual([], rse_traits:missed(<<"Only [4] and [28] were deployed on Loihi 2 hardware.">>, Of)),
    ?assertEqual([], W(<<"Surrogate-gradient-free training suits [3], with adjoint gradients.">>)),
    ?assertEqual([], W(<<"Its deployment is verified on real hardware [17], while the other is an estimate and no hardware run is reported.">>)),
    ?assertEqual([], rse_traits:missed(<<"[14] is simulation-only and [17] was implemented on hardware.">>, Of)),
    ?assertEqual([], W(<<"It is used in [1] IFICON (GPU simulation), [17] X (with a test on an FPGA), and [3] Y (GPU simulation).">>)),
    %% a GPU is no chip, a design no run, and work on a GPU no statement about hardware
    G = <<"Both models are trained on hundreds of MetaX C550 GPUs here. For validation the RTL development of the core on the ZCU104 board was done. All experiments are run on one large GPU server.">>,
    ?assertMatch(#{<<"ran_on">> := [#{<<"level">> := <<"synthesis">>}]},
                 rse_traits:check(#{<<"ran_on">> => [#{<<"level">> => <<"chip">>, <<"device">> => <<"MetaX C550">>, <<"quote">> => <<"trained on hundreds of MetaX C550 GPUs">>},
                     #{<<"level">> => <<"fpga">>, <<"device">> => <<"ZCU104">>, <<"quote">> => <<"the RTL development of the core on the ZCU104 board">>},
                     #{<<"level">> => <<"simulated">>, <<"device">> => <<>>, <<"quote">> => <<"All experiments are run on one large GPU server">>}]}, G)),
    %% a figure is not of a device that nothing ran on
    ?assertMatch([#{<<"rows">> := [#{<<"hardware">> := <<>>}, #{<<"hardware">> := <<"Artix-7">>}]}],
                 rse_traits:real([#{<<"rows">> => [#{<<"hardware">> => <<"STM32F303CC">>}, #{<<"hardware">> => <<"Artix-7">>}]}], T)).

published_test() ->
    A = <<"On graphics processing units, it reduces memory usage by up to 61% during training through fused kernels and by 11.5 times at 14B parameters. On a chip it achieves 5 times higher generation "
          "throughput and uses 28 times less energy than Transformer baselines on edge units. These results hold.">>,
    ?assertMatch([{speed, 5.0, _}, {energy, 28.0, <<"28 times less energy than Transformer baselines on edge units">>}], [{K, float(F), W} || {K, F, W} <- rse_published:gains(A)]),
    About = fun(S) -> [{S, #{n => 4, published => [A]}}] end,
    One = <<"It needs 10\x{d7} lower energy per token [4]."/utf8>>,
    ?assertEqual(<<One/binary, " The published version of the paper reports 28 times less energy than Transformer baselines on edge units [4].\n", One/binary>>,
                 rse_published:beside(<<One/binary, "\n", One/binary>>, About, true)),
    ?assertEqual(<<"It needs 28 times less energy [4].">>, rse_published:beside(<<"It needs 28 times less energy [4].">>, About, true)),
    ?assertEqual([<<"uses 28 times less energy than Transformer baselines on edge units">>], rse_published:only_there(A, [<<"28">>])).

final_test() ->
    R = fun(T, F, S) -> maps:merge(#{type => paper, aliases => [T], sources => [], fields => F#{<<"title">> => T, <<"on_topic">> => true}}, S) end,
    Recs = [R(<<"Spikes on a chip">>, #{}, #{study => #{<<"traits">> => #{<<"learning">> => [], <<"ran_on">> => [#{<<"level">> => <<"chip">>, <<"device">> => <<"Loihi 2">>, <<"quote">> => <<"so">>}]}}}),
            R(<<"A survey of spikes">>, #{}, #{})],
    Md = fun(Body) -> iolist_to_binary(["# T\n\nWe, 2026  \n*note*\n\n## Abstract\n\nOf 2 papers found, 2 were on the topic and 1 were read in full.\n\n## 1. Analysis\n\n", Body,
                                        "\n\n## 2. Limitations\n\n- The model graded 2 records.\n\n## References\n\n[1] A. Spikes on a chip. 2026.\n\n[2] B. A survey of spikes. 2026.\n\n## Appendix\n\nAll.\n"]) end,
    ?assertEqual([], rse_final:check(Md(<<"### Hardware\n\nIt runs on Loihi 2 [1].">>), Recs)),
    %% a method with another paper's number
    Named = binary:replace(Md(<<"### Hardware\n\nSee [2] CLANE, and CLANE [1].">>), <<"[1] A. Spikes on a chip.">>, <<"[1] A. CLANE: Spikes on a chip.">>),
    ?assertEqual([<<"Hardware: CLANE is [1] in the references, not [2]">>], rse_final:check(Named, Recs)),
    ?assertMatch([<<"Hardware: this part was not written">>], rse_final:check(Md(<<"### Hardware\n\nNothing that the papers' notes bear out was left to say here.">>), Recs)),
    Long = <<"This is a sentence long enough to be noticed when it comes a second time [2].">>,
    Found = rse_final:check(Md([<<"### Hardware via\n\nIt is simulation-only [1]. As [3] says, 7 were read in full.\n\n### Empty\n\n### Twice\n\n">>, Long, "\n\n", Long]), Recs),
    [?assertMatch({X, [_ | _]}, {X, [F || F <- Found, binary:match(F, X) =/= nomatch]})
     || X <- [<<"cut short">>, <<"[1] ran on a chip">>, <<"[3] is cited">>, <<"7 read in full, where the records have 1">>, <<"Empty: nothing stands">>, <<"this stands in">>]],
    ?assertEqual(6, length(Found)),
    %% those the model graded are "judged to be on the topic", though more were kept
    [A, #{fields := F2} = B] = Recs, Less = [A, B#{fields := maps:remove(<<"on_topic">>, F2)}],
    ?assertEqual([], [P || <<"Counts: ", N, _/binary>> = P <- rse_final:check(binary:replace(Md(<<"### Hardware\n\nIt runs on Loihi 2 [1].">>), <<"2 were on the topic">>, <<"1 of them were judged to be on the topic">>), Less), N =:= $1]),
    %% most of what was read is not in the text
    Ten = [R(iolist_to_binary(["The spiking paper number ", integer_to_binary(I), " of ten"]), #{}, #{study => #{}}) || I <- lists:seq(1, 10)],
    Text = fun(S) -> iolist_to_binary(["# T\n\n## Abstract\n\nSo.\n\n## 1. Analysis\n\n### Chips\n\n", S, "\n\n## References\n\n", [["[", integer_to_binary(I), "] A. The spiking paper number ", integer_to_binary(I), " of ten. 2026.\n\n"] || I <- lists:seq(1, 10)]]) end,
    ?assertEqual([], [P || <<"Analysis: ", _/binary>> = P <- rse_final:check(Text(<<"They agree [1, 2, 3, 4, 5, 6, 7, 8].">>), Ten)]),
    ?assertEqual([<<"Analysis: 3 of the 10 papers read in full are nowhere in the text: [8], [9], [10]">>], [P || <<"Analysis: ", _/binary>> = P <- rse_final:check(Text(<<"They agree [1, 2, 3, 4, 5, 6, 7].">>), Ten)]).
