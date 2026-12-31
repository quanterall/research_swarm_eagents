%% rse_src_versions.erl
%% The published version of papers that are read as preprints: its abstract, asked of Semantic
%% Scholar by DOI (or of Crossref). A journal's version may have newer figures than the open
%% text that was read, and a study has to say which it used.
-module(rse_src_versions).
-behaviour(rse_source).
-export([start/1, handle/3, targets/1]).

%% [{Alias, DOI}] of the papers with an arXiv text and a publisher's DOI
targets(Recs) ->
    [{A, D} || #{aliases := [A | _], fields := #{<<"arxiv_id">> := _, <<"doi">> := D} = F} <- Recs,
               not is_map_key(<<"published_abstract">>, F), not is_map_key(<<"pmcid">>, F), binary:match(D, <<"10.48550/">>) =:= nomatch].

start(#{targets := Ts}) ->
    [(task([rse_cfg:get(semanticscholar_url), "/DOI:", P, "?fields=abstract,venue,publicationDate"], A))
         #{otherwise => task([rse_cfg:get(crossref_url), "/", P], A)} || {A, D} <- Ts, P <- [uri_string:quote(D, "/")]].

task(Url, A) -> #{url => iolist_to_binary(Url), trusted => true, timeout_ms => 60_000, for => A}.

handle(#{for := A, url := Url}, #{body := B}, _) ->
    try json:decode(B) of
        #{<<"message">> := #{<<"abstract">> := T}} when is_binary(T) -> found(A, <<"crossref">>, Url, rse_text:html(T));
        #{<<"abstract">> := T} when is_binary(T), T =/= <<>> -> found(A, <<"semanticscholar">>, Url, T);
        #{} -> {error, no_abstract}
    catch _:_ -> {retry, unexpected_answer}
    end.

found(A, Db, Url, T) ->
    {ok, [#{type => update, fields => #{<<"published_abstract">> => re:replace(T, <<"\\s+">>, <<" ">>, [global, unicode, {return, binary}])},
            aliases => [A], sources => [#{source => Db, url => Url}]}], []}.
