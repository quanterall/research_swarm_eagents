%% rse_llm.erl
%% The language model, always through eSE's gate (ese_model): a budget per level (plan,
%% extract, report, cluster), and no answer when it is spent, the model fails or none is
%% set: every caller has a way on without one. Any OpenAI-compatible server.
-module(rse_llm).
-export([ask/4, json/4, model_call/1]).

-define(TRIES, 6).

%% {model, Text} | {no_model, Reason}
%% Key: an iolist that begins with the job's id
ask(Level, [Job | _] = Key, Prompt, Opts) ->
    T0 = erlang:monotonic_time(millisecond),
    R = in_turn(fun() -> ask1(Level, Key, Prompt, Opts) end, 12),
    %% a service without a model has no calls to remember
    _ = rse_cfg:get(llm_url) =/= undefined andalso rse_history:model(Job, Level, iolist_to_binary(Key), Prompt, erlang:monotonic_time(millisecond) - T0, R),
    R.

%% {ok, Object} | {none, Reason}: an answer that is no JSON is asked for once more
json(Level, Key, Prompt, Opts) ->
    case json1(Level, Key, Prompt, Opts) of
        {none, not_json} ->
            json1(Level, Key ++ ["/again"], [Prompt, "\n\nAnswer with one valid JSON object. Inside a text write every double quote as \\\"; one text for each key."], Opts);
        R -> R
    end.

json1(Level, Key, Prompt, Opts) ->
    case ask(Level, Key, iolist_to_binary(Prompt), Opts) of
        {model, A} -> case rse_text:json(A) of {ok, J} -> {ok, J}; error -> {none, not_json} end;
        {no_model, R} -> {none, R}
    end.

%% this minute's calls are spent (llm_per_minute): the next minute has more
in_turn(F, N) ->
    case F() of
        {no_model, budget_exhausted} when N > 1 -> timer:sleep(rse_cfg:get(llm_turn_ms)), in_turn(F, N - 1);
        R -> R
    end.

ask1(Level, Key, Prompt, Opts) ->
    Ref = make_ref(),
    #{sim_ns := Now} = ese_clock:now(),
    Wait = rse_cfg:get(llm_wait_ms),
    ese_model:ask(Level, #{key => iolist_to_binary(Key), prompt => Prompt, sim_ns => Now,
                           %% its turn may be far when many papers are read at once
                           deadline_ms => Wait,
                           opts => Opts}, <<>>, self(), Ref),
    receive
        {model_result, Ref, #{path := no_model, reason := R}} -> {no_model, R};
        {model_result, Ref, #{answer := A}} -> {model, A}
    %% its turn, then the call itself with its tries
    after Wait + ?TRIES * rse_cfg:get(llm_timeout_ms) -> {no_model, timeout}
    end.

%% ese_model's backend; a crash here is the caller's no-model path
model_call(#{prompt := P} = Req) ->
    Model = rse_cfg:get(llm_model),
    Opts = maps:get(opts, Req, #{}),
    Body = json:encode(#{model => rse_text:to_bin(Model), temperature => 0.1, max_tokens => maps:get(max_tokens, Opts, 800),
                         messages => [#{role => user, content => P}]}),
    Auth = case os:getenv(rse_cfg:get(llm_key_env)) of
        false -> []; "" -> [];
        K -> [{"authorization", "Bearer " ++ K}]
    end,
    Url = lists:flatten([rse_cfg:get(llm_url), "/v1/chat/completions"]),
    Ssl = case Url of "https" ++ _ -> [{ssl, httpc:ssl_verify_host_options(true)}]; _ -> [] end,
    Out = post(Url, Auth, iolist_to_binary(Body), Ssl, 1),
    #{<<"choices">> := [#{<<"message">> := #{<<"content">> := A}} | _]} = json:decode(Out),
    true = is_binary(A),
    {A, rse_text:to_bin(Model)}.

%% A busy server (429, 5xx) is asked again after a pause that doubles: the call keeps its place
%% among the node's concurrent ones, so a crowded model gets fewer calls, not more.
post(Url, Auth, Body, Ssl, Try) ->
    case httpc:request(post, {Url, Auth, "application/json", Body},
                       [{timeout, rse_cfg:get(llm_timeout_ms)}, {connect_timeout, 10_000} | Ssl], [{body_format, binary}]) of
        {ok, {{_, 200, _}, _, Out}} -> Out;
        {ok, {{_, C, _}, _, _}} when Try < ?TRIES, C =:= 429 orelse C >= 500 ->
            timer:sleep(rse_cfg:get(retry_base_ms) bsl (Try - 1)),
            post(Url, Auth, Body, Ssl, Try + 1);
        %% said here: the gate only tells its caller that the model failed
        {ok, {{_, C, _}, _, B}} ->
            logger:warning("[rse_llm] the model's server answered ~p: ~ts", [C, rse_text:cut(rse_text:utf8(B), 300)]),
            error({http, C});
        {error, Why} -> logger:warning("[rse_llm] the model's server: ~0P", [Why, 12]), error(no_answer)
    end.
