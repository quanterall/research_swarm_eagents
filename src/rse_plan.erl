%% rse_plan.erl
%% From what the owner asks to what the swarm does.
%%
%%   normalise/1  the request, checked: every parameter known and well formed, or why not
%%   resolve/2    the parameters the owner left open, filled in by the model (or, without
%%                one, by simple rules); what the owner set is never changed
%%   units/1      the lines of enquiry: a source and a query (or an area) each
-module(rse_plan).
-export([normalise/1, resolve/2, units/1, to_json/1]).

%% {Key, Check, Default | none}
params() ->
    Bin = fun(B) -> is_binary(B) andalso B =/= <<>> andalso byte_size(B) =< 2000 end,
    List = fun(Max) -> fun(L) -> is_list(L) andalso length(L) =< Max andalso lists:all(Bin, L) end end,
    Int = fun(Min, Max) -> fun(N) -> is_integer(N) andalso N >= Min andalso N =< Max end end,
    [{topic, Bin, "a text", none},
     {level, fun(L) -> L =:= <<"survey">> orelse L =:= <<"study">> end,
      "survey (search widely, sort by match) or study (read papers in full, compare, write a paper)", <<"survey">>},
     {sort, fun(O) -> lists:member(O, [<<"match">>, <<"date">>, <<"name">>]) end, "match, date or name", <<"match">>},
     {read, Int(1, 60), "1 to 60 (study: papers to read in full)", 20},
     {own, fun own/1, "a list of up to 10 {\"title\", \"text\", \"url\"} (study: your own results, to compare)", none},
     {compare, fun is_boolean/1, "true or false (study: compare with your own results)", true},
     {catalog, fun is_boolean/1, "true or false (study: look in the operator's own reports for some to compare with)", true},
     {verify, fun is_boolean/1, "true or false (study: redo the calculations papers state, and certify them with Lean)", true},
     {authors, List(20), "a list of names (study)", none},
     {kind, fun(K) -> lists:member(K, [<<"places">>, <<"papers">>, <<"web">>]) end, "places, papers or web", none},
     {sources, fun(L) -> is_list(L) andalso L =/= [] andalso L -- rse_source:names() =:= [] end,
      ["a list of ", lists:join(", ", rse_source:names())], none},
     {queries, List(20), "a list of up to 20 texts", none},
     {start_from, fun(L) -> is_list(L) andalso L =/= [] andalso length(L) =< 50 andalso lists:all(fun(X) -> Bin(X) andalso rse_src_given:id(X) =/= error end, L) end,
      "a list of up to 50 papers, each a DOI, an arXiv number or an address that has one", none},
     {fields, List(30), "a list of up to 30 field names (web)", none},
     {area, Bin, "an ISO 3166 code (GR, GR-M) or a name in a country (Crete, GR); web: any region, in words", none},
     {tags, fun(M) -> is_map(M) andalso map_size(M) > 0 andalso map_size(M) =< 5
                      andalso lists:all(Bin, maps:keys(M) ++ maps:values(M)) end, "OpenStreetMap tags, {\"tourism\": \"hotel\"} (places)", none},
     {from, fun date/1, "a date, YYYY-MM-DD", none},
     {to, fun date/1, "a date, YYYY-MM-DD", none},
     {every, fun(E) -> rse_watch:every(E) =/= error end, "6h, 1d, 2w or 1m: look again that often (hours, days, weeks, months), and say what is new", none},
     {until, fun date/1, "a date, YYYY-MM-DD: the last day of a job with every", none},
     {max_records, Int(1, 50_000), "1 to 50000", 1000},
     {max_requests, Int(1, 100_000), "1 to 100000", 500},
     {max_units, Int(1, 200), "1 to 200", 20},
     {parallel, Int(1, 8), "1 to 8 (requests at once per unit)", 3},
     {pages, Int(1, 5), "1 to 5 (search result pages per query)", 2},
     {allow, List(100), "a list of domains", []},
     {deny, List(100), "a list of domains", []},
     {enrich, fun is_boolean/1, "true or false (read places' own sites for missing contacts)", true},
     {language, Bin, "the report's language", <<"English">>},
     {instructions, Bin, "what the report should look at", none}].

own(L) ->
    is_list(L) andalso length(L) =< 10 andalso lists:all(fun(#{<<"title">> := T, <<"text">> := X} = O) ->
            U = maps:get(<<"url">>, O, <<>>),
            is_binary(T) andalso byte_size(T) =< 1000 andalso is_binary(X) andalso byte_size(X) =< 200_000 andalso is_binary(U)
                andalso (U =:= <<>> orelse re:run(U, <<"^https?://[^\\s]+$">>, [{capture, none}]) =:= match);
        (_) -> false end, L).

date(<<Y:4/binary, "-", M:2/binary, "-", D:2/binary>>) ->
    try calendar:valid_date(binary_to_integer(Y), binary_to_integer(M), binary_to_integer(D)) catch _:_ -> false end;
date(_) -> false.

normalise(#{} = J) ->
    Ps = params(),
    Known = [atom_to_binary(K) || {K, _, _, _} <- Ps],
    Unknown = [iolist_to_binary(["unknown parameter: ", K]) || K <- maps:keys(J), not lists:member(K, Known)],
    {Spec, Errs} = lists:foldl(fun({K, Ok, What, Default}, {S, E}) ->
        case maps:find(atom_to_binary(K), J) of
            {ok, null} -> {S, E};
            {ok, V} -> case Ok(V) of
                           true -> {S#{K => V}, E};
                           false -> {S, [iolist_to_binary([atom_to_binary(K), " must be ", What]) | E]}
                       end;
            error when Default =:= none -> {S, E};
            error -> {S#{K => Default}, E}
        end end, {#{}, []}, Ps),
    Missing = [<<"topic is required">> || not is_map_key(<<"topic">>, J)],
    Dates = [<<"from is after to">> || #{from := F, to := T} <- [Spec], F > T],
    Study = [<<"a study is made from papers: leave kind out, or set it to papers">> || #{level := <<"study">>, kind := K} <- [Spec], K =/= <<"papers">>]
         ++ [<<"the sources of a study are paper indexes: arxiv, openalex, crossref, europepmc">> || #{level := <<"study">>, sources := Ss} <- [Spec], Ss -- [<<"osm">>, <<"web">>] =/= Ss],
    From = [<<"start_from is for papers: leave kind out, or set it to papers">> || #{start_from := _, kind := K} <- [Spec], K =/= <<"papers">>],
    Watch = [<<"until needs every: how often to look">> || is_map_key(until, Spec), not is_map_key(every, Spec)]
         ++ [<<"with every, leave to out: the job collects until its last day, until">> || is_map_key(every, Spec), is_map_key(to, Spec)],
    case Unknown ++ Missing ++ Dates ++ From ++ Watch ++ Study ++ lists:reverse(Errs) of
        [] -> {ok, maps:map(fun(K, L) when K =:= allow; K =:= deny -> [string:lowercase(D) || D <- L]; (_, V) -> V end, Spec)};
        All -> {error, All}
    end;
normalise(_) -> {error, [<<"a JSON object is required">>]}.

to_json(Spec) -> #{atom_to_binary(K) => V || K := V <- Spec}.

%% {Spec, Notes}: complete enough for units/1.
%% a request that starts from papers is about papers
resolve(#{start_from := _} = Spec, JobId) when not is_map_key(kind, Spec) -> resolve(Spec#{kind => <<"papers">>}, JobId);
resolve(#{level := <<"study">>} = Spec, JobId) when not is_map_key(kind, Spec) -> resolve(Spec#{kind => <<"papers">>}, JobId);
resolve(#{topic := Topic} = Spec, JobId) ->
    {S1, Notes} = case open(Spec) of
        [] -> {Spec, []};
        Open ->
            case rse_llm:ask(plan, [JobId, "/plan"], prompt(Topic, Spec), #{max_tokens => 700}) of
                {model, A} ->
                    case rse_text:json(A) of
                        {ok, J} -> {watched(fill(Spec, J, Open)), [<<"The model planned what the request left open.">>]};
                        error -> {Spec, [<<"The model's plan could not be read; simple rules were used.">>]}
                    end;
                {no_model, R} -> {Spec, [iolist_to_binary(["Planned by simple rules, without a model (", rse_text:to_bin(R), ")."])]}
            end
    end,
    {rules(S1), Notes}.

%% what is watched has no last day of its own
watched(#{every := _} = S) -> maps:remove(to, S);
watched(S) -> S.

%% what the request leaves open, for its kind
open(#{kind := <<"places">>} = S) -> [area, tags] -- maps:keys(S);
open(#{kind := <<"papers">>} = S) -> [queries] -- maps:keys(S);
open(#{kind := <<"web">>} = S) -> [queries, fields] -- maps:keys(S);
open(S) -> [kind, queries, fields, area, tags, from, to] -- maps:keys(S).

%% each value the model gave is held to the same checks as the owner's
fill(Spec, J, Open) ->
    lists:foldl(fun(K, S) ->
                    B = atom_to_binary(K),
                    case J of
                        #{B := V} -> case normalise(#{<<"topic">> => <<"t">>, B => V}) of
                                         {ok, #{K := V1}} -> case trusted(K, V1) of true -> S#{K => V1}; false -> S end;
                                         _ -> S
                                     end;
                        _ -> S
                    end
                end, Spec, Open).

%% a region's code from memory is often another region's (GR-69 for Crete, which is GR-M):
%% the model is to give its name, which either is found or is not
trusted(area, A) -> re:run(A, <<"^[A-Z]{2}-">>, [{capture, none}]) =:= nomatch;
trusted(_, _) -> true.

prompt(Topic, Spec) ->
    {{Y, M, D}, _} = calendar:universal_time(),
    iolist_to_binary([
        io_lib:format("Today is ~b-~2..0b-~2..0b. ", [Y, M, D]),
        "Plan a research task for a data collector. The request: ", Topic, "\nAlready decided: ",
        json:encode(to_json(maps:with([kind, queries, fields, area, tags, from, to], Spec))), "\n\n"
        "Answer with JSON only, with these keys:\n"
        "- kind: \"places\" (physical places of one type in one area, from OpenStreetMap), \"papers\" (scientific "
        "literature) or \"web\" (anything else)\n"
        "- for places: area (for a whole country its two-letter ISO code, \"GR\"; for a region, island or city its English "
        "name, a comma and the country's code, \"Crete, GR\"; never a region code) and tags "
        "(OpenStreetMap tags, e.g. {\"tourism\": \"hotel\"})\n"
        "- for papers: queries (3 to 5; each a phrase of 2 or 3 words, singular, as authors write it in titles, or two such phrases joined by AND. Each query must by itself mean the subject, never a wider one: a method in a field is always both, \"physics-informed neural network AND plasma\", never the method or the field alone), and from "
        "(YYYY-MM-DD) when recent work is asked for\n"
        "- for web: area (the country or region, in words, only when the request names one), queries (3 to 6 web searches, with the area's name in each) and fields (the data to extract per item, short snake_case names)\n"]).

rules(#{topic := T} = S0) ->
    Kind = case S0 of
        #{kind := K} -> K;
        #{area := _, tags := _} -> <<"places">>;
        _ -> case re:run(T, <<"\\b(papers?|articles?|publications?|literature|studies|preprints?)\\b">>, [caseless]) of
                 nomatch -> <<"web">>;
                 _ -> <<"papers">>
             end
    end,
    S = maps:merge(#{queries => [T], fields => []}, S0#{kind => Kind}),
    case S of
        #{sources := _} -> S;
        _ -> S#{sources => case Kind of
                               <<"places">> -> [<<"osm">>];
                               <<"papers">> -> [<<"arxiv">>, <<"openalex">>, <<"crossref">>, <<"europepmc">>];
                               <<"web">> -> [<<"web">>]
                           end}
    end.

%% the owner's area is part of every web search
placed(Q, #{area := A}) ->
    case binary:match(rse_text:norm(Q), rse_text:norm(hd(binary:split(A, <<",">>)))) of nomatch -> <<Q/binary, " ", A/binary>>; _ -> Q end;
placed(Q, _) -> Q.

%% {[{Source, Unit}], Notes}
units(#{sources := Ss, max_units := Max} = Spec) ->
    {Us, Notes} = lists:unzip([source(S, Spec) || S <- Ss]),
    All = given(Spec) ++ interleave(Us),
    {lists:sublist(All, Max),
     lists:append(Notes) ++ [iolist_to_binary(io_lib:format("~p of ~p lines of enquiry were run (max_units).", [Max, length(All)]))
                             || length(All) > Max]}.

given(#{start_from := L} = S) ->
    [{<<"given">>, (maps:with([from, to], S))#{db => <<"start_from">>, ids => lists:uniq([rse_src_given:id(X) || X <- L]),
                    label => iolist_to_binary(io_lib:format("~p given papers, and what they cite and are cited by", [length(L)]))}}];
given(_) -> [].

%% so that a cap on units takes from every source, not only the last
interleave(Ls) ->
    case [L || [_ | _] = L <- Ls] of
        [] -> [];
        Ls1 -> [hd(L) || L <- Ls1] ++ interleave([tl(L) || L <- Ls1])
    end.

source(<<"osm">>, #{area := A, tags := T, max_records := Max}) ->
    {[{<<"osm">>, #{area => A, tags => T, max => Max,
                    label => iolist_to_binary([A, " ", lists:join(" ", [[K, "=", V] || K := V <- T])])}}], []};
source(<<"osm">>, _) -> {[], [<<"OpenStreetMap was not asked: it needs an area and tags.">>]};
source(<<"web">>, #{queries := Qs, pages := P} = S) ->
    case rse_cfg:get(searxng_url) of
        undefined -> {[], [<<"The web was not searched: no search server is set (searxng_url).">>]};
        _ -> {[{<<"web">>, #{query => Q, pages => P, label => Q}} || Q0 <- Qs, Q <- [placed(Q0, S)]], []}
    end;
source(Db, #{queries := Qs, max_records := Max} = S) ->
    {[{Db, (maps:with([from, to], S))#{db => Db, query => Q, max => Max, label => Q}} || Q <- Qs], []}.
