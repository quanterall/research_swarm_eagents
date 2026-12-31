%% eagent_ext_research.erl
%% Research as an extension of eagent (its docs/extensions.md): an instance that has these
%% tools can start a research job for its owner and read what came of it. For a node that
%% runs eagent and this service together; list it in eagent's `agents`, `extensions`.
-module(eagent_ext_research).
-export([extension/0, tool/2]).

extension() ->
    Str = fun(D) -> #{<<"type">> => <<"string">>, <<"description">> => D} end,
    Int = fun(D) -> #{<<"type">> => <<"integer">>, <<"description">> => D} end,
    Id = #{<<"id">> => Str(<<"the job's id">>)},
    T = fun(N, D, Ps, Req) ->
            {N, #{<<"name">> => atom_to_binary(N), <<"description">> => D,
                  <<"parameters">> => #{<<"type">> => <<"object">>, <<"properties">> => Ps, <<"required">> => Req}}, {?MODULE, tool}}
        end,
    Read = fun({N, S, F}) -> {N, S, F, #{read_only => true}} end,
    #{tools => [
        T(research_start, <<"Start a research job: it searches map data, paper indexes or the web, collects records and writes a report. "
                            "It takes minutes; returns the job's id.">>,
          #{<<"topic">> => Str(<<"what to find, in a sentence">>),
            <<"level">> => (Str(<<"survey: search widely and sort by match (default); study: read the best papers in full, compare them and our own "
                                  "results, and write an arXiv-style paper">>))#{<<"enum">> => [<<"survey">>, <<"study">>]},
            <<"read">> => Int(<<"study: papers to read in full, 1 to 60, default 20">>),
            <<"own">> => #{<<"type">> => <<"array">>, <<"description">> => <<"study: our own results to compare with the literature">>,
                           <<"items">> => #{<<"type">> => <<"object">>, <<"required">> => [<<"title">>, <<"text">>],
                                            <<"properties">> => #{<<"title">> => Str(<<"its title">>), <<"text">> => Str(<<"what was done and found, with figures">>)}}},
            <<"start_from">> => #{<<"type">> => <<"array">>, <<"items">> => Str(<<"a DOI, an arXiv number or an address">>),
                                  <<"description">> => <<"papers to start from: read first, and their references and citations followed">>},
            <<"kind">> => (Str(<<"leave out to let the planner decide">>))#{<<"enum">> => [<<"places">>, <<"papers">>, <<"web">>]},
            <<"area">> => Str(<<"where: a country code (GR) or a name in a country (Crete, GR); leave out for everywhere">>),
            <<"from">> => Str(<<"papers: not before, YYYY-MM-DD">>), <<"to">> => Str(<<"papers: not after, YYYY-MM-DD">>),
            <<"max_records">> => Int(<<"default 1000">>), <<"max_requests">> => Int(<<"default 500">>),
            <<"every">> => Str(<<"monitor: look again this often and say what is new, for months if asked: 6h, 1d, 2w, 1m (month)">>),
            <<"until">> => Str(<<"monitor: the last day, YYYY-MM-DD; without it, until the owner stops it">>),
            <<"instructions">> => Str(<<"what the report should look at">>)}, [<<"topic">>]),
        Read(T(research_status, <<"How a research job is going.">>, Id, [<<"id">>])),
        Read(T(research_report, <<"A finished research job's report (Markdown), its beginning when it is long.">>, Id, [<<"id">>])),
        Read(T(research_updates, <<"What each round of a monitored research job found new or changed (Markdown), newest first.">>, Id, [<<"id">>]))]}.

tool(research_start, A) ->
    case rse_jobs:submit(A) of
        {ok, Id} -> {ok, #{<<"id">> => Id}};
        {error, Why} -> {error, iolist_to_binary(lists:join("; ", Why))}
    end;
tool(research_status, #{<<"id">> := Id}) ->
    case known(Id) of
        {ok, V} -> {ok, maps:with([<<"id">>, <<"topic">>, <<"status">>, <<"records">>, <<"requests">>, <<"failed">>, <<"notes">>, <<"review">>, <<"every">>, <<"until">>, <<"round">>, <<"due">>, <<"last">>], V)};
        E -> E
    end;
tool(research_report, #{<<"id">> := Id}) -> text(Id, "report.md", <<"report">>);
tool(research_updates, #{<<"id">> := Id}) -> text(Id, "updates.md", <<"updates">>);
tool(_, _) -> {error, <<"id is required">>}.

text(Id, File, Key) ->
    case known(Id) of
        {ok, _} -> case file:read_file(filename:join(rse_job:dir(Id), File)) of
                       {ok, B} -> {ok, #{Key => rse_text:cut(B, 20_000)}};
                       _ -> {error, <<"it is not written yet, or the job is not a monitored one">>}
                   end;
        E -> E
    end.

known(Id) ->
    case is_binary(Id) andalso rse_jobs:valid_id(Id) andalso rse_jobs:get(Id) of
        {ok, V} -> {ok, V};
        _ -> {error, <<"no such research job">>}
    end.
