%% rse_src_osm.erl
%% Places from OpenStreetMap, through Overpass: everything in an area with the tags asked
%% for (hotels: tourism=hotel), with the contact details people have mapped. One request.
%% The data are ODbL: a report that uses them must say so (rse_report does).
-module(rse_src_osm).
-behaviour(rse_source).
-export([start/1, handle/3, query/3]).

start(#{area := Area, tags := Tags, max := Max}) ->
    %% more than may be kept: some have no name or are mapped twice, and a job that meets its
    %% limit says so, where an answer cut short here would look like all there is
    Q = query(Area, Tags, 2 * Max),
    [U | Alts] = [rse_source:url(B, [{"data", Q}]) || B <- rse_cfg:get(overpass_urls)],
    [#{url => U, alts => Alts, trusted => true, timeout_ms => 200_000}].

%% Area: a country's ISO 3166-1 code (GR), a region's ISO 3166-2 code (GR-M), or a name
%% inside a country ("Crete, GR"), in English or as it is written there. A name alone is
%% looked for everywhere, and names repeat: Crete is also a town in Nebraska.
query(Area, Tags, Max) ->
    A = q(Area),
    Country = "area[\"ISO3166-1\"=\"",
    Sel = case re:run(Area, <<"^[A-Z]{2}(-[A-Z0-9]{1,3})?$">>, [{capture, all, binary}]) of
        {match, [_]} -> [Country, A, "\"][admin_level=2]->.a;"];
        {match, _} -> ["area[\"ISO3166-2\"=\"", A, "\"]->.a;"];
        nomatch when binary_part(<<"  ", Area/binary>>, byte_size(Area) - 2, 2) =:= <<", ">> ->
            CC = binary:part(Area, byte_size(Area) - 2, 2),
            N = re:replace(q(binary:part(Area, 0, byte_size(Area) - 4)), <<"[^\\p{L}\\p{N} ]">>, <<".">>, [global, unicode, {return, binary}]),
            Re = ["\"^((Region|Regional Unit|Municipality|Prefecture|Province|City) of )?", N, "$\",i"],
            [Country, q(CC), "\"][admin_level=2]->.c;(rel(area.c)[\"name:en\"~", Re, "][\"type\"~\"^(boundary|multipolygon)$\"];"
             "rel(area.c)[\"name\"~", Re, "][\"type\"~\"^(boundary|multipolygon)$\"];);map_to_area->.a;"];
        nomatch -> ["(area[\"name:en\"=\"", A, "\"][boundary=administrative];area[\"name\"=\"", A,
                    "\"][boundary=administrative];)->.a;"]
    end,
    iolist_to_binary(["[out:json][timeout:180];", Sel, "nwr",
                      [["[\"", q(K), "\"=\"", q(V), "\"]"] || {K, V} <- lists:sort(maps:to_list(Tags))],
                      "(area.a);out tags center ", integer_to_list(Max), ";"]).

%% inside a quoted string of the query, nothing may end it
q(B) -> re:replace(B, <<"[\"\\\\\\x00-\\x1f]">>, <<>>, [global, unicode, {return, binary}]).

handle(_Task, #{body := B}, _Ctx) ->
    try json:decode(B) of
        #{<<"elements">> := Es} = J ->
            case {Es, maps:get(<<"remark">>, J, <<>>)} of
                {[], <<"runtime error", _/binary>>} -> {retry, overpass_overloaded};
                %% said, not passed over: more often a wrong area or tag than an empty one
                {[], _} -> {error, no_such_places_in_that_area};
                _ -> {ok, [place(E) || #{<<"tags">> := #{<<"name">> := _}} = E <- Es], []}
            end;
        _ -> {error, not_overpass}
    catch _:_ -> {retry, not_json}
    end.

place(#{<<"type">> := T, <<"id">> := I, <<"tags">> := Tags} = E) ->
    Id = <<T/binary, "/", (integer_to_binary(I))/binary>>,
    First = fun(Ks) -> case [V || K <- Ks, {ok, V} <- [maps:find(K, Tags)]] of [V | _] -> V; [] -> <<>> end end,
    At = maps:get(<<"center">>, E, E),
    Web = website(First([<<"website">>, <<"contact:website">>, <<"url">>])),
    F = #{<<"name">> => First([<<"name:en">>, <<"int_name">>, <<"name">>]), <<"local_name">> => First([<<"name">>]),
          <<"email">> => First([<<"email">>, <<"contact:email">>]),
          <<"phone">> => First([<<"phone">>, <<"contact:phone">>, <<"contact:mobile">>]),
          <<"website">> => Web, <<"stars">> => First([<<"stars">>]),
          <<"street">> => string:trim(<<(First([<<"addr:street">>]))/binary, " ", (First([<<"addr:housenumber">>]))/binary>>),
          <<"city">> => First([<<"addr:city">>, <<"addr:town">>, <<"addr:village">>]),
          <<"postcode">> => First([<<"addr:postcode">>]),
          <<"lat">> => maps:get(<<"lat">>, At, <<>>), <<"lon">> => maps:get(<<"lon">>, At, <<>>)},
    {_, Host} = rse_rules:host(Web),
    #{type => place, fields => maps:filter(fun(_, V) -> V =/= <<>> end, F),
      sources => [#{source => <<"osm">>, url => <<"https://www.openstreetmap.org/", Id/binary>>}],
      %% one place mapped twice (its point and its building) has one name at one site
      aliases => [<<"osm:", Id/binary>>
                  | [<<"at:", (rse_text:norm(First([<<"name">>])))/binary, "|", Host/binary>> || Host =/= <<>>]]}.

website(<<>>) -> <<>>;
website(<<"http", _/binary>> = W) -> hd(binary:split(W, <<";">>));
website(W) -> <<"https://", (hd(binary:split(W, <<";">>)))/binary>>.
