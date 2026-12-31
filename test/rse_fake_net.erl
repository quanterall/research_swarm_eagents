%% rse_fake_net.erl
%% The internet, for the tests: every source, a few web sites and a model, on the loopback.
%% What was asked is kept in ets rse_fake.
-module(rse_fake_net).
-export([start/0, stop/1, do/1, asked/1, later/1]).
-include_lib("inets/include/httpd.hrl").

start() ->
    {ok, _} = application:ensure_all_started(inets),
    ets:new(rse_fake, [named_table, public, duplicate_bag]),
    ets:new(rse_fake_n, [named_table, public]),
    Dir = filename:absname("_build"),
    {ok, Pid} = inets:start(httpd, [{port, 0}, {bind_address, {127, 0, 0, 1}}, {server_name, "fake"}, {server_root, Dir},
                                    {document_root, Dir}, {modules, [?MODULE]}]),
    [{port, P}] = httpd:info(Pid, [port]),
    {Pid, "http://127.0.0.1:" ++ integer_to_list(P)}.
stop({Pid, _}) -> inets:stop(httpd, Pid), ets:delete(rse_fake), ets:delete(rse_fake_n).

%% has time gone by? then there is a new hotel, and one has a new address
later(Is) -> ets:insert(rse_fake_n, {later, Is}).
is_later() -> ets:lookup(rse_fake_n, later) =:= [{later, true}].

asked(Prefix) -> length([1 || {U} <- ets:tab2list(rse_fake), lists:prefix(Prefix, U)]).

do(#mod{request_uri = Uri, entity_body = B, parsed_header = H}) ->
    ets:insert(rse_fake, {Uri}),
    {Path, Q} = case string:split(Uri, "?") of [P, Q0] -> {P, maps:from_list(uri_string:dissect_query(Q0))}; [P] -> {P, #{}} end,
    Base = "http://" ++ proplists:get_value("host", H),
    {Code, Extra, Type, Out} = case page(Path, Q, Base, iolist_to_binary(B)) of
        {C, X, T, O} -> {C, X, T, O};
        {T, O} -> {200, [], T, O}
    end,
    Bin = unicode:characters_to_binary(Out),
    {proceed, [{response, {response, [{code, Code}, {content_type, Type}, {content_length, integer_to_list(byte_size(Bin))} | Extra], [Bin]}}]}.

page("/robots.txt", _, _, _) -> {"text/plain", "User-agent: *\nDisallow: /private\n"};
page("/busy", _, _, _) -> {503, [{"retry-after", "1"}], "text/plain", "full"};
page("/redirect-private", _, _, _) -> {302, [{"location", "http://10.0.0.1/x"}], "text/plain", ""};
page("/overpass", _, B, _) ->
    E = fun(T, I, Tags) -> #{type => T, id => I, lat => 35.1, lon => 25.1, tags => Tags} end,
    U = list_to_binary(B),
    {"application/json", json:encode(#{elements => [
        E(node, 1, #{name => <<"Hotel Άλφα"/utf8>>, <<"name:en">> => <<"Hotel Alpha">>, website => <<U/binary, "/site/alpha">>}),
        E(way, 2, #{name => <<"Hotel Άλφα"/utf8>>, website => <<U/binary, "/site/alpha">>, phone => <<"+30 281 0000001">>}),
        E(node, 3, #{name => <<"Beta">>, website => <<U/binary, "/private/beta">>}),
        E(node, 4, #{name => <<"Gamma">>, email => case is_later() of true -> <<"new@hotel.gr">>; false -> <<"gamma@hotel.gr">> end}),
        E(node, 5, #{tourism => <<"hotel">>}) | [E(node, 6, #{name => <<"Delta | x">>, phone => <<"+30 1">>}) || is_later()]]})};
page("/site/alpha", _, _, _) -> {"text/html", "<html><a href='/site/contact'>Contact us</a><img src='logo@2x.png'></html>"};
page("/site/contact", _, _, _) -> {"text/html", "<p>Write to <a href='mailto:info@alpha.gr'>info@alpha.gr</a> <a href='tel:+30 281 0000002'>call</a>"};
%% what a given paper is, and what it leads to: one of the period, one before it, one withheld
page("/arxiv", #{"id_list" := "2612.36394"}, _, _) ->
    {"application/atom+xml", "<feed xmlns='http://www.w3.org/2005/Atom'><entry><id>http://arxiv.org/abs/2612.36394v1</id><title>Firefly without multipliers, a paper given</title>"
                             "<published>2020-01-01T00:00:00Z</published><summary>S</summary></entry></feed>"};
page("/arxiv", #{"id_list" := _}, _, _) -> {"application/atom+xml", "<feed xmlns='http://www.w3.org/2005/Atom'></feed>"};
page("/crossref/10.1038/s1-2-3", _, _, _) ->
    {"application/json", json:encode(#{message => #{'DOI' => <<"10.1038/S1-2-3">>, title => [<<"A given paper of Nature, long enough">>]}})};
page("/scholar/arXiv:2612.36394/references", _, _, _) ->
    P = fun(T, D, I) -> #{citedPaper => #{title => T, publicationDate => null, year => D, externalIds => #{<<"ArXiv">> => I, <<"DOI">> => <<"10.48550/arXiv.", I/binary>>}, authors => null}} end,
    {"application/json", json:encode(#{data => [P(<<"A reference inside the period asked">>, 2026, <<"2601.00007">>), P(<<"A reference before the period asked">>, 2017, <<"1706.00001">>), #{citedPaper => #{title => null}}]})};
page("/scholar/DOI:10.1038/s1-2-3/references", _, _, _) -> {"application/json", "{\"data\":null}"};
page("/scholar/DOI:10.5/pub", _, _, _) -> {"application/json", "{\"abstract\":\"It takes 28 times less energy.\"}"};
%% a study's best paper cites one the search did not find
page("/scholar/arXiv:2612.00001/references", _, _, _) ->
    {"application/json", json:encode(#{data => [#{citedPaper => #{title => <<"The work this field of spikes rests on">>, year => 2025, externalIds => #{<<"DOI">> => <<"10.7/root">>}, authors => null, citationCount => 900}}]})};
page("/scholar" ++ _, _, _, _) -> {404, [], "application/json", "{}"};
page("/arxiv", #{"start" := "0"}, _, _) ->
    {"application/atom+xml",
     ["<?xml version='1.0'?><feed xmlns='http://www.w3.org/2005/Atom' xmlns:o='http://a9.com/-/spec/opensearch/1.1/'>"
      "<id>feed</id><o:totalResults>2</o:totalResults>",
      [["<entry><id>http://arxiv.org/abs/2612.0000", I, "v2</id><title>Brain-inspired learning\n  in spiking networks ", I,
        "</title><published>2026-12-0", I, "T00:00:00Z</published><summary>A &amp; B</summary><author><name>Ann</name></author>"
        "<author><name>Bob</name></author>", case I of "1" -> "<arxiv:doi xmlns:arxiv='http://arxiv.org/schemas/atom'>10.5/pub</arxiv:doi>"; _ -> "" end, "</entry>"] || I <- ["1", "2"]], "</feed>"]};
page("/arxiv-site/pdf/2612.00001", _, _, _) ->
    {"text/html", ["<article><h2>Method</h2><p>We train a spiking network on the Foo dataset with 1,234 samples. The accuracy reaches 91.50 percent on Foo "
                   "with a tenth of the energy.</p><p>The model with 370M parameters needs 70.8 mJ per token on the Loihi 2 chip.</p><p>Total energy: One network 70.8; Qwen 720 on a Jetson.</p><p>",
                   lists:duplicate(80, "Neurons that fire together wire together in this text. "), "We also train 2.7B parameters.</p><p>Its weights change by a local plasticity rule alone.</p><math alttext=\"E=mc^2\"><mi>E</mi></math></article><section class='ltx_bibliography'>Secret 777</section>"]};
page("/crossref", _, _, _) ->
    {"application/json", json:encode(#{message => #{<<"next-cursor">> => <<"n">>, items => [
        #{'DOI' => <<"10.1/A">>, title => [<<"Brain-inspired learning in spiking networks 1">>],
          issued => #{<<"date-parts">> => [[2026, 12, 1]]}, author => [#{given => <<"Ann">>, family => <<"A">>}]},
        #{'DOI' => <<"10.1/B">>, title => [<<"Learning to cook">>], issued => #{<<"date-parts">> => [[null]]}}]}})};
page("/openalex", _, _, _) -> {403, [], "application/json", "{}"};
page("/europepmc", _, _, _) -> {"application/json", "{\"resultList\":{\"result\":[]}}"};
page("/search", _, B, _) ->
    U = list_to_binary(B),
    {"application/json", json:encode(#{results => [#{url => <<U/binary, "/article">>, title => <<"T">>, content => <<"S">>},
                                                   #{url => <<"http://denied.example/x">>, title => <<"D">>}]})};
page("/article", _, _, _) -> {"text/html", "<script>x()</script><p>The Widget Fair is on 3 May in Sofia. Mail fair@widgets.bg</p>"};
page("/lean/check", _, _, B) ->
    %% accepts all but the second; and one proof that rests on more than Lean's axioms
    #{<<"source">> := S} = json:decode(B),
    {match, Ms} = re:run(S, "theorem (\\w+) :", [global, {capture, [1], binary}]),
    {"application/json", json:encode(#{status => invalid, theorems => [#{name => N, status => case N of <<"check_2">> -> invalid; _ -> valid end,
        axioms => case N of <<"check_3">> -> [<<"sorryAx">>]; _ -> [<<"propext">>] end} || [N] <- Ms]})};
page("/v1/chat/completions", _, Base, B) ->
    %% a busy server: every tenth call is told to come again
    case ets:update_counter(rse_fake_n, calls, 1, {calls, 0}) rem 10 of
        1 -> {503, [], "application/json", "{\"error\":\"queue full\"}"};
        _ -> chat(Base, B)
    end;
page(_, _, _, _) -> {404, [], "text/plain", "none"}.

%% the model of a study: right, and wrong where it is to be caught (999, [9], a quote that is not there)
study() ->
    [{<<"Grade each numbered record">>, <<"{\"grades\":{\"1\":3,\"2\":0},\"why\":{\"2\":\"about cooking\"}}">>},
     {<<"take the comparisons of its own method">>,
      <<"{\"groups\":[{\"kind\":\"energy\",\"quantity\":\"energy per token\",\"unit\":\"mJ\",\"better\":\"lower\",\"data\":\"Foo\",\"power\":\"total\",\"how\":\"measured\",\"rows\":["
        "{\"name\":\"One network\",\"own\":true,\"value\":\"70.8\",\"hardware\":\"Loihi 2\"},{\"name\":\"Qwen\",\"own\":false,\"value\":720,\"hardware\":\"Jetson\"},"
        "{\"name\":\"Llama\",\"own\":false,\"value\":\"1\",\"hardware\":\"\"}]}]}">>},
     {<<"how its own networks are trained">>,
      <<"{\"learning\":[{\"rule\":\"local\",\"quote\":\"Its weights change by a local plasticity rule alone\"},{\"rule\":\"surrogate\",\"quote\":\"We train a spiking network on the Foo dataset\"}],"
        "\"ran_on\":[{\"level\":\"chip\",\"device\":\"Loihi 2\",\"quote\":\"parameters needs 70.8 mJ per token on the Loihi 2 chip\"}]}">>},
     {<<"take its main quantitative results">>,
      <<"{\"results\":[{\"kind\":\"energy\",\"what\":\"energy per token\",\"value\":\"70.8\",\"unit\":\"mJ\",\"of\":\"The model\",\"size\":\"370M\",\"hardware\":\"Loihi 2\",\"how\":\"measured\","
        "\"quote\":\"370M parameters needs 70.8 mJ per token on the Loihi 2 chip\"},{\"kind\":\"energy\",\"what\":\"made up\",\"value\":\"3.3\",\"quote\":\"parameters needs 70.8 mJ per token\"}]}">>},
     {<<"take notes for a comparative study">>,
      <<"{\"question\":\"Can it learn?\",\"approach\":[\"A spiking network\",\"It has 999 layers.\"],\"data\":\"Foo, 1234 samples.\",\"limitations\":\"One dataset.\",\"calculations\":[{\"says\":\"a tenth of 1234\",\"expression\":\"1234/10\",\"value\":\"1234\",\"quote\":\"Foo dataset with 1,234 samples\"},{\"says\":\"made up\",\"expression\":\"77/88\",\"value\":\"0.875\",\"quote\":\"Foo dataset with 1,234 samples\"}],\"identities\":[{\"says\":\"square\",\"left\":\"(a+b)^2\",\"right\":\"a^2+2*a*b+b^2\",\"quote\":\"fire together wire together in this text\"},{\"says\":\"cube\",\"left\":\"a*(a+1)\",\"right\":\"a^2+a\",\"quote\":\"fire together wire together in this text\"}],"
        "\"contribution\":\"Less energy.\",\"findings\":[{\"statement\":\"It reaches 91.5 percent.\",\"quote\":\"accuracy reaches 91.50 percent on Foo\"},"
        "{\"statement\":\"It is alive.\",\"quote\":\"the network is alive and well\"}]}">>},
     {<<"Write the Analysis section">>, <<"## Learning_rules & energy\nOne network reaches 91.5 percent [1]. Another reaches 88.8 percent [1]. It is cheap [1, 9]. It beats Qwen (70.8 mJ) in energy [1]. It was measured on silicon [1]. It flies [1]. A model of 2.7B parameters needs 70.8 mJ per token [1]. The one of 370M parameters needs 70.8 mJ [1]. Burrows et al. [1] did more. Our work is different [2].">>},
     {<<"Write three parts">>, <<"## Where the papers agree\n- On energy [1].\n## Open questions\n- More data [1].">>},
     {<<"Write two parts">>, <<"## Directions for development\n- Local rules may pay off [1].\n## Perspectives\nIt could reach 77.7 percent [1]. It may grow [1].">>},
     {<<"What of this can be implemented now">>,
      <<"{\"items\":[{\"what\":\"A small spiking classifier.\",\"evidence\":\"91.5 percent on Foo [1]\",\"needs\":\"A computer.\",\"first_step\":\"Train it.\",\"risk\":\"One dataset.\",\"readiness\":\"ready\"},"
        "{\"what\":\"A perpetual engine.\",\"evidence\":\"It is known.\",\"needs\":\"-\",\"first_step\":\"-\",\"risk\":\"-\",\"readiness\":\"ready\"}]}">>},
     {<<"Compare our own work">>,
      <<"{\"rows\":[{\"aspect\":\"accuracy\",\"published\":\"91.5 percent [1]\",\"ours\":\"85.2 percent\",\"verdict\":\"behind\"},"
        "{\"aspect\":\"samples\",\"published\":\"1234 [1]\",\"ours\":\"5000 samples\",\"verdict\":\"ahead\"}],\"assessment\":\"Ours is weaker than [1].\"}">>},
     {<<"Write the remaining parts">>, <<"## Title\nSpikes that learn\n## Abstract\nThis study reads 1 paper in full.\n## Keywords\nspikes, energy\n## Introduction\nWhy.\n## Conclusion\nSo.">>}].

chat(_Base, B) ->
    #{<<"messages">> := [#{<<"content">> := P}]} = json:decode(B),
    Has = fun(S) -> binary:match(P, S) =/= nomatch end,
    Has0 = Has(<<"Check each numbered sentence">>) andalso Has(<<"It flies [1]">>),
    Nth = fun(S) -> {match, [N]} = re:run(P, <<"\\n([0-9]+)\\. ", S/binary>>, [{capture, [1], binary}]), N end,
    A = case [R || {S, R} <- study(), Has(S)] of
        _ when Has0 -> <<"{\"wrong\":[{\"n\":", (Nth(<<"It was measured">>))/binary, ",\"corrected\":\"It was tested on Foo [1].\"},{\"n\":", (Nth(<<"It flies">>))/binary, ",\"corrected\":\"\"},{\"n\":99}]}">>;
        [R | _] -> R; [] -> case {Has(<<"Plan a research task">>), Has(<<"extract every distinct item">>)} of
        {true, _} -> <<"Sure:\n```json\n{\"kind\":\"web\",\"queries\":[\"widget fairs\"],\"fields\":[\"city\",\"email\",\"phone\"],\"max_records\":9}\n```">>;
        {_, true} -> <<"{\"items\":[{\"name\":\"Widget Fair\",\"city\":\"Sofia\",\"email\":\"fair@widgets.bg\",\"phone\":\"+359 999\",\"other\":\"x\",\"summary\":\"A fair.\"},"
                       "{\"name\":\"Invented Fair\",\"city\":\"Sofia\"}]}">>;
        _ -> <<"One fair stands out [1], another does not [7].">>
    end end,
    {"application/json", json:encode(#{choices => [#{message => #{content => A}}]})}.
