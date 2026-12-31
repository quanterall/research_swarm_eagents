%% rse_source.erl
%% A place research can look: the behaviour a source module implements.
%%
%%   start(Unit)         the unit's first tasks. A task is one GET request: #{url, and
%%                         trusted  true for an address from the node's settings (never one found in content)
%%                         alts     other addresses of the same request (mirrors), tried on a retry
%%                         robots   true: ask the site's robots.txt first (every page)
%%                         headers, timeout_ms, and whatever the source wants back in handle/3}
%%   handle(Task, Response, Ctx)
%%                       what a 200 answer gives: {ok, Records, Tasks}, or {retry, Why} | {error, Why}.
%%                       Response #{url, headers, body}; Ctx the job's spec with its id
%%
%% A record is #{type, fields => #{binary() => value}, sources => [#{source, url}], aliases =>
%% [binary()]}: two records sharing an alias are the same thing (rse_records).
-module(rse_source).
-export([url/2, module/1, names/0]).

-type task() :: #{url := binary(), _ => _}.
-type rec() :: #{type := atom(), fields := map(), sources := [map()], aliases := [binary()], _ => _}.
-export_type([task/0, rec/0]).
-callback start(Unit :: map()) -> [task()].
-callback handle(task(), Response :: map(), Ctx :: map()) -> {ok, [rec()], [task()]} | {retry, term()} | {error, term()}.

url(Base, Params) ->
    iolist_to_binary([Base, "?", uri_string:compose_query([{K, V} || {K, V} <- Params], [{encoding, utf8}])]).

names() -> [<<"osm">>, <<"arxiv">>, <<"openalex">>, <<"crossref">>, <<"europepmc">>, <<"web">>].

module(<<"osm">>) -> rse_src_osm;
module(<<"arxiv">>) -> rse_src_arxiv;
module(<<"openalex">>) -> rse_src_papers;
module(<<"crossref">>) -> rse_src_papers;
module(<<"europepmc">>) -> rse_src_papers;
module(<<"web">>) -> rse_src_web;
module(<<"site">>) -> rse_src_site;
module(<<"given">>) -> rse_src_given;
module(<<"references">>) -> rse_src_given;
module(<<"versions">>) -> rse_src_versions;
module(<<"fulltext">>) -> rse_src_fulltext.
