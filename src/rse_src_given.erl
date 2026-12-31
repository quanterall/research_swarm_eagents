%% rse_src_given.erl
%% The papers the owner starts from (`start_from`): each is looked up by its number, and its
%% references and the papers that cite it are asked of Semantic Scholar. The given papers are
%% kept whatever their date, marked `given`: they count as on the topic and are read first.
%% What they lead to is graded like any other find, and held to the request's period.
%% A study also follows the references of the best papers it has found itself (`follow`): each
%% record found so keeps by which of them it is cited (cited_in), as what several of the best
%% papers cite is what a field rests on, whether or not the searches had the words for it.
-module(rse_src_given).
-behaviour(rse_source).
-export([start/1, handle/3, id/1, missing/2]).

-define(LINKED, 500).                            %% references, and citing papers, asked for of each
-define(FIELDS, "title,abstract,authors,year,publicationDate,venue,externalIds,citationCount,openAccessPdf").

%% What the owner wrote, a DOI, an arXiv number or an address with one in it, as the alias the
%% record will have: <<"arxiv:2612.36394">>, <<"doi:10.1038/...">>; or error.
id(B) when is_binary(B) ->
    Find = fun(Re) -> case re:run(B, Re, [caseless, {capture, [1], binary}]) of {match, [X]} -> X; nomatch -> none end end,
    %% (arXiv gives its papers DOIs too; Nature's addresses end in the DOI's second half)
    Arxiv = Find(<<"^(?:arxiv:|https?://(?:www\\.|export\\.)?arxiv\\.org/(?:abs|pdf|html)/|(?:https?://(?:dx\\.)?doi\\.org/|doi:)?10\\.48550/arxiv\\.)?"
                   "([0-9]{4}\\.[0-9]{4,5}|[a-z-]+(?:\\.[a-z]{2})?/[0-9]{7})(?:v[0-9]+)?(?:\\.pdf)?/?$">>),
    Nature = Find(<<"^https?://(?:www\\.)?nature\\.com/articles/([a-z0-9.-]+?)(?:\\.pdf)?(?:[/?#].*)?$">>),
    Doi = Find(<<"^(?:doi: *|https?://[^ ]*?)?(10\\.[0-9]{4,9}/[^ \"<>?#&%]+?)[.,;]?(?:[?#].*)?$">>),
    case {Arxiv, Nature, Doi} of
        {none, none, none} -> error;
        {none, none, D} -> <<"doi:", (string:lowercase(D))/binary>>;
        {none, N, _} -> <<"doi:10.1038/", (string:lowercase(N))/binary>>;
        {A, _, _} -> <<"arxiv:", (string:lowercase(A))/binary>>
    end;
id(_) -> error.

%% of the papers given, those that no index had
missing(#{start_from := L}, Set) -> [X || X <- L, rse_records:find(id(X), Set) =:= error];
missing(_, _) -> [].

start(#{follow := Ids} = U) ->
    [(linked(I, references, U))#{by => I} || I <- Ids];
%% all the papers themselves before what they lead to
start(#{ids := Ids} = U) ->
    [itself(I) || I <- Ids] ++ [linked(I, K, U) || I <- Ids, K <- [references, citations]].

itself(<<"arxiv:", A/binary>> = I) ->
    (task(rse_source:url(rse_cfg:get(arxiv_url), [{"id_list", A}, {"max_results", "1"}]), {arxiv, I}))#{otherwise => scholar(I)};
itself(<<"doi:", D/binary>> = I) ->
    P = path(D),
    Crossref = (task([rse_cfg:get(crossref_url), "/", P], {crossref, I}))#{otherwise => scholar(I)},
    (task([rse_cfg:get(openalex_url), "/doi:", P], {openalex, I}))#{otherwise => Crossref}.

scholar(I) -> task([paper(I), "?fields=" ?FIELDS], {scholar, I}).
linked(I, K, U) ->
    task([paper(I), "/", atom_to_list(K), "?limit=", integer_to_list(?LINKED), "&fields=" ?FIELDS], {K, maps:with([from, to], U)}).

paper(<<"arxiv:", A/binary>>) -> [rse_cfg:get(semanticscholar_url), "/arXiv:", path(A)];
paper(<<"doi:", D/binary>>) -> [rse_cfg:get(semanticscholar_url), "/DOI:", path(D)].

path(X) -> uri_string:quote(X, "/").
task(Url, What) -> #{url => iolist_to_binary(Url), trusted => true, timeout_ms => 60_000, what => What}.

handle(#{what := {arxiv, I}}, #{body := B}, _) ->
    case rse_src_arxiv:papers(B) of
        {ok, _, [R | _]} -> given(I, R);
        {ok, _, []} -> {error, not_found};
        error -> {retry, not_atom}
    end;
handle(#{what := {K, X}} = Task, #{body := B}, _) ->
    try json:decode(B) of
        J when K =:= openalex -> given(X, rse_src_papers:paper(<<"openalex">>, J));
        #{<<"message">> := M} when K =:= crossref -> given(X, rse_src_papers:paper(<<"crossref">>, M));
        J when K =:= scholar -> given(X, one(J));
        %% a publisher may keep its reference list to itself: then there is no list
        #{<<"data">> := L} ->
            {ok, [case Task of #{by := I} -> R#{cited_in => [I]}; _ -> R end || is_list(L), E <- L, #{<<"title">> := T} = P <- [maps:get(<<"citedPaper">>, E, maps:get(<<"citingPaper">>, E, none))],
                       is_binary(T), R <- [one(P)], within(R, X)], []}
    catch _:_ -> {retry, unexpected_answer}
    end.

%% it has the number it was asked by, whatever the index calls it
given(I, #{fields := #{<<"title">> := _} = F, aliases := As} = R) ->
    {ok, [R#{fields := F#{<<"given">> => true}, aliases := lists:uniq([I | As])}], []};
given(_, _) -> {error, not_found}.

one(#{<<"title">> := T} = P) ->
    M = fun(#{} = X) -> X; (_) -> #{} end,
    Ids = M(maps:get(<<"externalIds">>, P, null)),
    A = maps:get(<<"ArXiv">>, Ids, null),
    Doi = case maps:get(<<"DOI">>, Ids, null) of
        <<"10.48550/", _/binary>> -> null;       %% arXiv's own: the number says it
        D when is_binary(D) -> string:lowercase(D);
        _ -> null
    end,
    Url = case {A, Doi, P} of
        {null, null, #{<<"paperId">> := Id}} when is_binary(Id) -> <<"https://www.semanticscholar.org/paper/", Id/binary>>;
        {null, null, _} -> <<"https://www.semanticscholar.org">>;
        {null, _, _} -> <<"https://doi.org/", Doi/binary>>;
        _ -> <<"https://arxiv.org/abs/", A/binary>>
    end,
    rse_records:paper(<<"semanticscholar">>, Url, #{
        <<"title">> => T, <<"authors">> => [N || #{<<"name">> := N} <- case maps:get(<<"authors">>, P, null) of L when is_list(L) -> L; _ -> [] end],
        <<"date">> => case P of
                          #{<<"publicationDate">> := Day} when is_binary(Day) -> Day;
                          #{<<"year">> := Y} when is_integer(Y) -> integer_to_binary(Y);
                          _ -> null
                      end,
        <<"doi">> => Doi, <<"arxiv_id">> => A, <<"venue">> => maps:get(<<"venue">>, P, null), <<"cited_by">> => maps:get(<<"citationCount">>, P, null),
        <<"pdf_url">> => maps:get(<<"url">>, M(maps:get(<<"openAccessPdf">>, P, null)), null),
        <<"abstract">> => maps:get(<<"abstract">>, P, null), <<"url">> => Url}).

%% of a paper known only by its year, the year decides
within(_, X) when map_size(X) =:= 0 -> true;
within(#{fields := #{<<"date">> := D}}, X) ->
    N = byte_size(D),
    D >= rse_text:cut(maps:get(from, X, <<"0000-00-00">>), N) andalso D =< rse_text:cut(maps:get(to, X, <<"9999-99-99">>), N);
within(_, _) -> false.
