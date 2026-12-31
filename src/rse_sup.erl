%% rse_sup.erl
%% eSE first; if it ends, everything that works on its entities starts again after it.
-module(rse_sup).
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    W = fun(M) -> #{id => M, start => {M, start_link, []}} end,
    Http = case rse_cfg:get(port) of
        none -> [];
        _ -> [W(rse_users), W(rse_http)]
    end,
    {ok, {#{strategy => rest_for_one, intensity => 5, period => 60},
          [#{id => ese_sup, start => {ese_sup, start_link, []}, type => supervisor},
           W(rse_gate), W(rse_workers),
           #{id => rse_job_sup, start => {rse_job_sup, start_link, []}, type => supervisor},
           W(rse_jobs)] ++ Http}}.
