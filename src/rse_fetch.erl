%% rse_fetch.erl
%% One GET, as a careful client: certificates checked, the body capped (inflated too),
%% redirects followed one at a time with each address checked again, and never an address
%% on a private or local network (a page's link must not reach this node's neighbours)
%% unless the request is the operator's own (`trusted`), whose redirects are not trusted.
%%
%% Its own small HTTP/1.1 rather than OTP's httpc, for two things httpc does not do: it
%% connects to the very address it checked (a name that resolves differently a moment later
%% gains nothing), and it gives a 503 with Retry-After back at once (httpc waits and asks
%% again by itself, so no mirror would be tried). One connection per request.
-module(rse_fetch).
-export([get/2, private_name/1, private/1, port/2]).

-define(MAX_REDIRECTS, 5).

%% Opts: trusted, allow, deny, headers [{string(), string()}], timeout_ms
-spec get(binary(), map()) -> {ok, #{status := integer(), headers := map(), body := binary(), url := binary()}}
                              | {error, term()}.
get(Url, Opts) -> get(Url, Opts, ?MAX_REDIRECTS).

get(Url, Opts, Left) ->
    case check(Url, Opts) of
        {ok, Addr} ->
            case request(Url, Addr, Opts) of
                {ok, #{status := S, headers := #{<<"location">> := L}}} when S >= 301, S =< 308, S =/= 304, S =/= 306 ->
                    case {Left, rse_text:resolve(Url, L)} of
                        {0, _} -> {error, too_many_redirects};
                        {_, none} -> {error, bad_redirect};
                        {_, Next} -> get(Next, redirected(Opts), Left - 1)
                    end;
                R -> R
            end;
        E -> E
    end.

%% a redirect is content's word, not the operator's: neither trust nor headers go with it
redirected(#{trusted := true} = Opts) -> maps:without([trusted, headers, allow, deny], Opts);
redirected(Opts) -> maps:remove(headers, Opts).

check(Url, Opts) ->
    {Scheme, Host} = rse_rules:host(Url),
    Trusted = maps:get(trusted, Opts, false),
    Web = Scheme =:= <<"http">> orelse Scheme =:= <<"https">>,
    if
        not Web -> {error, bad_scheme};
        Trusted -> address(Host, true);
        true ->
            case rse_rules:domain_ok(Host, maps:get(allow, Opts, []), maps:get(deny, Opts, [])) of
                false -> {error, domain_not_allowed};
                true -> address(Host, rse_cfg:get(allow_private))
            end
    end.

%% The address to connect to; every one the name has must be public.
address(Host, PrivateToo) ->
    case inet:getaddrs(binary_to_list(Host), inet, 10_000) of
        {ok, [A | _] = As} ->
            case not PrivateToo andalso lists:any(fun private/1, As) of true -> {error, private_address}; false -> {ok, A} end;
        {error, _} -> {error, unknown_host}
    end.

%% A host written as an address, or a name that is local by definition.
private_name(Host) ->
    H = string:trim(Host, both, "[]"),
    case inet:parse_address(binary_to_list(H)) of
        {ok, A} -> private(A);
        _ -> H =:= <<"localhost">> orelse
             lists:any(fun(S) -> rse_rules:domain_ok(H, [S], []) end, [<<"localhost">>, <<"local">>, <<"internal">>])
    end.

private({0, _, _, _}) -> true;
private({10, _, _, _}) -> true;
private({127, _, _, _}) -> true;
private({100, B, _, _}) when B >= 64, B =< 127 -> true;
private({169, 254, _, _}) -> true;
private({172, B, _, _}) when B >= 16, B =< 31 -> true;
private({192, 168, _, _}) -> true;
private({192, 0, 0, _}) -> true;
private({198, B, _, _}) when B =:= 18; B =:= 19 -> true;
private({A, _, _, _}) when A >= 224 -> true;
private({0, 0, 0, 0, 0, 16#ffff, X, Y}) -> private({X bsr 8, X band 255, Y bsr 8, Y band 255});
private({0, 0, 0, 0, 0, 0, _, _}) -> true;
private({A, _, _, _, _, _, _, _}) when A band 16#fe00 =:= 16#fc00; A band 16#ffc0 =:= 16#fe80; A >= 16#ff00 -> true;
private(_) -> false.

%% -- HTTP ----------------------------------------------------------------------------------

request(Url, Addr, Opts) ->
    #{scheme := Scheme0, host := Host} = U = uri_string:parse(Url),
    Tls = string:lowercase(Scheme0) =:= <<"https">>,
    Default = case Tls of true -> 443; false -> 80 end,
    Port = port(U, Default),
    Until = now_ms() + maps:get(timeout_ms, Opts, 30_000),
    Path = [case maps:get(path, U, <<>>) of <<>> -> "/"; P -> P end, case U of #{query := Q} -> ["?", Q]; _ -> [] end],
    Req = ["GET ", Path, " HTTP/1.1\r\nhost: ", Host, [[":", integer_to_list(Port)] || Port =/= Default],
           [["\r\n", K, ": ", V] || {K, V} <- [{"user-agent", rse_cfg:get(user_agent)}, {"accept", "*/*"}, {"accept-encoding", "gzip"},
                                               {"connection", "close"} | maps:get(headers, Opts, [])]], "\r\n\r\n"],
    try
        S = connect(Tls, Addr, Port, binary_to_list(Host)),
        try
            ok(send(S, Req)),
            {Code, Hs} = head(S, Until),
            {ok, #{status => Code, headers => Hs, body => inflate(Hs, body(S, Code, Hs, Until)), url => Url}}
        after close(S) end
    catch throw:Why -> {error, Why}
    end.

connect(false, Addr, Port, _) -> {gen_tcp, ok(gen_tcp:connect(Addr, Port, sock_opts(), 10_000))};
connect(true, Addr, Port, Host) ->
    Name = case inet:parse_address(Host) of {ok, _} -> []; _ -> [{server_name_indication, Host}] end,
    {ssl, ok(ssl:connect(Addr, Port, sock_opts() ++ Name ++
        [{verify, verify_peer}, {cacerts, public_key:cacerts_get()}, {depth, 5},
         {customize_hostname_check, [{match_fun, public_key:pkix_verify_hostname_match_fun(https)}]}], 10_000))}.

%% a parsed URL's port; "http://host:/" has an undefined one
port(#{port := N}, _) when is_integer(N) -> N;
port(_, Default) -> Default.

sock_opts() -> [binary, {active, false}, {packet, raw}, {packet_size, 65_536}, {send_timeout, 10_000}].

send({M, S}, D) -> M:send(S, D).
close({M, S}) -> M:close(S).
packet({gen_tcp, S}, P) -> ok(inet:setopts(S, [{packet, P}]));
packet({ssl, S}, P) -> ok(ssl:setopts(S, [{packet, P}])).

recv({M, S}, N, Until) ->
    case Until - now_ms() of
        Left when Left > 0 -> M:recv(S, N, Left);
        _ -> {error, timeout}
    end.

ok(ok) -> ok;
ok({ok, V}) -> V;
ok({ok, V, _}) -> V;
ok({error, {tls_alert, {A, _}}}) -> throw({tls, A});
ok({error, W}) when is_atom(W) -> throw(W);
ok({error, _}) -> throw(request_failed).

head(S, Until) ->
    packet(S, http_bin),
    case ok(recv(S, 0, Until)) of
        {http_response, _, Code, _} ->
            Hs = headers(S, Until, #{}, 0),
            case Code < 200 of true -> head(S, Until); false -> {Code, Hs} end;
        _ -> throw(not_http)
    end.

headers(_, _, _, N) when N > 200 -> throw(too_many_headers);
headers(S, Until, Hs, N) ->
    case ok(recv(S, 0, Until)) of
        http_eoh -> Hs;
        {http_header, _, K, _, V} -> headers(S, Until, Hs#{string:lowercase(rse_text:to_bin(K)) => rse_text:utf8(V)}, N + 1);
        _ -> throw(not_http)
    end.

body(_, Code, _, _) when Code =:= 204; Code =:= 304 -> <<>>;
body(S, _, Hs, Until) ->
    Max = rse_cfg:get(max_body),
    packet(S, raw),
    case Hs of
        #{<<"transfer-encoding">> := T} ->
            case string:lowercase(T) of <<"chunked">> -> chunks(S, Until, Max, []); _ -> throw(not_http) end;
        #{<<"content-length">> := L} ->
            case string:to_integer(L) of
                {N, <<>>} when is_integer(N), N > Max -> throw(body_too_large);
                {N, <<>>} when is_integer(N), N >= 0 -> iolist_to_binary(exactly(S, N, Until));
                _ -> throw(not_http)
            end;
        _ -> to_end(S, Until, Max, [])
    end.

exactly(_, 0, _) -> [];
exactly(S, N, Until) ->
    K = min(N, 65_536),
    [ok(recv(S, K, Until)) | exactly(S, N - K, Until)].

to_end(S, Until, Left, Acc) ->
    case recv(S, 0, Until) of
        {ok, B} when byte_size(B) > Left -> throw(body_too_large);
        {ok, B} -> to_end(S, Until, Left - byte_size(B), [Acc, B]);
        {error, closed} -> iolist_to_binary(Acc);
        E -> ok(E)
    end.

chunks(S, Until, Left, Acc) ->
    packet(S, line),
    Line = ok(recv(S, 0, Until)),
    packet(S, raw),
    N = try binary_to_integer(string:trim(hd(binary:split(Line, <<";">>))), 16) catch _:_ -> throw(not_http) end,
    if
        N < 0 -> throw(not_http);
        N =:= 0 -> iolist_to_binary(Acc);
        N > Left -> throw(body_too_large);
        true ->
            D = exactly(S, N, Until),
            _ = ok(recv(S, 2, Until)),
            chunks(S, Until, Left - N, [Acc, D])
    end.

%% a small answer may inflate to anything: capped as it goes
inflate(#{<<"content-encoding">> := E}, B) when B =/= <<>> ->
    case string:lowercase(E) of
        G when G =:= <<"gzip">>; G =:= <<"x-gzip">> ->
            Z = zlib:open(),
            try
                zlib:inflateInit(Z, 31),
                inflate(Z, zlib:safeInflate(Z, B), rse_cfg:get(max_body), [])
            catch error:_ -> throw(bad_encoding)
            after zlib:close(Z) end;
        <<"identity">> -> B;
        _ -> throw(bad_encoding)
    end;
inflate(_, B) -> B.

inflate(Z, {More, Out}, Left, Acc) ->
    case Left - iolist_size(Out) of
        L when L < 0 -> throw(body_too_large);
        _ when More =:= finished -> iolist_to_binary([Acc, Out]);
        L -> inflate(Z, zlib:safeInflate(Z, []), L, [Acc, Out])
    end.

now_ms() -> erlang:monotonic_time(millisecond).
