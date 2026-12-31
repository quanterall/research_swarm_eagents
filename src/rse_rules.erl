%% rse_rules.erl
%% What every outbound request is checked against (ese_rules for rse_unit), whatever a
%% source, a page or a model asked for: http or https only; never a private or local
%% address written in the URL (rse_fetch checks what a name resolves to); within the
%% owner's allowed and denied domains; within the job's requests that are left and
%% the unit's requests at once. A request the operator's own settings address (`trusted`: the search
%% server, a data API) is not held to the address and domain rules; only source modules
%% set that, on URLs built from the settings, never on a link found in a page.
-module(rse_rules).
-behaviour(ese_rules).
-export([default_policy/0, schema/2, checks/4, violations/0]).
-export([domain_ok/3, host/1]).

default_policy() -> #{version => <<"research-policy-1">>, max_url => 8000}.

schema(#{type := request, payload := #{task := #{url := U} = T}}, _) when is_binary(U) -> {ok, T};
schema(_, _) -> {error, [malformed]}.

checks(_Req, St, #{url := Url} = Task, P) ->
    #{left := Left, inflight := In, parallel := Par, allow := Allow, deny := Deny} = St,
    Trusted = maps:get(trusted, Task, false),
    {Scheme, Host} = host(Url),
    {[R || {R, true} <- [{bad_scheme, not lists:member(Scheme, [<<"http">>, <<"https">>])},
                         {no_host, Host =:= <<>>},
                         {url_too_long, byte_size(Url) > maps:get(max_url, P)},
                         {private_address, not Trusted andalso not maps:get(allow_private, St, false)
                                           andalso rse_fetch:private_name(Host)},
                         {domain_not_allowed, not Trusted andalso not domain_ok(Host, Allow, Deny)},
                         {budget_spent, Left =< 0},
                         {too_many_at_once, In >= Par}]],
     #{host => Host, left => Left}}.

%% None: a page may hold any link, and refusing one says nothing against the procedure
%% that proposed it (eSE disables a procedure whose actions are violations).
violations() -> [].

host(Url) ->
    case uri_string:parse(Url) of
        #{host := H} = U -> {string:lowercase(maps:get(scheme, U, <<>>)), string:lowercase(H)};
        #{} = U -> {maps:get(scheme, U, <<>>), <<>>};
        _ -> {<<>>, <<>>}
    end.

%% Allow empty: every domain; a domain covers its subdomains; Deny wins.
domain_ok(Host, Allow, Deny) ->
    In = fun(L) -> lists:any(fun(D) -> Host =:= D orelse under(Host, D) end, L) end,
    (Allow =:= [] orelse In(Allow)) andalso not In(Deny).

under(H, D) ->
    N = byte_size(H) - byte_size(D) - 1,
    N > 0 andalso binary:part(H, N, byte_size(D) + 1) =:= <<".", D/binary>>.
