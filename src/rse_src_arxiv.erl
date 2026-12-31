%% rse_src_arxiv.erl
%% Papers from arXiv's API (Atom), newest first, a page of 100 at a time: those that have
%% the query as a phrase, and only when there are none, those that have all its words.
-module(rse_src_arxiv).
-behaviour(rse_source).
-export([start/1, handle/3, entries/1, papers/1]).


-define(PAGE, 100).

start(U) -> [task(U, phrase, 0)].

task(#{query := Q, max := Max} = U, How, Start) ->
    Dates = case {maps:get(from, U, undefined), maps:get(to, U, undefined)} of
        {undefined, undefined} -> [];
        {F, T} -> [" AND submittedDate:[", day(F, <<"19910101">>), "0000 TO ", day(T, <<"20991231">>), "2359]"]
    end,
    S = iolist_to_binary([case How of
                              phrase -> lists:join(" AND ", [["all:\"", P, "\""] || P <- rse_text:phrases(Q)]);
                              words -> lists:join(" AND ", [["all:", W] || W <- rse_text:words(Q)])
                          end, Dates]),
    N = min(?PAGE, Max),
    #{url => rse_source:url(rse_cfg:get(arxiv_url),
                            [{"search_query", S}, {"start", integer_to_list(Start)}, {"max_results", integer_to_list(N)},
                             {"sortBy", "submittedDate"}, {"sortOrder", "descending"}]),
      trusted => true, timeout_ms => 60_000, unit => U, how => How, from => Start}.

day(undefined, D) -> D;
day(D, _) -> binary:replace(D, <<"-">>, <<>>, [global]).

handle(#{unit := #{max := Max} = U, how := How, from := Start}, #{body := B}, _Ctx) ->
    case entries(B) of
        {ok, 0, _} when How =:= phrase -> {ok, [], [task(U, words, 0)]};
        {ok, Total, Es} ->
            Seen = Start + length(Es),
            {ok, [paper(E) || E <- Es], [task(U, How, Seen) || Es =/= [], Seen < Total, Seen < Max]};
        error -> {retry, not_atom}
    end.

%% {ok, Total, Records} of an answer of arXiv's
papers(B) -> case entries(B) of {ok, N, Es} -> {ok, N, [paper(E) || E <- Es]}; error -> error end.

paper(#{<<"id">> := Id} = E) ->
    Abs = hd(lists:reverse(binary:split(Id, <<"/abs/">>))),
    F = #{<<"title">> => maps:get(<<"title">>, E, <<>>), <<"authors">> => lists:reverse(maps:get(<<"name">>, E, [])),
          <<"date">> => rse_text:cut(maps:get(<<"published">>, E, <<>>), 10),
          <<"abstract">> => maps:get(<<"summary">>, E, <<>>), <<"doi">> => maps:get(<<"doi">>, E, <<>>),
          <<"arxiv_id">> => re:replace(Abs, <<"v[0-9]+$">>, <<>>, [{return, binary}]),
          <<"venue">> => maps:get(<<"journal_ref">>, E, <<>>), <<"open_access">> => true,
          <<"url">> => binary:replace(Id, <<"http://">>, <<"https://">>)},
    rse_records:paper(<<"arxiv">>, maps:get(<<"url">>, F), F).

%% {ok, Total, [#{Tag => Text}]}; names come as strings, and no entity is expanded.
entries(Xml) ->
    S0 = #{in => false, text => [], e => #{}, es => [], total => 0},
    try xmerl_sax_parser:stream(Xml, [{event_fun, fun event/3}, {event_state, S0}, disallow_entities]) of
        {ok, #{es := Es, total := T}, _} -> {ok, T, lists:reverse(Es)};
        _ -> error
    catch _:_ -> error
    end.

event({startElement, _, "entry", _, _}, _, S) -> S#{in := true, e := #{}, text := []};
event({startElement, _, _, _, _}, _, S) -> S#{text := []};
event({characters, C}, _, #{text := T} = S) -> S#{text := [T, C]};
event({endElement, _, "entry", _}, _, #{e := E, es := Es} = S) ->
    S#{in := false, es := case E of #{<<"id">> := _} -> [E | Es]; _ -> Es end};
event({endElement, _, "name", _}, _, #{in := true, e := E} = S) ->
    S#{e := E#{<<"name">> => [text(S) | maps:get(<<"name">>, E, [])]}};
event({endElement, _, Tag, _}, _, #{in := true, e := E} = S) -> S#{e := E#{list_to_binary(Tag) => text(S)}};
event({endElement, _, "totalResults", _}, _, S) -> S#{total := binary_to_integer(text(S))};
event(_, _, S) -> S.

text(#{text := T}) ->
    string:trim(re:replace(unicode:characters_to_binary(T), <<"\\s+">>, <<" ">>, [global, unicode, {return, binary}])).
