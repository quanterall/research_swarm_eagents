%% rse_src_papers.erl
%% Papers from three open indexes with JSON APIs: OpenAlex, Crossref and Europe PMC. Each
%% has its own request and its own shape of a paper; paging by cursor is the same.
%% Crossref returns whatever shares a word with the query, best first: only what holds
%% most of the query's words is kept, and a page with little of it is the last.
-module(rse_src_papers).
-behaviour(rse_source).
-export([start/1, handle/3, paper/2]).

-define(PAGE, 100).

start(U) -> [task(U, <<"*">>, 0)].

task(#{db := Db} = U, Cursor, Seen) ->
    {Url, Hs} = request(Db, U, Cursor),
    #{url => Url, headers => Hs, trusted => true, timeout_ms => 60_000, unit => U, seen => Seen, cursor => Cursor}.

request(<<"openalex">>, #{query := Q} = U, Cursor) ->
    Dates = [["from_publication_date:", F] || #{from := F} <- [U]] ++ [["to_publication_date:", T] || #{to := T} <- [U]],
    {rse_source:url(rse_cfg:get(openalex_url),
                    [{"search", case binary:match(Q, <<" AND ">>) of nomatch -> Q; _ -> iolist_to_binary(quoted(Q)) end}, {"per-page", integer_to_list(?PAGE)},
                     case key() =:= [] andalso Cursor =/= <<"*">> of true -> {"page", Cursor}; false -> {"cursor", Cursor} end]
                    ++ [{"filter", iolist_to_binary(lists:join(",", Dates))} || Dates =/= []]), key()};
request(<<"crossref">>, #{query := Q} = U, Cursor) ->
    Dates = [["from-pub-date:", F] || #{from := F} <- [U]] ++ [["until-pub-date:", T] || #{to := T} <- [U]],
    {rse_source:url(rse_cfg:get(crossref_url),
                    [{"query", binary:replace(Q, <<" AND ">>, <<" ">>, [global])}, {"rows", integer_to_list(?PAGE)}, {"cursor", Cursor},
                     {"sort", "relevance"}, {"order", "desc"},      %% with a cursor it is in no order unless asked
                     {"select", "DOI,title,author,issued,container-title,abstract,is-referenced-by-count,type"}]
                    ++ [{"filter", iolist_to_binary(lists:join(",", Dates))} || Dates =/= []]), []};
request(<<"europepmc">>, #{query := Q} = U, Cursor) ->
    Words = case U of
        #{how := words} -> lists:join(" AND ", rse_text:words(Q));
        _ -> quoted(Q)
    end,
    Dates = case U of
        #{from := _} -> dates(U);
        #{to := _} -> dates(U);
        _ -> []
    end,
    {rse_source:url(rse_cfg:get(europepmc_url),
                    [{"query", iolist_to_binary(["TITLE_ABS:(", Words, ")", Dates])}, {"format", "json"},
                     {"resultType", "core"}, {"pageSize", integer_to_list(?PAGE)}, {"cursorMark", Cursor}]), []}.

%% OpenAlex's, or none
key() -> case os:getenv(rse_cfg:get(openalex_key_env)) of false -> []; "" -> []; K -> [{"authorization", "Bearer " ++ K}] end.

quoted(Q) -> lists:join(" AND ", [["\"", P, "\""] || P <- rse_text:phrases(Q)]).

dates(U) -> [" AND FIRST_PDATE:[", maps:get(from, U, <<"1900-01-01">>), " TO ", maps:get(to, U, <<"2099-12-31">>), "]"].

handle(#{unit := #{db := Db, query := Q, max := Max} = U, seen := Seen, cursor := Cur}, #{body := B}, _Ctx) ->
    try json:decode(B) of
        #{<<"resultList">> := #{<<"result">> := []}} when Seen =:= 0, not is_map_key(how, U) ->
            {ok, [], [task(U#{how => words}, <<"*">>, 0)]};       %% Europe PMC: no such phrase
        J ->
            {Items, Next0} = page(Db, J),
            Next = next(Db, Next0, Cur),
            Recs0 = [R || I <- Items, R <- [paper(Db, I)], is_map_key(<<"title">>, maps:get(fields, R))],
            Recs = case Db of <<"crossref">> -> [R || R <- Recs0, rse_records:relevant(Q, R)]; _ -> Recs0 end,
            N = Seen + length(Items),
            Thin = Db =:= <<"crossref">> andalso 5 * length(Recs) < length(Items),
            {ok, Recs, [task(U, Next, N) || is_binary(Next), Next =/= Cur, Items =/= [], N < Max, not Thin]}
    catch _:_ -> {retry, unexpected_answer}
    end.

%% without a key OpenAlex gives its later pages by number, not by cursor
next(<<"openalex">>, N, Cur) when is_binary(N) ->
    case {key(), Cur} of {[], <<"*">>} -> <<"2">>; {[], P} -> integer_to_binary(binary_to_integer(P) + 1); _ -> N end;
next(_, N, _) -> N.

page(<<"openalex">>, #{<<"results">> := R, <<"meta">> := M}) -> {R, maps:get(<<"next_cursor">>, M, null)};
page(<<"crossref">>, #{<<"message">> := #{<<"items">> := I} = M}) -> {I, maps:get(<<"next-cursor">>, M, null)};
page(<<"europepmc">>, #{<<"resultList">> := #{<<"result">> := R}} = J) -> {R, maps:get(<<"nextCursorMark">>, J, null)}.

paper(<<"openalex">> = Db, #{<<"id">> := Id} = W) ->
    Loc = map(maps:get(<<"primary_location">>, W, null)),
    Pdf = maps:get(<<"pdf_url">>, map(maps:get(<<"best_oa_location">>, W, null)), null),
    rse_records:paper(Db, Id, #{
        <<"title">> => plain(maps:get(<<"title">>, W, null)),
        <<"authors">> => [N || #{<<"author">> := #{<<"display_name">> := N}} <- maps:get(<<"authorships">>, W, [])],
        <<"date">> => maps:get(<<"publication_date">>, W, null), <<"doi">> => doi(maps:get(<<"doi">>, W, null)),
        <<"venue">> => maps:get(<<"display_name">>, map(maps:get(<<"source">>, Loc, null)), null),
        <<"cited_by">> => maps:get(<<"cited_by_count">>, W, null),
        <<"open_access">> => maps:get(<<"is_oa">>, map(maps:get(<<"open_access">>, W, null)), null),
        <<"pdf_url">> => Pdf,
        %% its open text at arXiv: the preprint is the same paper
        <<"arxiv_id">> => case is_binary(Pdf) andalso rse_src_given:id(Pdf) of <<"arxiv:", A/binary>> -> A; _ -> null end,
        <<"abstract">> => inverted(maps:get(<<"abstract_inverted_index">>, W, null)),
        <<"url">> => maps:get(<<"landing_page_url">>, Loc, Id)});
paper(<<"crossref">> = Db, #{<<"DOI">> := Doi} = W) ->
    Url = <<"https://doi.org/", Doi/binary>>,
    rse_records:paper(Db, Url, #{
        <<"title">> => plain(first(maps:get(<<"title">>, W, []))),
        <<"authors">> => [string:trim(<<(maps:get(<<"given">>, A, <<>>))/binary, " ", F/binary>>)
                          || #{<<"family">> := F} = A <- maps:get(<<"author">>, W, [])],
        <<"date">> => issued(W), <<"doi">> => doi(Doi), <<"venue">> => plain(first(maps:get(<<"container-title">>, W, []))),
        <<"cited_by">> => maps:get(<<"is-referenced-by-count">>, W, null),
        <<"abstract">> => plain(maps:get(<<"abstract">>, W, null)), <<"url">> => Url});
paper(<<"europepmc">> = Db, #{<<"id">> := Id, <<"source">> := S} = W) ->
    Url = <<"https://europepmc.org/article/", S/binary, "/", Id/binary>>,
    Journal = map(maps:get(<<"journal">>, map(maps:get(<<"journalInfo">>, W, null)), null)),
    rse_records:paper(Db, Url, #{
        <<"title">> => plain(maps:get(<<"title">>, W, null)),
        <<"authors">> => [N || #{<<"fullName">> := N} <- maps:get(<<"author">>, map(maps:get(<<"authorList">>, W, null)), [])],
        <<"date">> => maps:get(<<"firstPublicationDate">>, W, null), <<"doi">> => doi(maps:get(<<"doi">>, W, null)),
        <<"venue">> => maps:get(<<"title">>, Journal, null), <<"cited_by">> => maps:get(<<"citedByCount">>, W, null),
        <<"open_access">> => maps:get(<<"isOpenAccess">>, W, <<"N">>) =:= <<"Y">>,
        <<"pmcid">> => case W of #{<<"isOpenAccess">> := <<"Y">>, <<"pmcid">> := P} -> P; _ -> null end,
        <<"abstract">> => plain(maps:get(<<"abstractText">>, W, null)), <<"url">> => Url}).

map(#{} = M) -> M;
map(_) -> #{}.
first([X | _]) -> X;
first(_) -> null.
%% titles and abstracts carry markup (<i>, <jats:p>)
plain(B) when is_binary(B) -> re:replace(rse_text:html(B), <<"\\s+">>, <<" ">>, [global, unicode, {return, binary}]);
plain(_) -> null.
doi(<<"https://doi.org/", D/binary>>) -> string:lowercase(D);
doi(D) when is_binary(D) -> string:lowercase(D);
doi(_) -> null.

issued(#{<<"issued">> := #{<<"date-parts">> := [[Y | R] | _]}}) when is_integer(Y) ->
    iolist_to_binary(lists:join("-", [integer_to_list(Y) | [io_lib:format("~2..0b", [N]) || N <- R]]));
issued(_) -> null.

%% OpenAlex gives an abstract as each word's positions
inverted(#{} = Ix) ->
    iolist_to_binary(lists:join(" ", [W || {_, W} <- lists:sort([{P, W} || W := Ps <- Ix, P <- Ps])]));
inverted(_) -> null.
