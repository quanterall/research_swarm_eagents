%% rse_history.erl
%% How a job was done, kept for later: the course of the work, beside its results.
%%
%%   history.jsonl   a JSON line for each thing that happened, as it happens, never rewritten:
%%                   run, status, order, request (address, outcome, what it gave, time), model (step, time, file)
%%   model/*.json.gz every question put to the model, whole, with its answer
%%   history.md      the same to read: the steps with their times, the requests by source, the
%%                   model's calls by step, what failed; made anew when the job ends or rests
%%
%% Keeping it never stands in the work's way: what cannot be written is said in the node's log.
-module(rse_history).
-export([add/3, model/6, request/6, text/1, paper/2, answer/2, failed/2]).

add(Job, Event, M) ->
    safe(Job, fun(Dir) -> line(Dir, M#{event => Event}) end).

line(Dir, M) ->
    %% one write to the end of the file: lines of several processes do not mix
    ok = file:write_file(filename:join(Dir, "history.jsonl"), [json:encode(M#{at => now_()}), "\n"], [append]).

now_() -> list_to_binary(calendar:system_time_to_rfc3339(erlang:system_time(second), [{offset, "Z"}])).

request(_Job, _Src, _Url, _Ms, _Attempt, {retry, _, host_busy}) -> ok;          %% nothing was asked
request(Job, Src, Url, Ms, Attempt, Outcome) ->
    R = case Outcome of
        {ok, New, Next} -> #{outcome => ok, new => New, next => length(Next)};
        {retry, After, Why} -> #{outcome => retry, why => rse_text:to_bin(Why), again_in_ms => After};
        {error, Why} -> #{outcome => failed, why => rse_text:to_bin(Why)}
    end,
    add(Job, request, R#{source => source(Src), url => Url, ms => Ms, attempt => Attempt}).

source(Src) -> lists:last(binary:split(atom_to_binary(Src), <<"rse_src_">>)).

%% Result as rse_llm:ask/4 gives it
model(Job, Level, Key, Prompt, Ms, Result) ->
    safe(Job, fun(Dir) ->
        Name = iolist_to_binary([rse_text:cut(re:replace(step(Job, Key), <<"[^A-Za-z0-9]+">>, <<"-">>, [global, {return, binary}]), 80), "-",
                                 integer_to_list(erlang:system_time(microsecond)), ".json.gz"]),
        File = filename:join([Dir, "model", Name]),
        ok = filelib:ensure_dir(File),
        {Out, Answer} = case Result of {model, A} -> {#{outcome => ok}, A}; {no_model, R} -> {#{outcome => no_answer, why => rse_text:to_bin(R)}, null} end,
        ok = file:write_file(File, zlib:gzip(json:encode(#{key => Key, level => Level, model => rse_text:to_bin(rse_cfg:get(llm_model)), prompt => Prompt, answer => Answer}))),
        line(Dir, Out#{event => model, step => step(Job, Key), ms => Ms, prompt_bytes => byte_size(Prompt), answer_bytes => case Answer of null -> 0; _ -> byte_size(Answer) end,
                       file => <<"model/", Name/binary>>})
    end).

step(Job, Key) -> N = byte_size(Job) + 1, case Key of <<_:N/binary, S/binary>> -> S; _ -> Key end.

safe(Job, F) ->
    Dir = rse_job:dir(Job),
    try filelib:is_dir(Dir) andalso F(Dir), ok
    catch C:E -> logger:warning("[rse_history] ~s: not kept: ~0P", [Job, {C, E}, 20]), ok end.

%% The text of a paper read in full, as the model was given it: {ok, Text} | error
paper(Job, Url) ->
    try
        [#{<<"prompt">> := P} | _] = kept(Job, [<<K/binary, Url/binary>> || K <- [<<"evidence/">>, <<"read/">>]], [<<"ok">>, <<"no_answer">>]),
        [_, R] = binary:split(P, <<"<paper>\n">>),
        {Page, <<"\n</paper>">>} = split_binary(R, byte_size(R) - 9),
        {ok, Page}
    catch _:_ -> error end.

%% The model's last answer at a step: {ok, Text} | error
answer(Job, Step) ->
    try [#{<<"answer">> := A} | _] = kept(Job, [Step], [<<"ok">>]), true = is_binary(A), {ok, A} catch _:_ -> error end.

%% Did the model's server fail at a step, all its tries spent, or refuse it? It is not asked again.
failed(Job, Step) ->
    try [_] = kept(Job, [Step], [<<"no_answer">>], [<<"model_failed">>]), true catch _:_ -> false end.

%% the calls of these steps, the last of them, if there is one
kept(Job, Steps, Outcomes) -> kept(Job, Steps, Outcomes, any).
kept(Job, Steps, Outcomes, Whys) ->
    Dir = rse_job:dir(Job),
    {ok, B} = file:read_file(filename:join(Dir, "history.jsonl")),
    Fs = [F || L <- lists:reverse(binary:split(B, <<"\n">>, [global])), binary:match(L, <<"\"model\"">>) =/= nomatch,
               #{<<"step">> := S, <<"file">> := F, <<"outcome">> := O} = E <- entry(L), lists:member(S, Steps), lists:member(O, Outcomes),
               Whys =:= any orelse lists:member(maps:get(<<"why">>, E, none), Whys)],
    [begin {ok, Z} = file:read_file(filename:join(Dir, F)), json:decode(zlib:gunzip(Z)) end || F <- lists:sublist(Fs, 1)].

%% -- to read ------------------------------------------------------------------------------

text(Job) ->
    case file:read_file(filename:join(rse_job:dir(Job), "history.jsonl")) of
        {ok, B} -> {ok, iolist_to_binary(md(Job, lists:append([entry(L) || L <- binary:split(B, <<"\n">>, [global]), L =/= <<>>])))};
        _ -> error
    end.

%% (the last line may be cut short)
entry(L) -> try json:decode(L) of #{<<"event">> := _, <<"at">> := _} = M -> [M]; _ -> [] catch _:_ -> [] end.

md(Job, Es) ->
    Is = fun(K) -> [E || #{<<"event">> := X} = E <- Es, X =:= K] end,
    Rs = Is(<<"request">>), Ms = Is(<<"model">>),
    ["# How research ", Job, " was done\n\nTimes are UTC. Every line of it: `history.jsonl`; the model's questions and answers in full: `model/`.\n",
     [["\n", rse_text:to_bin(N), "\n"] || #{<<"note">> := N} <- Es],
     "\n## Course\n\n| When | What | Lasted | Records |\n|---|---|---|---|\n", course([E || #{<<"event">> := K} = E <- Es, K =:= <<"status">> orelse K =:= <<"run">> orelse K =:= <<"order">>], Es),
     [["\n## Requests\n\n| Source | Asked | Answered | New records | Put off | Failed | Mean seconds |\n|---|---|---|---|---|---|---|\n",
       [begin
            N = fun(O) -> integer_to_list(length([1 || #{<<"outcome">> := X} <- L, X =:= O])) end,
            row([S, integer_to_list(length(L)), N(<<"ok">>), integer_to_list(sum(<<"new">>, L)), N(<<"retry">>), N(<<"failed">>), mean(L)])
        end || {S, L} <- group(fun(#{<<"source">> := S}) -> S end, Rs)]] || Rs =/= []],
     [["\n## Model\n\n| Step | Calls | Without answer | Seconds in all | Mean seconds | Read, kB | Written, kB |\n|---|---|---|---|---|---|---|\n",
       [row([S, integer_to_list(length(L)), integer_to_list(length([1 || #{<<"outcome">> := <<"no_answer">>} <- L])), integer_to_list(sum(<<"ms">>, L) div 1000), mean(L),
             integer_to_list(sum(<<"prompt_bytes">>, L) div 1000), integer_to_list(sum(<<"answer_bytes">>, L) div 1000)])
        || {S, L} <- group(fun(#{<<"step">> := S}) -> hd(binary:split(S, <<"/">>)) end, Ms)]] || Ms =/= []],
     [["\n## What failed\n\n", [["- ", cell(W), ": ", integer_to_list(length(L)), "; ", lists:join(", ", [cell(U) || #{<<"url">> := U} <- lists:sublist(L, 5)]),
                                 [", ..." || length(L) > 5], "\n"] || {W, L} <- group(fun(#{<<"why">> := W}) -> W end, Failed)]]
      || Failed <- [[E || #{<<"outcome">> := <<"failed">>, <<"why">> := _} = E <- Rs]], Failed =/= []]].

%% each step until the next; the last, until the last thing known
course([], _) -> [];
course(Steps, Es) ->
    Ends = [T || #{<<"at">> := T} <- tl(Steps)] ++ [maps:get(<<"at">>, lists:last(Es))],
    [row([T, case E of #{<<"event">> := <<"run">>, <<"run">> := N} -> ["run ", rse_text:to_bin(N), " began"]; #{<<"order">> := O} -> ["its owner: ", O]; #{<<"status">> := St} -> St; _ -> "" end,
          case E of #{<<"event">> := <<"status">>} -> lasted(T, End); _ -> "" end, rse_text:to_bin(maps:get(<<"records">>, E, <<>>))])
     || {#{<<"at">> := T} = E, End} <- lists:zip(Steps, Ends)].

lasted(A, B) ->
    S = calendar:rfc3339_to_system_time(binary_to_list(B)) - calendar:rfc3339_to_system_time(binary_to_list(A)),
    io_lib:format("~b:~2..0b:~2..0b", [S div 3600, S rem 3600 div 60, S rem 60]).

group(F, L) -> lists:sort(fun({_, A}, {_, B}) -> length(A) >= length(B) end, maps:to_list(maps:groups_from_list(F, L))).
sum(K, L) -> lists:sum([maps:get(K, E, 0) || E <- L]).
mean(L) -> io_lib:format("~.1f", [sum(<<"ms">>, L) / 1000 / max(1, length(L))]).
row(Cs) -> ["|", [[" ", cell(iolist_to_binary(C)), " |"] || C <- Cs], "\n"].
cell(B) -> re:replace(rse_text:cut(B, 200), <<"[|\\n<>`]+">>, <<" ">>, [global, {return, binary}]).
