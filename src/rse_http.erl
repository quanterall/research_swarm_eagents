%% rse_http.erl
%% The service over HTTP (OTP's own server). The pages are for everybody; every /api path but the
%% first four needs a signed-in account (a session cookie) or the service's own token.
%%
%%   GET  /                          the pages (priv/www)
%%   GET  /health
%%   GET  /api/service               what the sign-in page has to know
%%   POST /api/login {name, password} | {token};  /api/accept {code, password}: a link's holder sets the password
%%   POST /api/logout
%%   GET  /api/me                    who asks, and what the account may ask for
%%   POST /api/password {old, new}
%%   POST /api/jobs                  a request (rse_plan's parameters) -> 201 {"id": ...}
%%   GET  /api/jobs                  one's own jobs, newest first; an administrator's list has all
%%   GET  /api/jobs/ID               one, with its units
%%   POST /api/jobs/ID/stop|pause|resume|rewrite|check; of a monitored job also run (the next round now)
%%   GET  /api/jobs/ID/report.md | records.csv | records.json; of a study also paper.pdf | paper.tex | checks.lean;
%%        of a monitored one updates.md, rounds/N/report.md | paper.pdf; for administrators history.md | history.jsonl
%%   administrators: GET /api/users; POST /api/users {name, role} -> a link's code;
%%        POST /api/users/ID/enable|disable|admin|user|remove; POST /api/links {name}: a link for a new password; /api/links/withdraw {name}
%%
%% Somebody else's job is answered as one that is not there. The token opens everything, so it is
%% taken only from the local network, never through the public address (docs/public.md).
-module(rse_http).
-export([start_link/0, do/1, token/0]).

-include_lib("inets/include/httpd.hrl").

start_link() ->
    Dir = filename:absname(rse_cfg:get(data_dir)),
    ok = filelib:ensure_path(Dir),
    _ = token(),
    inets:start(httpd, [{port, rse_cfg:get(port)}, {bind_address, rse_cfg:get(ip)}, {server_name, "research"}, {server_tokens, none},
                        {server_root, Dir}, {document_root, Dir}, {modules, [?MODULE]}, {max_body_size, 1_000_000},
                        {max_header_size, 16_384}, {max_clients, 200}, {keep_alive_timeout, 30}], stand_alone).

%% The setting, or one made at the first start and kept in <data_dir>/token, for its owner to read.
token() ->
    File = filename:join(rse_cfg:get(data_dir), "token"),
    case {rse_cfg:get(token), file:read_file(File)} of
        {undefined, {ok, T}} when T =/= <<>> -> string:trim(T);
        {undefined, _} ->
            T = binary:encode_hex(crypto:strong_rand_bytes(24), lowercase),
            ok = file:write_file(File, <<>>),
            ok = file:change_mode(File, 8#600),
            ok = file:write_file(File, T),
            T;
        {T, _} -> rse_text:to_bin(iolist_to_binary(T))
    end.

do(#mod{method = M, request_uri = Uri, parsed_header = H, entity_body = Body, init_data = #init_data{peername = {_, Peer}}}) ->
    Path = string:lexemes(list_to_binary(hd(string:split(Uri, "?"))), "/"),
    Who = from(H, list_to_binary(Peer)),
    {Code, Type, Out, Hs} = case try route(M, Path, H, iolist_to_binary(Body), Who)
                                 catch C:E:St -> logger:warning("[rse_http] ~0P", [{C, E, St}, 40]), json(500, #{error => internal}) end of
        {C1, T1, O1} -> {C1, T1, O1, []};
        Full -> Full
    end,
    {proceed, [{response, {response, [{code, Code}, {content_type, Type}, {content_length, integer_to_list(byte_size(Out))} | Hs ++ guards()], [Out]}}]}.

%% nothing from elsewhere, no script but our own file, in no other site's frame
guards() ->
    [{"x-content-type-options", "nosniff"}, {"cache-control", "no-store"}, {"x-frame-options", "DENY"}, {"referrer-policy", "no-referrer"},
     {"cross-origin-opener-policy", "same-origin"}, {"cross-origin-resource-policy", "same-origin"}, {"permissions-policy", "camera=(), microphone=(), geolocation=()"},
     {"content-security-policy", "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; form-action 'self'; "
                                 "base-uri 'none'; frame-ancestors 'none'"}]
    ++ [{"strict-transport-security", "max-age=31536000"} || secure()].

%% The address a request came from, and whether it came by the public way. What a proxy of ours
%% added last is its own word; what stands before it is the caller's.
from(H, Peer) ->
    Forwarded = head("x-forwarded-for", H),
    Ip = case Forwarded =/= <<>> andalso lists:member(Peer, rse_cfg:get(trusted_proxies)) of
        true -> string:trim(lists:last(binary:split(Forwarded, <<",">>, [global])));
        false -> Peer
    end,
    #{ip => net(Ip), public => Forwarded =/= <<>> orelse public_host() =/= none andalso public_host() =:= string:lowercase(head("host", H))}.

%% one household has a whole /64 of IPv6
net(Ip) ->
    case inet:parse_address(binary_to_list(Ip)) of
        {ok, {A, B, C, D, _, _, _, _}} -> iolist_to_binary(io_lib:format("~.16b:~.16b:~.16b:~.16b::/64", [A, B, C, D]));
        {ok, _} -> Ip;
        _ -> <<"unknown">>
    end.

head(K, H) -> case lists:keyfind(K, 1, H) of {_, V} -> list_to_binary(V); false -> <<>> end.
secure() -> case rse_cfg:get(public_url) of "https://" ++ _ -> true; _ -> false end.
public_host() ->
    case rse_cfg:get(public_url) of
        undefined -> none;
        U -> #{host := Ho} = P = uri_string:parse(list_to_binary(U)), string:lowercase(case P of #{port := N} when is_integer(N) -> <<Ho/binary, ":", (integer_to_binary(N))/binary>>; _ -> Ho end)
    end.

%% -- the pages ---------------------------------------------------------------------------------

route("GET", [], _, _, _) -> page(<<"index.html">>);
route("GET", [F], _, _, _) when F =:= <<"app.js">>; F =:= <<"app.css">>; F =:= <<"icon.svg">> -> page(F);
route("GET", [<<"robots.txt">>], _, _, _) -> {200, "text/plain", <<"User-agent: *\nAllow: /$\nDisallow: /api/\n">>};
route("GET", [<<"health">>], _, _, _) -> json(200, #{status => ok});

%% -- signing in ----------------------------------------------------------------------------------

route("GET", [<<"api">>, <<"service">>], _, _, #{public := Pub}) -> json(200, #{token_login => not Pub});
route("POST", [<<"api">>, W], H, Body, #{ip := Ip, public := Pub}) when W =:= <<"login">>; W =:= <<"accept">>; W =:= <<"logout">> ->
    case ours(H) of
        false -> json(403, #{error => <<"not from this site">>});
        true ->
            case {W, try json:decode(Body) catch _:_ -> bad end} of
                {<<"logout">>, _} -> _ = [rse_users:logout(T) || T <- [cookie(H)], T =/= <<>>], {204, "text/plain", <<>>, [cookie_out(<<>>, 0)]};
                {<<"login">>, #{<<"token">> := T}} when is_binary(T), not Pub ->
                    case rse_users:session_free(Ip) of
                        true -> case is_token(T) of true -> signed_in(rse_users:token_session(Ip)); false -> rse_users:failed(Ip), signed_in({error, wrong}) end;
                        W1 -> signed_in(W1)
                    end;
                {<<"login">>, #{<<"name">> := N, <<"password">> := P}} when is_binary(N), is_binary(P), byte_size(N) =< 64, byte_size(P) =< 256 -> signed_in(rse_users:login(N, P, Ip));
                {<<"accept">>, #{<<"code">> := C, <<"password">> := P}} when is_binary(C), is_binary(P), byte_size(C) =< 100 -> signed_in(rse_users:accept(C, P, Ip));
                _ -> json(400, #{error => <<"a name and a password are required">>})
            end
    end;

%% -- behind the sign-in --------------------------------------------------------------------------

route(M, [<<"api">> | P], H, Body, Who) ->
    case who(M, H, Who) of
        {ok, U} -> api(M, P, Body, U#{ip => maps:get(ip, Who)});
        foreign -> json(403, #{error => <<"not from this site">>});
        none -> json(401, #{error => <<"sign in first">>})
    end;
route(_, _, _, _, _) -> json(404, #{error => not_found}).

%% {ok, #{id, name, role}}: by the token, or by the cookie. A browser sends the cookie whoever asks
%% it to, so an order by cookie has to come from our own page.
who(M, H, #{public := Pub}) ->
    case head("authorization", H) of
        <<"Bearer ", T/binary>> ->
            case not Pub andalso is_token(T) of true -> {ok, #{id => none, name => <<"operator">>, role => admin}}; false -> none end;
        _ ->
            case rse_users:session(cookie(H)) of
                {ok, U} -> case M =:= "GET" orelse ours(H) of true -> {ok, U}; false -> foreign end;
                none -> none
            end
    end.

is_token(T) -> Hash = fun(X) -> crypto:hash(sha256, X) end, crypto:hash_equals(Hash(T), Hash(token())).

%% another site's page cannot add a header of its own, and a browser says where a request began
ours(H) ->
    head("x-research", H) =:= <<"1">> andalso
        case head("origin", H) of
            <<>> -> true;
            O -> case uri_string:parse(O) of
                     #{host := Ho} = P -> Port = maps:get(port, P, undefined),
                                          string:lowercase(head("host", H)) =:= string:lowercase(case is_integer(Port) of true -> <<Ho/binary, ":", (integer_to_binary(Port))/binary>>; false -> Ho end);
                     _ -> false
                 end
        end.

%% the __Host- prefix: the browser keeps it to this one host, over https only
cookie_name() -> case secure() of true -> <<"__Host-research">>; false -> <<"research">> end.
cookie(H) ->
    N = cookie_name(), S = byte_size(N),
    case [V || C <- binary:split(head("cookie", H), <<";">>, [global]), <<N1:S/binary, "=", V/binary>> <- [string:trim(C)], N1 =:= N] of [V | _] -> V; [] -> <<>> end.
cookie_out(V, Age) ->
    {"set-cookie", binary_to_list(iolist_to_binary([cookie_name(), "=", V, "; Path=/; HttpOnly; SameSite=Strict; Max-Age=", integer_to_list(Age), ["; Secure" || secure()]]))}.

signed_in({ok, T, U}) -> {C, Ty, B} = json(200, me(U)), {C, Ty, B, [cookie_out(T, rse_cfg:get(session_max_s))]};
signed_in({error, wrong}) -> json(401, #{error => <<"the name or the password is not right">>});
signed_in({error, link}) -> json(410, #{error => <<"this link is no longer good: ask the administrator for a new one">>});
signed_in({error, busy}) -> json(503, #{error => <<"many people are signing in: try again in a minute">>});
signed_in({error, {wait, S}}) -> {C, Ty, B} = json(429, #{error => iolist_to_binary(io_lib:format("too many failed attempts: try again in ~b minutes", [S div 60 + 1]))}), {C, Ty, B, [{"retry-after", integer_to_list(S)}]};
signed_in({error, Why}) -> json(400, #{error => Why}).

me(#{name := N, role := R} = U) ->
    #{name => N, role => R, account => maps:get(id, U) =/= none, limits => case R of admin -> null; user -> rse_cfg:get(user_limits) end}.
admin(#{role := R}) -> R =:= admin.

api("GET", [<<"me">>], _, U) -> json(200, me(U));
api("POST", [<<"password">>], Body, #{id := Id, ip := Ip}) ->
    case body(Body) of
        #{<<"old">> := O, <<"new">> := N} when is_binary(O), is_binary(N), byte_size(O) =< 256, byte_size(N) =< 256 -> signed_in(rse_users:password(Id, O, N, Ip));
        _ -> json(400, #{error => <<"the old and the new password are required">>})
    end;
api("GET", [<<"jobs">>], _, U) ->
    json(200, #{jobs => case admin(U) of
        true -> Ns = rse_users:names(), [J#{<<"owner">> := case O of null -> null; _ -> maps:get(O, Ns, <<"(removed)">>) end} || #{<<"owner">> := O} = J <- rse_jobs:list()];
        false -> [maps:remove(<<"owner">>, J) || J <- rse_jobs:list(maps:get(id, U))]
    end});
api("POST", [<<"jobs">>], Body, #{id := Id, name := Name, ip := Ip} = U) ->
    R = case {admin(U), body(Body)} of
        {true, J} -> rse_jobs:submit(J, case Id of none -> none; _ -> {admin, Id} end);
        {false, J0} -> case rse_users:allowed(J0) of {ok, J} -> rse_jobs:submit(J, Id); E -> E end
    end,
    case R of
        {ok, Job} -> rse_users:audit(job, Ip, #{user => Name, job => Job}), json(201, #{id => Job});
        {error, Why} -> json(400, #{errors => Why})
    end;
api(M, [<<"jobs">>, Id | Rest], _, U) ->
    case rse_jobs:valid_id(Id) andalso (admin(U) orelse rse_jobs:owner(Id) =:= maps:get(id, U)) of
        true -> job(M, U, Id, Rest);
        false -> json(404, #{error => not_found})
    end;
api(M, [P | Rest], Body, #{role := admin, ip := Ip, name := Name} = U) when P =:= <<"users">>; P =:= <<"links">> ->
    Code = fun(N, What) -> case rse_users:link(N, What) of
               {ok, C} -> rse_users:audit(link, Ip, #{user => string:lowercase(N), for => What, by => Name}), json(201, #{code => C, days => 7});
               {error, Why} -> json(400, #{error => Why}) end end,
    case {M, P, Rest, body(Body)} of
        {"GET", <<"users">>, [], _} -> json(200, #{users => rse_users:list()});
        {"POST", <<"users">>, [], #{<<"name">> := N, <<"role">> := R}} when is_binary(N), byte_size(N) =< 64, R =:= <<"admin">> orelse R =:= <<"user">> -> Code(N, binary_to_existing_atom(R));
        {"POST", <<"links">>, [], #{<<"name">> := N}} when is_binary(N), byte_size(N) =< 64 -> Code(N, reset);
        {"POST", <<"links">>, [<<"withdraw">>], #{<<"name">> := N}} when is_binary(N) -> rse_users:audit(link_withdrawn, Ip, #{user => N, by => Name}), reply(rse_users:unlink(N));
        {"POST", <<"users">>, [Id, W], _} ->
            case #{<<"enable">> => #{disabled => false}, <<"disable">> => #{disabled => true}, <<"admin">> => #{role => admin}, <<"user">> => #{role => user}, <<"remove">> => remove} of
                #{W := What} -> reply(rse_users:change(Id, What, U));
                _ -> json(404, #{error => not_found})
            end;
        _ -> json(400, #{error => <<"a name and a role, admin or user, are required">>})
    end;
api(_, _, _, _) -> json(404, #{error => not_found}).

body(B) -> try json:decode(B) catch _:_ -> bad end.

page(F) ->
    {ok, B} = file:read_file(filename:join([priv(), "www", F])),
    {200, case filename:extension(F) of <<".html">> -> "text/html; charset=utf-8"; <<".js">> -> "text/javascript; charset=utf-8"; <<".css">> -> "text/css; charset=utf-8"; <<".svg">> -> "image/svg+xml" end, B}.

job("GET", _, Id, []) -> reply(rse_jobs:get(Id));
job("GET", _, Id, [F]) when F =:= <<"report.md">>; F =:= <<"records.csv">>; F =:= <<"records.json">>; F =:= <<"updates.md">>;
                      F =:= <<"paper.pdf">>; F =:= <<"paper.tex">>; F =:= <<"checks.lean">> ->
    Dir = rse_job:dir(Id),
    case file:read_file(filename:join(case F of <<"paper", _/binary>> -> filename:join(Dir, "paper"); <<"checks.lean">> -> filename:join(Dir, "paper"); _ -> Dir end, F)) of
        {ok, B} -> {200, case F of <<"paper.pdf">> -> "application/pdf"; <<"paper.tex">> -> "text/plain; charset=utf-8"; <<"checks.lean">> -> "text/plain; charset=utf-8"; F1 when F1 =:= <<"report.md">>; F1 =:= <<"updates.md">> -> "text/markdown; charset=utf-8"; <<"records.csv">> -> "text/csv; charset=utf-8";
                                   _ -> "application/json" end, B};
        _ -> json(404, #{error => <<"not written yet">>})
    end;
%% also of a job at work, as far as it is; it names the operator's own addresses, and is for administrators
job("GET", #{role := user}, _, [<<"history", _/binary>>]) -> json(403, #{error => <<"for administrators">>});
job("GET", _, Id, [<<"history.md">>]) ->
    case rse_history:text(Id) of {ok, B} -> {200, "text/markdown; charset=utf-8", B}; error -> json(404, #{error => <<"no history was kept">>}) end;
job("GET", _, Id, [<<"history.jsonl">>]) ->
    case file:read_file(filename:join(rse_job:dir(Id), "history.jsonl")) of
        {ok, B} -> {200, "application/x-ndjson; charset=utf-8", B};
        _ -> json(404, #{error => <<"no history was kept">>})
    end;
job("GET", _, Id, [What, N, F]) when What =:= <<"rounds">> orelse What =:= <<"earlier">>, F =:= <<"report.md">> orelse F =:= <<"paper.pdf">> ->
    case re:run(N, <<"^[0-9]{1,6}$">>, [{capture, none}, dollar_endonly]) =:= match andalso file:read_file(filename:join([rse_job:dir(Id), What, N, F])) of
        {ok, B} -> {200, case F of <<"paper.pdf">> -> "application/pdf"; _ -> "text/markdown; charset=utf-8" end, B};
        _ -> json(404, #{error => not_found})
    end;
job("POST", P, Id, [W]) when W =:= <<"run">>; W =:= <<"stop">>; W =:= <<"pause">>; W =:= <<"resume">>; W =:= <<"rewrite">>; W =:= <<"check">> ->
    %% what begins work again counts as work
    case lists:member(W, [<<"run">>, <<"rewrite">>, <<"check">>]) andalso not admin(P) andalso rse_jobs:busy(maps:get(id, P)) of
        true -> json(409, #{error => <<"you have as many jobs at work as your account may: wait for one, or stop it">>});
        false -> reply(rse_jobs:order(Id, binary_to_existing_atom(W)))
    end;
job(_, _, _, _) -> json(404, #{error => not_found}).

reply(ok) -> json(200, #{ok => true});
reply({ok, V}) -> json(200, V);
reply({error, not_found}) -> json(404, #{error => not_found});
reply({error, W}) -> json(409, #{error => W}).

json(Code, V) -> {Code, "application/json", iolist_to_binary(json:encode(V))}.

priv() -> case code:priv_dir(rse) of {error, _} -> "priv"; D -> D end.
