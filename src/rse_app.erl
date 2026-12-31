%% rse_app.erl
%% Starts eSE with research as its domain, and the service on top of it.
-module(rse_app).
-behaviour(application).
-export([start/2, stop/1]).

start(_Type, _Args) ->
    Llm = case rse_cfg:get(llm_url) of
        undefined -> #{per_sim_minute => 0, concurrent => 0, queue => 0};
        _ -> #{per_sim_minute => rse_cfg:get(llm_per_minute), concurrent => rse_cfg:get(llm_concurrent), queue => 500}
    end,
    %% what the domain decides, then what a node's own configuration may have set already
    [application:set_env(ese, K, V) || {K, V} <- [{entity, rse_unit}, {safety_rules, rse_rules}, {agent, rse_unit},
                                                   {model_backend, {module, rse_llm}},
                                                   {model_budget, #{plan => Llm, extract => Llm, report => Llm,
                                                                    cluster => Llm}}]],
    [application:set_env(ese, K, V) || {K, V} <- [{partitions, 8}, {metrics, false}],
                                       application:get_env(ese, K) =:= undefined],
    rse_sup:start_link().

stop(_) -> ok.
