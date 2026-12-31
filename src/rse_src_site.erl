%% rse_src_site.erl
%% The enrichment: a place's own web site, read for the contact details its record lacks.
%% Its first page, then at most two of its own pages that say "contact". No model: an
%% address is taken only as the page has it.
-module(rse_src_site).
-behaviour(rse_source).
-export([start/1, handle/3]).

start(#{targets := Ts}) -> [task(U, Alias, 0) || {Alias, U} <- Ts].

task(U, Alias, Depth) -> #{url => U, robots => true, for => Alias, depth => Depth, timeout_ms => 25_000}.

handle(#{for := Alias, depth := Depth}, #{url := Url, body := B}, _Ctx) ->
    {_, Host} = rse_rules:host(Url),
    Emails = own_first(rse_text:emails(B), Host),
    F = maps:from_list([{<<"email">>, hd(Emails)} || Emails =/= []] ++ [{<<"phone">>, P} || [P | _] <- [rse_text:phones(B)]]),
    Next = case Depth =:= 0 andalso Emails =:= [] of
        true -> [task(U, Alias, 1) || U <- lists:sublist(contact_links(B, Url, Host), 2)];
        false -> []
    end,
    {ok, [#{type => update, fields => F, aliases => [Alias], sources => [#{source => <<"site">>, url => Url}]}
          || map_size(F) > 0], Next}.

%% an address at the site's own domain before one at a mail provider or an agency
own_first(Es, Host) ->
    Dom = lists:nthtail(max(0, length(string:lexemes(Host, ".")) - 2), string:lexemes(Host, ".")),
    D = iolist_to_binary(lists:join(".", Dom)),
    {Own, Other} = lists:partition(fun(E) -> rse_rules:domain_ok(lists:last(binary:split(E, <<"@">>)), [D], []) end, Es),
    Own ++ Other.

contact_links(B, Url, Host) ->
    lists:uniq([U || {U, T} <- rse_text:links(B, Url), U =/= Url, element(2, rse_rules:host(U)) =:= Host,
                     re:run(<<U/binary, " ", (string:lowercase(T))/binary>>,
                            <<"conta[ck]t|kontakt|contatt|επικοινων|контакт|iletisim|about"/utf8>>, [caseless, unicode]) =/= nomatch]).
