# research-swarm-eagents

**Ask a research question. Get back a written report in which every source can be looked up.**

Research Swarm is a self-hosted service that searches the scientific literature, map data and the web, reads the best papers in
full, compares them, and writes the result up as a paper with references. It works with a language model of your choice, on your own
hardware if you like, and it does not take the model's word for what it says.

**What you get from one question**

- a report in Markdown, and for a study also a PDF and its LaTeX source;
- every record that was found, as CSV and JSON, with the address each value came from;
- the full history of the work: each request made, each question put to the model and its answer.

**What makes it different**

- **The software checks the model.** A finding is kept only with a quotation that the paper really contains. Figures in the text are
  held against the papers' own tables, each cited sentence is read a second time against its sources, and the finished report goes
  through a last check. One that does not pass is marked `needs_review`, not `done`.
- **Calculations are redone.** The arithmetic and algebra a paper states are worked out again in exact fractions and can be certified by Lean 4.
- **It shows how papers were chosen.** They are taken from the whole period, not only the newest, and the references of the best ones are followed.
- **It behaves on the net.** It follows robots.txt, keeps a pace for each site, and stays within a budget of requests that you set.
- **It can keep watch.** A subject can be looked at again every day, week or month, and the report says what is new.
- **It is built to keep running.** It is written in Erlang/OTP, and a job cut short by a crash or a restart goes on from its files.

**What it is not.** A report is a well-sourced start for a specialist, not a replacement for one. It can be wrong: the checks catch many
faults, not all, so read a report before you rely on it. It reads only openly available texts, and it makes no experiments.
[What can be relied on](docs/guide.md#what-can-be-relied-on) says more.

## How it works

Research Swarm is a domain of [eSE](https://github.com/quanterall/eagent-swarm-engine), the eAgent Swarm Engine: a swarm of units
searches side by side, and the service joins what they collect into one set of records and writes the report.

There are two levels:

1. **`survey`** (the default): search widely, in one region or everywhere, and give back everything found, sorted by how
   well it **matches** the request and how **adequate** (complete, confirmed) each record is.
2. **`study`**: research on one topic. Collect the papers of a period, read the best ones in full, compare them with each
   other and with your own results, and write it up as an arXiv-style paper (PDF, LaTeX, Markdown). The calculations and
   identities the papers state are redone exactly and, with [lean-check](https://github.com/quanterall/erlang-lean4), certified by Lean 4.

For example:
- the contacts of all the hotels in Greece;
- the latest papers about brain-inspired AI;
- next year's conferences on a subject: name, dates, city, website.

Either level can **monitor** its subject for months (`every`, `until`): it looks again each day, week or month, and says what is
new. Several jobs run side by side.

```
 owner ──▶ console, HTTP API ─┐                         ┌─▶ unit: osm "GR tourism=hotel" ─┐
 eAgent instance (tools) ─────┴─▶ job ─▶ plan ─▶ manager ─▶ unit: arxiv "brain inspired"  ├─▶ Safety Validator
                                  ▲      (model or      └─▶ unit: web "... 2027"         ─┘     │ every request
                                  │       rules)                                                ▼
              report.md ◀─ analysis ◀── one set of records ◀── sources ◀── workers: robots.txt, pace, fetch
              records.csv, .json         (joined, each value with its address)
```

- **A unit is an eSE entity:** one line of enquiry (a query to one source, a batch of web sites), with its queue, its
  owner process, and recovery after a crash.
- **A request is an actuation:** each one passes eSE's Safety Validator (`rse_rules`) before it is made: the job's
  requests left, the owner's allowed and denied domains, no private address. No page and no model can ask past it.
- **A job's units have a manager** (`ese_mgr`): start, pause and resume are goals, and a cluster whose requests mostly
  fail opens one incident, with one analysis.
- **The model has a budget** (`ese_model`), and every step has a way on without it.

## A study made with it

[Physics in the Loss or in the Structure](reports/physics-informed-neural-networks/README.md): physics-informed, Hamiltonian and
port-Hamiltonian neural networks compared, from 60 papers read in full ([PDF](reports/physics-informed-neural-networks/paper.pdf)). Its first
draft had errors, and large parts were rewritten by an AI assistant after a check against the papers; no human specialist has reviewed it.

## Running it

Erlang/OTP 27 and rebar3.

```sh
LLM_URL=http://127.0.0.1:8000 LLM_MODEL=my-model SEARXNG_URL=http://127.0.0.1:8080/search tools/run
```

Then open http://127.0.0.1:8470 and sign in with the token in `data/token`, or make an account with `tools/invite NAME admin`.
How a research goes, as a diagram: [docs/guide.md](docs/guide.md#the-process-of-a-research). To open the service to others, with accounts
and a public address: [docs/public.md](docs/public.md). Without `LLM_URL` there is no planning, page reading,
screening or summary: give the parameters yourself, and the report has the counted figures and the records. Without
`SEARXNG_URL` there is no `web` source. A study's PDF needs a pdflatex, on the path or in a docker image (`LATEX_IMAGE`);
`OWN_CATALOG` names the list of your own reports it compares with, a JSON list of `title`, `abstract`, `id`, `date` and `file`. `LEAN_CHECK_URL` is a lean-check
service that certifies the calculations. The other settings: [tools/run](tools/run), [src/rse_cfg.erl](src/rse_cfg.erl).

To keep it running, at boot and after a fall (monitoring for months needs that): `tools/install_service` makes it a systemd
service of the current user, without root. Its settings are in `~/.config/research-swarm/env`, its data in `~/research_swarm_data`;
`systemctl --user status research-swarm` and `journalctl --user -u research-swarm` say how it is.

```sh
T="Authorization: Bearer $(cat data/token)"
curl -H "$T" -d '{"topic": "Contacts of all the hotels in Greece", "kind": "places", "area": "GR",
                  "tags": {"tourism": "hotel"}, "max_records": 20000, "max_requests": 20000}' localhost:8470/api/jobs
curl -H "$T" -d '{"topic": "Physics-informed neural networks for plasma and electric propulsion", "level": "study",
                  "from": "2024-01-01", "read": 20}' localhost:8470/api/jobs
curl -H "$T" -d '{"topic": "Hall thruster lifetime", "kind": "papers", "every": "1w", "until": "2027-06-30"}' localhost:8470/api/jobs
curl -H "$T" localhost:8470/api/jobs/ID              # how it is going; POST .../stop, /pause, /resume, /run, /rewrite, /check
curl -H "$T" localhost:8470/api/jobs/ID/report.md    # and records.csv, records.json; paper.pdf, paper.tex, checks.lean; updates.md
```

The parameters, the sources, how to add one, and what the report does and does not promise: [docs/guide.md](docs/guide.md).

## With eAgent

- **Tools for an instance:** `eagent_ext_research`, an eAgent extension, gives `research_start`, `research_status`,
  `research_report` and `research_updates` to eAgent instances on a node that runs both.
- **PDFs:** with eAgent's modules on the path (`EAGENT_DIR`), PDFs found on the web are read by its `eagent_pdf`.
- **eAgent owners:** units implement `ese_agent`, so eSE can give them eAgent owner agents. Not tried with a running
  eAgent yet, nor are the tools: the tests call them directly.

## Tests

```sh
rebar3 eunit       # everything against a stand-in internet on the loopback: no request leaves the machine
rebar3 xref; rebar3 dialyzer
```

## Running it for others

The public pages in `priv/www/index.html` speak for Quanterall: its name, its contact address, and what it does with a user's data.
Change them before you open a service of your own to others ([docs/public.md](docs/public.md)).

## Licence

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
