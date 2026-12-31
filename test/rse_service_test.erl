%% The whole service, on eSE, against rse_fake_net: jobs from request to report.
-module(rse_service_test).
-include_lib("eunit/include/eunit.hrl").

service_test_() ->
    {setup, fun up/0, fun down/1,
     fun({Net, _}) ->
         [{timeout, 30, {"places, a dead mirror, enrichment, robots", fun places/0}},
          {timeout, 30, {"papers from several indexes, joined", fun papers/0}},
          {timeout, 30, {"web with a model that invents", fun() -> web(Net) end}},
          {timeout, 30, {"papers off the topic", fun() -> screened(Net) end}},
          {timeout, 30, {"a study that starts from given papers", fun() -> given(Net) end}},
          {timeout, 30, {"a study, read, compared and written", fun() -> study(Net) end}},
          {timeout, 30, {"one pot of requests", fun budget/0}},
          {timeout, 30, {"limits, pause, stop", fun limits/0}},
          {timeout, 30, {"a restart goes on from the disk", fun restart/0}},
          {timeout, 30, {"monitoring: rounds, what is new, a restart", fun watch/0}},
          {timeout, 30, {"monitoring: a source that fails, a round that crashes", fun watch_failures/0}},
          {timeout, 30, {"jobs side by side", fun side_by_side/0}},
          {"private addresses", fun() -> private(Net) end},
          {timeout, 30, {"HTTP and the eagent tools", fun http/0}},
          {timeout, 60, {"accounts: links, sessions, whose is what", fun accounts/0}},
          {timeout, 30, {"the public address", fun public/0}},
          {timeout, 60, {"guessing is slowed down, an account's limits hold", fun guessing/0}}]
     end}.

up() ->
    {_, B} = Net = rse_fake_net:start(),
    Dir = filename:join("_build", "test-data-" ++ integer_to_list(erlang:unique_integer([positive]))),
    _ = file:del_dir_r(Dir),
    _ = application:load(rse),
    [application:set_env(rse, K, V) || {K, V} <- [{data_dir, Dir}, {port, free_port()}, {token, "secret"}, {step_ms, 40}, {allow_private, true},
        {host_interval_ms, 0}, {host_intervals, #{}}, {retry_base_ms, 50}, {searxng_url, B ++ "/search"},
        {overpass_urls, [B ++ "/busy", B ++ "/overpass"]}, {arxiv_url, B ++ "/arxiv"}, {openalex_url, B ++ "/openalex"}, {semanticscholar_url, B ++ "/scholar"},
        {crossref_url, B ++ "/crossref"}, {europepmc_url, B ++ "/europepmc"}, {arxiv_site, B ++ "/arxiv-site"}, {latex, none}, {llm_url, B}]],
    {ok, _} = application:ensure_all_started(rse),
    logger:set_module_level(rse_llm, error),
    %% the budget is there from the start; without an address every call fails, the no-model path
    application:set_env(rse, llm_url, undefined),
    {Net, Dir}.

free_port() -> {ok, L} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}]), {ok, P} = inet:port(L), gen_tcp:close(L), P.

down({Net, Dir}) -> application:stop(rse), rse_fake_net:stop(Net), file:del_dir_r(Dir).

run(Req) -> {ok, Id} = rse_jobs:submit(Req), {Id, wait(Id, [<<"done">>, <<"needs_review">>, <<"stopped">>, <<"failed">>])}.

wait(Id, Sts) -> wait(Id, Sts, 200).
wait(Id, _, 0) -> error({no_end, rse_jobs:get(Id)});
wait(Id, Sts, N) ->
    {ok, #{<<"status">> := St} = J} = rse_jobs:get(Id),
    case lists:member(St, Sts) of true -> J; false -> timer:sleep(40), wait(Id, Sts, N - 1) end.

file(Id, F) -> {ok, B} = file:read_file(filename:join(rse_job:dir(Id), F)), B.
has(B, S) -> ?assertNotEqual({S, nomatch}, {S, binary:match(B, S)}).

places() ->
    %% the pause a 503 asks for is the host's, and here every host is one: it is waited out
    {Id, J} = run(#{<<"topic">> => <<"hotels">>, <<"kind">> => <<"places">>, <<"area">> => <<"GR-M">>, <<"tags">> => #{<<"tourism">> => <<"hotel">>}}),
    ?assertMatch(#{<<"status">> := <<"done">>, <<"records">> := 3}, J),
    Rs = json:decode(file(Id, "records.json")),
    [A] = [R || #{<<"fields">> := #{<<"name">> := <<"Hotel Alpha">>}} = R <- Rs],
    %% two map objects and the site's contact page, one record; the phone it had is kept
    ?assertMatch(#{<<"fields">> := #{<<"email">> := <<"info@alpha.gr">>, <<"phone">> := <<"+30 281 0000001">>}, <<"sources">> := [_, _, _]}, A),
    ?assertEqual(0, rse_fake_net:asked("/private/beta")),
    R = file(Id, "report.md"),
    [has(R, S) || S <- [<<"OpenStreetMap contributors">>, <<"robots_disallow">>, <<"No summary was written">>, <<"info@alpha.gr">>]],
    timer:sleep(150),                            %% the next step takes the units out of eSE
    ?assertEqual(0, ese:count()).

papers() ->
    {Id, J} = run(#{<<"topic">> => <<"papers on brain-inspired learning">>}),
    ?assertMatch(#{<<"records">> := 2}, J),
    [#{<<"fields">> := F, <<"sources">> := Ss}, _] = json:decode(file(Id, "records.json")),   %% by match, adequacy, date
    ?assertMatch(#{<<"title">> := <<"Brain-inspired learning in spiking networks 1">>,
                   <<"arxiv_id">> := <<"2612.00001">>, <<"abstract">> := <<"A & B">>}, F),
    %% arXiv and Crossref give it each a DOI of their own: the first to answer is kept
    ?assert(lists:member(maps:get(<<"doi">>, F), [<<"10.1/a">>, <<"10.5/pub">>])),
    ?assertEqual(2, length(Ss)),
    has(file(Id, "report.md"), <<"http 403 ×1"/utf8>>).

web({_, B}) ->
    application:set_env(rse, llm_url, B),
    {Id, J} = run(#{<<"topic">> => <<"Fairs for widgets">>, <<"deny">> => [<<"denied.example">>], <<"max_records">> => 50}),
    application:set_env(rse, llm_url, undefined),
    ?assertMatch(#{<<"status">> := <<"done">>, <<"records">> := 1}, J),
    [#{<<"fields">> := F}] = json:decode(file(Id, "records.json")),
    {ok, #{<<"plan">> := Plan}} = rse_job:read(Id),
    ?assertMatch(#{<<"fields">> := [_, _, _]}, Plan),
    ?assertMatch(#{<<"match">> := 100, <<"adequacy">> := 53, <<"on_topic">> := true}, F),       %% two of its three fields
    ?assertEqual(#{<<"name">> => <<"Widget Fair">>, <<"city">> => <<"Sofia">>, <<"email">> => <<"fair@widgets.bg">>, <<"summary">> => <<"A fair.">>}, maps:without([<<"match">>, <<"adequacy">>, <<"on_topic">>], F)),
    R = file(Id, "report.md"),
    has(R, <<"stands out [1]">>), has(R, <<"1 citations of records that do not exist">>),
    ?assertMatch(#{<<"kind">> := <<"web">>, <<"max_records">> := 50}, Plan).

screened({_, B}) ->
    application:set_env(rse, llm_url, B),
    {Id, _} = run(#{<<"topic">> => <<"h">>, <<"kind">> => <<"papers">>, <<"sources">> => [<<"arxiv">>], <<"queries">> => [<<"brain">>]}),
    application:set_env(rse, llm_url, undefined),
    ?assertMatch([#{<<"fields">> := #{<<"on_topic">> := true}}, #{<<"fields">> := #{<<"on_topic">> := false}}], json:decode(file(Id, "records.json"))),
    has(file(Id, "report.md"), <<"found 1 off the topic">>).

study({_, B}) ->
    application:set_env(rse, llm_url, B),
    application:set_env(rse, lean_url, B ++ "/lean"),
    {Id, J} = run(#{<<"topic">> => <<"learning in spiking networks">>, <<"level">> => <<"study">>, <<"sources">> => [<<"arxiv">>], <<"queries">> => [<<"brain">>],
                    <<"read">> => 5, <<"instructions">> => <<"energy">>, <<"own">> => [#{<<"title">> => <<"Our spikes">>, <<"text">> => <<"We reach 85.2 percent.">>}]}),
    application:set_env(rse, llm_url, undefined),
    ?assertMatch(#{<<"status">> := <<"done">>, <<"level">> := <<"study">>}, J),
    %% the one off the topic is not read; the other from its second address, the first has nothing
    ?assertEqual([1, 1, 0], [rse_fake_net:asked("/arxiv-site/" ++ X) || X <- ["html/2612.00001", "pdf/2612.00001", "html/2612.00002"]]),
    [#{<<"study">> := S} | _] = json:decode(file(Id, "records.json")),
    ?assertMatch(#{<<"approach">> := <<"A spiking network.">>, <<"findings">> := [#{<<"statement">> := <<"It reaches 91.5 percent.">>}], <<"dropped">> := 2}, S),
    R = file(Id, "report.md"),
    [has(R, X) || X <- [<<"# Spikes that learn">>, <<"One network reaches 91.5 percent [1].">>, <<"85.2 percent">>, <<"not borne out">>, <<"Read in full">>, <<"Our own work">>,
                        <<"Local rules may pay off [1]">>, <<"It may grow [1]">>, <<"A small spiking classifier.">>, <<"It was tested on Foo [1].">>, <<"the site refused or has no such page (">>]],
    [?assertEqual({X, nomatch}, {X, binary:match(R, X)}) || X <- [<<"88.8">>, <<"[1, 9]">>, <<"5000 samples">>, <<"alive">>, <<"77.7">>, <<"silicon">>, <<"It flies">>, <<"perpetual">>, <<"Burrows">>, <<"<<">>]],
    application:unset_env(rse, lean_url),
    %% a figure keeps the size it was obtained with; what only the published version says is told; ours is an appendix
    ?assertMatch([#{<<"value">> := <<"70.8">>, <<"size">> := <<"370M">>, <<"how">> := <<"measured">>}], maps:get(<<"results">>, S)),
    has(R, <<"The one of 370M parameters needs 70.8 mJ [1].">>), ?assertEqual(nomatch, binary:match(R, <<"A model of 2.7B">>)),
    has(R, <<"| energy per token: 70.8 mJ | 370M | measured, Loihi 2 |">>), has(R, <<"| arXiv:2612.00001 | doi:10.5/pub | It takes 28 times less energy |">>),
    has(R, <<"| [1] | local plasticity | a chip: Loihi 2 |">>),
    has(R, <<"## Appendix A. Comparison with our own results">>), has(R, <<"Of 1 papers the full text was fetched">>),
    ?assertMatch(#{<<"fields">> := #{<<"excluded">> := <<"about cooking">>}}, lists:last(json:decode(file(Id, "records.json")))),
    %% the tenth is certified to differ; an identity Lean refused, or proved from another axiom, is not called proved
    has(R, <<"3 calculations and identities">>), has(R, <<"0 hold, 0 hold within the rounding of those numbers, 1 differ, 2 could not be settled. Lean 4 certified 1 of them">>),
    has(R, <<"**differs**, certified by Lean; the printed numbers give 123.4">>), ?assertEqual(nomatch, binary:match(R, <<"made up">>)),
    has(file(Id, "paper/checks.lean"), <<"theorem check_1 : ¬ (|"/utf8>>), has(file(Id, "paper/checks.lean"), <<"-- not certified: check_2 : ∀"/utf8>>),
    %% how it was done: every request and every question to the model, with its answer
    H = [json:decode(L) || L <- binary:split(file(Id, "history.jsonl"), <<"\n">>, [global]), L =/= <<>>],
    ?assertEqual([<<"planning">>, <<"collecting">>, <<"ranking">>, <<"following">>, <<"reading">>], lists:sublist(lists:uniq([X || #{<<"event">> := <<"status">>, <<"status">> := X} <- H]), 5)),
    %% what the best paper cites was found, though no search had it
    ?assertMatch([#{<<"cited_in">> := [<<"arxiv:2612.00001">>]}], [X || #{<<"fields">> := #{<<"title">> := <<"The work this field", _/binary>>}} = X <- json:decode(file(Id, "records.json"))]),
    has(R, <<"The references of 1 of the best papers were looked up">>),
    ?assertMatch([_ | _], [1 || #{<<"event">> := <<"request">>, <<"outcome">> := <<"failed">>, <<"why">> := <<"http 404">>, <<"source">> := <<"fulltext">>} <- H]),
    [G | _] = [F || #{<<"event">> := <<"model">>, <<"step">> := <<"grade/1">>, <<"file">> := F} <- H],
    ?assertMatch(#{<<"prompt">> := <<"The request: learning", _/binary>>, <<"answer">> := <<"{\"grades\"", _/binary>>}, json:decode(zlib:gunzip(file(Id, G)))),
    [has(file(Id, "history.md"), X) || X <- [<<"| reading |">>, <<"| arxiv | 1 | 1 | 2 |">>, <<"| read | 1 | 0 |">>, <<"- http 404: ">>, <<"| done |">>]],
    %% the paper's method beside the strongest other, from its own text; a win over the one that lost is all that may be said
    has(R, <<"| [1] | energy per token, mJ (Foo) | measured, total power | One network: 70.8 (Loihi 2) | Qwen: 720 (Jetson) | its own, 10.2 times |">>),
    ?assertEqual(nomatch, binary:match(R, <<"Qwen (70.8 mJ)">>)),
    again(Id, B, R),
    T = file(Id, "paper/paper.tex"),
    [has(T, X) || X <- [<<"\\subsection{Learning\\_rules \\& energy}">>, <<"\\cite{p1}">>, <<"\\bibitem{p2}">>, <<"\\end{document}">>]].

%% written again: nothing is fetched, no paper read; tables that an older report lacked are taken from the text kept
again(Id, B, R) ->
    Dir = rse_job:dir(Id),
    Log = json:decode(file(Id, "records.json")),
    ok = file:write_file(filename:join(Dir, "records.json"), json:encode([case X of #{<<"study">> := S} -> X#{<<"study">> := maps:remove(<<"rivals">>, S)}; _ -> X end || X <- Log])),
    Old = file(Id, "records.log"),
    ok = file:write_file(filename:join(Dir, "records.log"), binary:replace(Old, <<"\"rivals\"">>, <<"\"rivals_not_kept\"">>, [global])),
    Asked = [rse_fake_net:asked(X) || X <- ["/arxiv", "/arxiv-site/html/2612.00001", "/arxiv-site/pdf/2612.00001"]],
    application:set_env(rse, llm_url, B),
    application:set_env(rse, lean_url, B ++ "/lean"),
    ?assertEqual({error, not_found}, rse_jobs:order(<<"r20260101-00000000">>, rewrite)),
    ok = rse_jobs:order(Id, rewrite),
    ?assertEqual({error, not_now}, rse_jobs:order(Id, rewrite)),
    #{<<"status">> := <<"done">>, <<"units">> := [_ | _], <<"records">> := 3} = wait(Id, [<<"done">>, <<"stopped">>, <<"failed">>]),
    application:set_env(rse, llm_url, undefined), application:unset_env(rse, lean_url),
    ?assertEqual(Asked, [rse_fake_net:asked(X) || X <- ["/arxiv", "/arxiv-site/html/2612.00001", "/arxiv-site/pdf/2612.00001"]]),
    ?assertEqual(R, file(Id, "earlier/1/report.md")),
    ?assertEqual(R, file(Id, "report.md")),
    {ok, J} = rse_job:read(Id), ?assertNot(is_map_key(<<"rewrite">>, J)),
    %% put right (or wrong) by hand, it is checked again as it is; what does not pass is not called done
    File = filename:join(Dir, "report.md"),
    Check = fun(Text) -> ok = file:write_file(File, Text), ok = rse_jobs:order(Id, check), wait(Id, [<<"done">>, <<"needs_review">>, <<"failed">>]) end,
    Bad = binary:replace(R, <<"It may grow [1]">>, <<"It avoids gradients [1]. Its text cites [77]. It ran in simulation only [1]">>),
    #{<<"status">> := <<"needs_review">>, <<"review">> := Found} = Check(Bad),
    ?assert(lists:any(fun(X) -> binary:match(X, <<"[77] is cited and not in the list">>) =/= nomatch end, Found)),
    ?assert(lists:any(fun(X) -> binary:match(X, <<"[1] ran on a chip: Loihi 2">>) =/= nomatch end, Found)),
    ?assertEqual(Bad, file(Id, "report.md")),
    #{<<"status">> := <<"done">>, <<"review">> := []} = Check(R).

%% given papers are kept whatever their date, count as on the topic, and lead to others of the period
given({_, _}) ->
    {Id, _} = run(#{<<"topic">> => <<"cooking">>, <<"level">> => <<"study">>, <<"sources">> => [<<"europepmc">>], <<"queries">> => [<<"soup">>], <<"from">> => <<"2026-01-01">>,
                    <<"start_from">> => [<<"https://arxiv.org/abs/2612.36394">>, <<"https://www.nature.com/articles/s1-2-3">>, <<"2612.99999">>]}),
    Recs = json:decode(file(Id, "records.json")),
    ?assertEqual([{<<"A given paper of Nature, long enough">>, true}, {<<"A reference inside the period asked">>, false}, {<<"Firefly without multipliers, a paper given">>, true}],
                 lists:sort([{T, maps:get(<<"given">>, F, false)} || #{<<"fields">> := #{<<"title">> := T} = F} <- Recs])),
    [?assertMatch(#{<<"match">> := 100, <<"on_topic">> := true}, F) || #{<<"fields">> := #{<<"given">> := true} = F} <- Recs],
    R = file(Id, "report.md"),
    has(R, <<"starts from 3 papers that its owner chose, 2 of which were found">>), has(R, <<"no index asked had: 2612.99999">>).

%% never more requests than given, though many units draw at once
budget() ->
    Before = ets:info(rse_fake, size),
    {Id, J} = run(#{<<"topic">> => <<"h">>, <<"kind">> => <<"web">>, <<"fields">> => [<<"x">>], <<"pages">> => 5, <<"max_requests">> => 7,
                    <<"queries">> => [integer_to_binary(I) || I <- lists:seq(1, 6)]}),
    ?assertMatch(#{<<"requests">> := 7}, J),
    %% robots.txt is the one thing asked beside them
    ?assert(ets:info(rse_fake, size) - Before =< 8),
    has(file(Id, "report.md"), <<"more requests were known of and not made">>).

limits() ->
    {Hid, _} = run(#{<<"topic">> => <<"h">>, <<"kind">> => <<"places">>, <<"area">> => <<"GR">>, <<"tags">> => #{<<"tourism">> => <<"hotel">>},
                     <<"max_records">> => 2, <<"enrich">> => false}),
    has(file(Hid, "report.md"), <<"limit of 2 records; there may be more">>),
    {ok, #{<<"units">> := [#{<<"records">> := 2}]}} = rse_jobs:get(Hid),
    {_, J} = run(#{<<"topic">> => <<"h">>, <<"kind">> => <<"papers">>, <<"sources">> => [<<"arxiv">>], <<"queries">> => [<<"brain">>], <<"max_records">> => 1}),
    ?assertMatch(#{<<"records">> := 1, <<"status">> := <<"done">>}, J),
    application:set_env(rse, host_interval_ms, 1500),
    {ok, Id} = rse_jobs:submit(#{<<"topic">> => <<"h">>, <<"kind">> => <<"web">>, <<"queries">> => [<<"a">>, <<"b">>], <<"fields">> => [<<"x">>], <<"pages">> => 5,
                                 %% few turns taken at the host: what is reserved stays so when the job stops, and the next test waits for it
                                 <<"parallel">> => 1}),
    _ = wait(Id, [<<"collecting">>]),
    ok = rse_jobs:order(Id, pause),
    ?assertMatch({ok, #{<<"paused">> := true}}, rse_jobs:get(Id)),
    ok = rse_jobs:order(Id, resume),
    ok = rse_jobs:order(Id, stop),
    application:set_env(rse, host_interval_ms, 0),
    ?assertMatch(#{<<"status">> := <<"stopped">>}, wait(Id, [<<"stopped">>])),
    has(file(Id, "report.md"), <<"Stopped by its owner">>),
    ?assertEqual({error, not_now}, rse_jobs:order(Id, pause)),
    ?assertEqual({error, not_found}, rse_jobs:get(<<"r20260101-00000000">>)).

restart() ->
    Id = <<"r20261225-0000beef">>,
    Dir = rse_job:dir(Id),
    ok = filelib:ensure_path(Dir),
    Req = #{<<"topic">> => <<"h">>, <<"kind">> => <<"papers">>, <<"sources">> => [<<"arxiv">>], <<"queries">> => [<<"brain">>]},
    ok = file:write_file(filename:join(Dir, "job.json"), json:encode(#{id => Id, status => collecting, topic => h, request => Req, plan => Req, created => 1, run => 1})),
    Old = rse_records:paper(<<"arxiv">>, <<"u">>, #{<<"title">> => <<"old">>, <<"arxiv_id">> => <<"2612.00001">>}),
    Other = rse_records:paper(<<"arxiv">>, <<"u">>, #{<<"title">> => <<"other">>, <<"arxiv_id">> => <<"1">>}),
    ok = file:write_file(filename:join(Dir, "records.log"), [rse_records:json(Old), "\n", rse_records:json(Other), "\n{\"type\":\"pa"]),
    ok = supervisor:terminate_child(rse_sup, rse_jobs),
    {ok, _} = supervisor:restart_child(rse_sup, rse_jobs),
    ?assertMatch(#{<<"status">> := <<"done">>, <<"records">> := 3}, wait(Id, [<<"done">>, <<"failed">>])).

jobs_again(Id, F) ->
    ok = supervisor:terminate_child(rse_sup, rse_jobs),
    {ok, J} = rse_job:read(Id),
    ok = file:write_file(filename:join(rse_job:dir(Id), "job.json"), json:encode(F(J))),
    {ok, _} = supervisor:restart_child(rse_sup, rse_jobs).

wait_round(Id, N) -> wait_round(Id, N, 200).
wait_round(Id, _, 0) -> error({no_end, rse_jobs:get(Id)});
wait_round(Id, N, K) ->
    case rse_jobs:get(Id) of
        {ok, #{<<"status">> := <<"waiting">>, <<"round">> := N, <<"round_done">> := true} = J} -> J;
        _ -> timer:sleep(40), wait_round(Id, N, K - 1)
    end.

watch() ->
    ?assertMatch({error, [_]}, rse_jobs:submit(#{<<"topic">> => <<"h">>, <<"every">> => <<"1d">>, <<"until">> => <<"2020-01-01">>})),
    {ok, Id} = rse_jobs:submit(#{<<"topic">> => <<"hotels">>, <<"kind">> => <<"places">>, <<"area">> => <<"GR-M">>, <<"tags">> => #{<<"tourism">> => <<"hotel">>},
                                 <<"every">> => <<"1d">>, <<"until">> => <<"2099-01-01">>, <<"max_records">> => 3}),
    #{<<"due">> := Due, <<"began">> := B, <<"since">> := B} = wait_round(Id, 1),
    ?assertEqual(B + 86400, Due),
    has(file(Id, "updates.md"), <<"The first collection: 3 records.">>),
    %% nothing new: nothing written to the log, and the report is left as it was
    Log = file(Id, "records.log"), Report = file(Id, "report.md"),
    ok = rse_jobs:order(Id, run),
    #{<<"last">> := #{<<"new">> := 0, <<"changed">> := 0}} = wait_round(Id, 2),
    ?assertEqual({Log, Report}, {file(Id, "records.log"), file(Id, "report.md")}),
    has(file(Id, "updates.md"), <<"0 new, 0 changed values; 3 records in all.">>),
    %% the service was down when a round was due; the first round's limit of 3 records is not the job's
    rse_fake_net:later(true),
    jobs_again(Id, fun(J) -> J#{<<"due">> => 1} end),
    #{<<"last">> := #{<<"new">> := 1, <<"changed">> := 1}, <<"records">> := 4} = wait_round(Id, 3),
    rse_fake_net:later(false),
    U = file(Id, "updates.md"),
    [has(U, X) || X <- [<<"- **new** [Delta \\| x](<">>, <<"Gamma](<">>, <<", email: gamma@hotel.gr → new@hotel.gr"/utf8>>, <<"## Round 2">>]],
    has(file(Id, "records.csv"), <<"new@hotel.gr">>), has(file(Id, "rounds/3/report.md"), <<"Delta">>),
    ?assertEqual(nomatch, binary:match(file(Id, "rounds/1/report.md"), <<"Delta">>)),
    %% paused, it is not run when due; stopped, it is over
    ok = rse_jobs:order(Id, pause),
    jobs_again(Id, fun(J) -> J#{<<"due">> => 1} end), timer:sleep(200),
    ?assertMatch({ok, #{<<"round">> := 3, <<"paused">> := true, <<"status">> := <<"waiting">>}}, rse_jobs:get(Id)),
    ok = rse_jobs:order(Id, stop),
    ?assertMatch({ok, #{<<"status">> := <<"stopped">>}}, rse_jobs:get(Id)),
    ?assertEqual({error, not_now}, rse_jobs:order(Id, run)),
    %% the last day passed: done
    jobs_again(Id, fun(#{<<"plan">> := P, <<"request">> := R} = J) -> X = #{<<"until">> => rse_text:today()},
                       J#{<<"status">> => waiting, <<"due">> => 1, <<"paused">> => false, <<"until">> => rse_text:today(), <<"plan">> => maps:merge(P, X), <<"request">> => maps:merge(R, X)} end),
    ?assertMatch(#{<<"round">> := 4}, wait(Id, [<<"done">>])).

watch_failures() ->
    Req = fun(Ss) -> #{<<"topic">> => <<"brain">>, <<"kind">> => <<"papers">>, <<"sources">> => Ss, <<"queries">> => [<<"brain">>], <<"every">> => <<"1w">>, <<"from">> => <<"2020-01-01">>} end,
    {ok, Id} = rse_jobs:submit(Req([<<"arxiv">>, <<"openalex">>])),
    %% a source failed: the next round asks from the same day again
    ?assertMatch(#{<<"since">> := null}, wait_round(Id, 1)),
    has(file(Id, "updates.md"), <<"**Incomplete:** openalex did not answer">>),
    ok = rse_jobs:order(Id, stop),
    {ok, Id2} = rse_jobs:submit(Req([<<"arxiv">>])),
    #{<<"since">> := Since} = wait_round(Id2, 1),
    ?assert(is_integer(Since)),
    %% a round cut short goes on as the same round, with what it had found still new
    New = (rse_records:paper(<<"arxiv">>, <<"http://a/9">>, #{<<"title">> => <<"Nine">>, <<"arxiv_id">> => <<"9">>}))#{round => 2},
    ok = file:write_file(filename:join(rse_job:dir(Id2), "records.log"), [rse_records:json(New), "\n"], [append]),
    jobs_again(Id2, fun(J) -> J#{<<"round">> => 2, <<"round_done">> => false, <<"finished_units">> => [], <<"due">> => 1} end),
    #{<<"last">> := #{<<"new">> := 1}} = wait_round(Id2, 2),
    has(file(Id2, "updates.md"), <<"- **new** [Nine](<http://a/9>)">>),
    %% and it asked only for what is recent
    From = binary_to_list(binary:replace(rse_watch:day(Since - 60 * 86400), <<"-">>, <<>>, [global])),
    ?assertNotEqual([], [U || {U} <- ets:tab2list(rse_fake), string:find(U, From) =/= nomatch]),
    ok = rse_jobs:order(Id2, stop).

side_by_side() ->
    Ids = [begin {ok, I} = rse_jobs:submit(#{<<"topic">> => <<"h">>, <<"kind">> => <<"papers">>, <<"sources">> => [<<"arxiv">>, <<"crossref">>], <<"queries">> => [Q]}), I end
           || Q <- [<<"brain">>, <<"learning">>, <<"spiking">>]],
    Sts = [begin {ok, #{<<"status">> := St}} = rse_jobs:get(I), St end || I <- Ids],
    ?assertEqual([], [St || St <- Sts, St =:= <<"queued">>]),
    [?assertMatch(#{<<"status">> := <<"done">>}, wait(I, [<<"done">>, <<"failed">>])) || I <- Ids].

private({_, B}) ->
    application:set_env(rse, allow_private, false),
    U = list_to_binary(B),
    ?assertEqual({error, private_address}, rse_fetch:get(<<U/binary, "/article">>, #{})),
    ?assertMatch({ok, #{status := 200}}, rse_fetch:get(<<U/binary, "/article">>, #{trusted => true})),
    ?assertEqual({error, private_address}, rse_fetch:get(<<U/binary, "/redirect-private">>, #{trusted => true})),
    application:set_env(rse, max_body, 10),
    ?assertEqual({error, body_too_large}, rse_fetch:get(<<U/binary, "/article">>, #{trusted => true})),
    application:unset_env(rse, max_body),
    application:set_env(rse, allow_private, true).

http() ->
    U = "http://127.0.0.1:" ++ integer_to_list(rse_cfg:get(port)),
    H = [{"authorization", "Bearer secret"}],
    Get = fun(Path, Hs) -> {ok, {{_, C, _}, _, B}} = httpc:request(get, {U ++ Path, Hs}, [], [{body_format, binary}]), {C, B} end,
    Post = fun(Path, B) -> {ok, {{_, C, _}, _, R}} = httpc:request(post, {U ++ Path, H, "application/json", iolist_to_binary(json:encode(B))}, [], [{body_format, binary}]), {C, json:decode(R)} end,
    ?assertMatch({401, _}, Get("/api/jobs", [])),
    ?assertMatch({401, _}, Get("/api/jobs", [{"authorization", "Bearer wrong"}])),
    ?assertMatch({200, _}, Get("/", [])),
    ?assertMatch({404, _}, Get("/api/jobs/..%2f..%2ftoken", H)),
    ?assertMatch({400, #{<<"errors">> := [_]}}, Post("/api/jobs", #{})),
    {201, #{<<"id">> := Id}} = Post("/api/jobs", #{topic => <<"h">>, kind => papers, sources => [arxiv], queries => [brain]}),
    _ = wait(Id, [<<"done">>]),
    I = binary_to_list(Id),
    {200, Csv} = Get("/api/jobs/" ++ I ++ "/records.csv", H),
    has(Csv, <<"2612.00002">>),
    {200, L} = Get("/api/jobs", H),
    ?assert(length(maps:get(<<"jobs">>, json:decode(L))) >= 1),
    ?assertMatch({409, _}, Post("/api/jobs/" ++ I ++ "/stop", #{})),
    #{tools := Ts} = eagent_ext_research:extension(),
    ?assertEqual([research_start, research_status, research_report, research_updates], [element(1, T) || T <- Ts]),
    ?assertMatch({ok, #{<<"status">> := <<"done">>}}, eagent_ext_research:tool(research_status, #{<<"id">> => Id})),
    ?assertMatch({ok, #{<<"report">> := _}}, eagent_ext_research:tool(research_report, #{<<"id">> => Id})),
    ?assertMatch({error, _}, eagent_ext_research:tool(research_report, #{<<"id">> => <<"../x">>})).

%% -- accounts ---------------------------------------------------------------------------------

%% {Code, Headers, Body}; Hs as binaries or strings
ask(M, Path, Hs, B) ->
    U = "http://127.0.0.1:" ++ integer_to_list(rse_cfg:get(port)) ++ Path,
    Req = case M of get -> {U, Hs}; post -> {U, Hs, "application/json", iolist_to_binary(json:encode(B))} end,
    {ok, {{_, C, _}, RH, R}} = httpc:request(M, Req, [{autoredirect, false}], [{body_format, binary}]),
    {C, RH, try json:decode(R) catch _:_ -> R end}.
own() -> [{"x-research", "1"}].
token() -> [{"authorization", "Bearer secret"}].
cookie_of(RH) -> [hd(string:split(V, ";")) || {"set-cookie", V} <- RH].
%% an account by its link, and the headers of its session
joined(Name, Role, Pw) ->
    {201, _, #{<<"code">> := Code}} = ask(post, "/api/users", token(), #{name => Name, role => Role}),
    {200, RH, _} = ask(post, "/api/accept", own(), #{code => Code, password => Pw}),
    [C] = cookie_of(RH),
    {Code, [{"cookie", C} | own()]}.

accounts() ->
    Pw = <<"seven green lamps">>,
    {Code, Ann} = joined(<<"ann">>, <<"user">>, Pw),
    {_, Bob} = joined(<<"bob">>, <<"user">>, <<"blue river at noon">>),
    {_, Adm} = joined(<<"chief">>, <<"admin">>, <<"old maps of Varna">>),
    %% a link works once; a weak password is refused; nobody signs up without one
    ?assertMatch({410, _, _}, ask(post, "/api/accept", own(), #{code => Code, password => Pw})),
    {201, _, #{<<"code">> := C2}} = ask(post, "/api/users", token(), #{name => <<"dan">>, role => <<"user">>}),
    [?assertMatch({400, _, _}, ask(post, "/api/accept", own(), #{code => C2, password => W})) || W <- [<<"short">>, <<"aaaaaaaaaaaaaaaa">>, <<"password123456">>, <<"my name is dan ok">>]],
    ?assertMatch({200, _, _}, ask(post, "/api/links/withdraw", Adm, #{name => <<"dan">>})),
    ?assertMatch({410, _, _}, ask(post, "/api/accept", own(), #{code => C2, password => Pw})),
    ?assertMatch({400, _, _}, ask(post, "/api/users", Adm, #{name => <<"ann">>, role => <<"admin">>})),
    ?assertMatch({200, _, #{<<"name">> := <<"ann">>, <<"role">> := <<"user">>, <<"limits">> := #{}}}, ask(get, "/api/me", Ann, none)),
    %% what is on the disk opens nothing
    {ok, Disk} = file:read_file(filename:join(rse_cfg:get(data_dir), "users.json")),
    [?assertEqual(nomatch, binary:match(Disk, X)) || X <- [Pw, Code]],
    {ok, FI} = file:read_file_info(filename:join(rse_cfg:get(data_dir), "users.json")),
    ?assertEqual(8#600, element(8, FI) band 8#777),
    %% an order by cookie comes from our own page
    Job = #{topic => <<"h">>, kind => papers, sources => [arxiv], queries => [brain]},
    ?assertMatch({403, _, _}, ask(post, "/api/jobs", [hd(Ann)], Job)),
    ?assertMatch({403, _, _}, ask(post, "/api/jobs", [{"origin", "https://evil.example"} | Ann], Job)),
    ?assertMatch({403, _, _}, ask(post, "/api/login", [], #{name => <<"ann">>, password => Pw})),
    {201, _, #{<<"id">> := Id}} = ask(post, "/api/jobs", [{"origin", "http://127.0.0.1:" ++ integer_to_list(rse_cfg:get(port))} | Ann], Job),
    _ = wait(Id, [<<"done">>]),
    P = "/api/jobs/" ++ binary_to_list(Id),
    %% another's job is not there, whatever is asked of it
    [?assertMatch({404, _, _}, ask(get, P ++ F, Bob, none)) || F <- ["", "/report.md", "/records.csv", "/records.json", "/history.md", "/updates.md", "/rounds/1/report.md"]],
    [?assertMatch({404, _, _}, ask(post, P ++ F, Bob, #{})) || F <- ["/stop", "/rewrite", "/run", "/check", "/pause"]],
    ?assertMatch({200, _, #{<<"jobs">> := []}}, ask(get, "/api/jobs", Bob, none)),
    %% the operator's own jobs, begun before there were accounts, are the administrators'
    {ok, Old} = rse_jobs:submit(#{<<"topic">> => <<"h">>, <<"kind">> => <<"papers">>, <<"sources">> => [<<"arxiv">>], <<"queries">> => [<<"brain">>]}),
    _ = wait(Old, [<<"done">>]),
    ?assertMatch({404, _, _}, ask(get, "/api/jobs/" ++ binary_to_list(Old), Ann, none)),
    {200, _, #{<<"jobs">> := [J1]}} = ask(get, "/api/jobs", Ann, none),
    ?assertMatch(#{<<"id">> := Id}, J1), ?assertNot(is_map_key(<<"owner">>, J1)),
    {200, _, #{<<"jobs">> := Js}} = ask(get, "/api/jobs", Adm, none),
    ?assertEqual([<<"ann">>], [O || #{<<"id">> := I, <<"owner">> := O} <- Js, I =:= Id]),
    ?assertEqual([null], [O || #{<<"id">> := I, <<"owner">> := O} <- Js, I =:= Old]),
    ?assertMatch({200, _, _}, ask(get, P ++ "/report.md", Ann, none)),
    ?assertMatch({200, _, _}, ask(get, P ++ "/history.md", Adm, none)),
    ?assertMatch({403, _, _}, ask(get, P ++ "/history.md", Ann, none)),
    ?assertMatch({403, _, _}, ask(get, P ++ "/history.jsonl", Ann, none)),
    %% the operator's reports are kept out of a user's study, even when asked for
    {ok, #{<<"request">> := #{<<"catalog">> := false}}} = rse_job:read(Id),
    ?assertMatch({ok, #{<<"catalog">> := false}}, rse_users:allowed(#{<<"topic">> => <<"t">>, <<"catalog">> => true})),
    %% people are the administrators' business
    [?assertMatch({404, _, _}, R) || R <- [ask(get, "/api/users", Ann, none), ask(post, "/api/users", Ann, #{name => <<"eve">>, role => <<"admin">>}), ask(post, "/api/links", Ann, #{name => <<"chief">>})]],
    {200, _, #{<<"users">> := Us}} = ask(get, "/api/users", Adm, none),
    ?assertEqual([], [K || U <- Us, K <- maps:keys(U), K =:= <<"hash">> orelse K =:= <<"salt">>]),
    [AnnId] = [I || #{<<"name">> := <<"ann">>, <<"id">> := I} <- Us],
    [AdmId] = [I || #{<<"name">> := <<"chief">>, <<"id">> := I} <- Us],
    ?assertMatch({409, _, _}, ask(post, "/api/users/" ++ binary_to_list(AdmId) ++ "/disable", Adm, #{})),
    %% a new password ends the other sessions; being shut out ends all
    {200, RH2, _} = ask(post, "/api/login", own(), #{name => <<"Ann">>, password => Pw}),
    Ann2 = [{"cookie", hd(cookie_of(RH2))} | own()],
    ?assertMatch({401, _, _}, ask(post, "/api/password", Ann2, #{old => <<"wrong">>, new => <<"nine white horses">>})),
    {200, RH3, _} = ask(post, "/api/password", Ann2, #{old => Pw, new => <<"nine white horses">>}),
    Ann3 = [{"cookie", hd(cookie_of(RH3))} | own()],
    [?assertMatch({401, _, _}, ask(get, "/api/me", A, none)) || A <- [Ann, Ann2]],
    ?assertMatch({200, _, _}, ask(get, "/api/me", Ann3, none)),
    ?assertMatch({200, _, _}, ask(post, "/api/users/" ++ binary_to_list(AnnId) ++ "/disable", Adm, #{})),
    ?assertMatch({401, _, _}, ask(get, "/api/me", Ann3, none)),
    ?assertMatch({401, _, _}, ask(post, "/api/login", own(), #{name => <<"ann">>, password => <<"nine white horses">>})),
    ?assertMatch({200, _, _}, ask(post, "/api/users/" ++ binary_to_list(AnnId) ++ "/remove", Adm, #{})),
    %% a name given again does not bring the old one's jobs
    {_, New} = joined(<<"ann">>, <<"user">>, <<"three quiet owls">>),
    ?assertMatch({200, _, #{<<"jobs">> := []}}, ask(get, "/api/jobs", New, none)),
    ?assertMatch({404, _, _}, ask(get, P, New, none)),
    %% signing out ends the session itself, not only the cookie
    {204, _, _} = ask(post, "/api/logout", Bob, #{}),
    ?assertMatch({401, _, _}, ask(get, "/api/me", Bob, none)),
    %% accounts outlive a restart of their keeper, sessions do not
    exit(whereis(rse_users), kill), timer:sleep(300),
    ?assertMatch({401, _, _}, ask(get, "/api/me", Adm, none)),
    ?assertMatch({200, _, _}, ask(post, "/api/login", own(), #{name => <<"chief">>, password => <<"old maps of Varna">>})).

public() ->
    Port = integer_to_list(rse_cfg:get(port)),
    {200, _, #{<<"token_login">> := true}} = ask(get, "/api/service", [], none),
    {200, RH0, _} = ask(post, "/api/login", own(), #{token => <<"secret">>}),
    ?assertMatch({200, _, #{<<"role">> := <<"admin">>, <<"account">> := false}}, ask(get, "/api/me", [{"cookie", hd(cookie_of(RH0))}], none)),
    application:set_env(rse, public_url, "https://research.example"),
    try
        %% by the public way the token opens nothing, by header or by form
        [begin
             ?assertMatch({401, _, _}, ask(get, "/api/jobs", token() ++ W, none)),
             ?assertMatch({400, _, _}, ask(post, "/api/login", own() ++ W, #{token => <<"secret">>})),
             ?assertMatch({200, _, #{<<"token_login">> := false}}, ask(get, "/api/service", W, none))
         end || W <- [[{"x-forwarded-for", "203.0.113.9"}], [{"host", "research.example"}]]],
        ?assertMatch({200, _, _}, ask(get, "/api/jobs", token(), none)),
        {201, _, #{<<"code">> := C}} = ask(post, "/api/users", token(), #{name => <<"pat">>, role => <<"user">>}),
        Via = [{"x-forwarded-for", "203.0.113.9"}, {"host", "research.example"}, {"origin", "https://research.example"} | own()],
        {200, RH, _} = ask(post, "/api/accept", Via, #{code => C, password => <<"seven green lamps">>}),
        [Set] = [V || {"set-cookie", V} <- RH],
        [?assertNotEqual({X, nomatch}, {X, string:find(Set, X)}) || X <- ["__Host-research=", "; Secure", "; HttpOnly", "; SameSite=Strict"]],
        ?assertMatch({200, _, #{<<"name">> := <<"pat">>}}, ask(get, "/api/me", [{"cookie", hd(cookie_of(RH))} | Via], none)),
        {200, PH, Page} = ask(get, "/", Via, none),
        [?assert(lists:keymember(K, 1, PH)) || K <- ["content-security-policy", "strict-transport-security", "x-frame-options", "x-content-type-options"]],
        ?assertEqual(nomatch, re:run(Page, "<script>|<style| style=| onclick=")),
        [?assertMatch({200, _, _}, ask(get, F, [], none)) || F <- ["/app.js", "/app.css", "/icon.svg", "/robots.txt", "/health"]],
        [?assertMatch({404, _, _}, ask(get, F, [], none)) || F <- ["/token", "/users.json", "/console.html", "/www/app.js", "/..%2fusers.json", "/app.js/..%2f..%2ftoken"]]
    after application:unset_env(rse, public_url) end,
    ?assertNotEqual("", Port).

guessing() ->
    Pw = <<"seven green lamps">>,
    From = fun(Ip) -> [{"x-forwarded-for", Ip} | own()] end,
    {_, Kim} = joined(<<"kim">>, <<"user">>, Pw),
    Try = fun(N, P, Ip) -> element(1, ask(post, "/api/login", From(Ip), #{name => N, password => P})) end,
    [?assertEqual(401, Try(<<"kim">>, <<"wrong">>, "198.51.100.1")) || _ <- lists:seq(1, 5)],
    %% then not even the right one, from there; the caller's own word on where it comes from changes nothing
    ?assertEqual(429, Try(<<"kim">>, Pw, "198.51.100.1")),
    ?assertEqual(429, Try(<<"kim">>, Pw, "8.8.8.8, 198.51.100.1")),
    ?assertEqual(200, Try(<<"kim">>, Pw, "198.51.100.2")),
    [?assertEqual(401, Try(<<"nobody", (integer_to_binary(I))/binary>>, <<"wrong">>, "198.51.100.3")) || I <- lists:seq(1, 20)],
    ?assertEqual(429, Try(<<"kim">>, Pw, "198.51.100.3")),
    %% a name that is not there answers no faster: both are hashed
    T = fun(N, Ip) -> element(1, timer:tc(fun() -> Try(N, <<"wrong">>, Ip) end)) end,
    {A, B} = {T(<<"kim">>, "198.51.100.4"), T(<<"zoe">>, "198.51.100.4")},
    ?assert(B > A div 4),
    %% limits
    Post = fun(J) -> ask(post, "/api/jobs", Kim, J#{topic => <<"h">>, kind => papers, sources => [arxiv], queries => [brain]}) end,
    [?assertMatch({400, _, #{<<"errors">> := [_ | _]}}, Post(J)) || J <- [#{max_requests => 100000}, #{max_records => 50000}, #{read => 60}, #{every => <<"6h">>, until => rse_text:today()}, #{every => <<"1d">>},
                                                                           #{every => <<"1d">>, until => <<"2099-01-01">>}]],
    L = rse_cfg:get(user_limits),
    application:set_env(rse, user_limits, L#{per_day => 1}),
    try
        {201, _, #{<<"id">> := Id}} = Post(#{}),
        ?assertMatch({400, _, _}, Post(#{})),
        _ = wait(Id, [<<"done">>]),
        application:set_env(rse, user_limits, L#{active => 0}),
        ?assertMatch({400, _, _}, Post(#{})),
        ?assertMatch({409, _, _}, ask(post, "/api/jobs/" ++ binary_to_list(Id) ++ "/rewrite", Kim, #{}))
    after application:unset_env(rse, user_limits) end,
    Audit = iolist_to_binary([element(2, file:read_file(F)) || F <- filelib:wildcard(filename:join(rse_cfg:get(data_dir), "audit-*.jsonl"))]),
    has(Audit, <<"login_failed">>), has(Audit, <<"198.51.100.1">>),
    ?assertEqual(nomatch, binary:match(Audit, Pw)).
