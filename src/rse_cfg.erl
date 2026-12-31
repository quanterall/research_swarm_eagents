%% rse_cfg.erl
%% The service's settings (app env `rse`) and their defaults, in one place.
-module(rse_cfg).
-export([get/1]).

get(K) -> application:get_env(rse, K, default(K)).

default(data_dir) -> "data";
default(port) -> 8470;
default(ip) -> {127, 0, 0, 1};
default(token) -> undefined;                    %% undefined: made at first start, in <data_dir>/token
%% for others than the operator (docs/public.md)
default(public_url) -> undefined;               %% "https://research.example.org": the address people use; undefined: only the local network
default(trusted_proxies) -> [<<"127.0.0.1">>];  %% whose X-Forwarded-For is believed
default(session_idle_s) -> 2 * 3600;
default(session_max_s) -> 12 * 3600;
default(audit_months) -> 6;
%% of each account that is no administrator's: jobs queued or at work, jobs waiting to look again, jobs begun in 24 hours, and what one may ask for
default(user_limits) -> #{active => 2, watching => 2, per_day => 10, watch_days => 92,
                          max_requests => 2000, max_records => 5000, read => 30, max_units => 20, parallel => 3, pages => 3};
default(step_ms) -> 1000;                       %% eSE's clock: how often units propose requests
default(workers) -> 24;                         %% requests in progress on the node, all jobs together
default(watch_tick_ms) -> 20_000;                %% how often the monitored jobs' due times are looked at
default(overlap_days) -> 60;                   %% a monitored job asks for papers this much older than its last round
default(max_jobs) -> 4;                         %% jobs running at once
%% what the collector calls itself; an operator should add a contact address of their own
default(user_agent) -> "research-collector/0.1";
default(allow_private) -> false;                %% pages on private addresses (tests only)
default(max_body) -> 25_000_000;
default(host_interval_ms) -> 1000;              %% between two requests to one host
default(host_intervals) -> #{<<"export.arxiv.org">> => 3100, <<"arxiv.org">> => 15_000, <<"api.semanticscholar.org">> => 3000};   %% as each asks
default(retry_base_ms) -> 5000;                 %% doubled at each attempt
default(max_attempts) -> 4;
%% the language model: any OpenAI-compatible server; undefined: every step's no-model path
default(llm_url) -> undefined;                  %% "http://127.0.0.1:8000" (without /v1)
default(llm_model) -> <<"default">>;
default(llm_key_env) -> "RSE_LLM_KEY";          %% the environment variable that holds its key
default(llm_wait_ms) -> 4 * 3_600_000;             %% in line for the model, before a caller goes on without it
default(llm_timeout_ms) -> 600_000;             %% a long section from a busy model takes minutes
default(llm_concurrent) -> 4;
default(llm_per_minute) -> 60;
default(llm_turn_ms) -> 15_000;                 %% a call over that number is tried again after so long
%% the sources
default(searxng_url) -> undefined;              %% a SearXNG with its JSON format on; undefined: no web source
default(overpass_urls) -> ["https://overpass-api.de/api/interpreter",
                           "https://overpass.private.coffee/api/interpreter",
                           "https://overpass.kumi.systems/api/interpreter"];
default(arxiv_url) -> "https://export.arxiv.org/api/query";
default(openalex_url) -> "https://api.openalex.org/works";
default(openalex_key_env) -> "RSE_OPENALEX_KEY";
default(crossref_url) -> "https://api.crossref.org/works";
default(europepmc_url) -> "https://www.ebi.ac.uk/europepmc/webservices/rest/search";
default(semanticscholar_url) -> "https://api.semanticscholar.org/graph/v1/paper";   %% what a given paper cites, and what cites it
%% full texts, for a study
default(europepmc_fulltext_url) -> "https://www.ebi.ac.uk/europepmc/webservices/rest";
default(arxiv_site) -> "https://arxiv.org";
%% a study's paper
default(own_catalog) -> undefined;              %% a JSON list of the owner's own reports (title, abstract, id, date, file)
%% proof checking: lean-check's HTTP front (its token: LEAN_CHECK_TOKEN or LEAN_CHECK_TOKEN_FILE, as eAgent's)
default(lean_url) -> undefined;                 %% "http://127.0.0.1:8530"; undefined: calculations are redone, not certified
default(lean_timeout_ms) -> 60_000;            %% for a dozen calculations, or for one identity
default(lean_pause_ms) -> 10_000;
default(latex) -> auto;                         %% auto: pdflatex on the path; {docker, Image}: in that image; none: no PDF
default(authors) -> [<<"eAgent research swarm">>].
