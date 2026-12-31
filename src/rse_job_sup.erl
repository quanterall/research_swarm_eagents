%% rse_job_sup.erl
%% The running jobs, one process each (rse_job), never restarted here: rse_jobs decides.
%% It owns the tables they share: each job's context for the workers, and the entities
%% and managers each job has in eSE.
-module(rse_job_sup).
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    _ = ets:new(rse_context, [named_table, public, {read_concurrency, true}]),
    _ = ets:new(rse_live, [named_table, public, bag]),
    _ = ets:new(rse_retired, [named_table, public, bag]),
    {ok, {#{strategy => simple_one_for_one, intensity => 5, period => 60},
          [#{id => rse_job, start => {rse_job, start_link, []}, restart => temporary, shutdown => 5000}]}}.
