# Guide

## The process of a research

```mermaid
flowchart TD
    ask([Your question]) --> check{Request<br/>valid?}
    check -- no --> refuse[Refused, with the reason]
    check -- yes --> plan[Plan: the model fills in what was left open]
    plan --> units[Search units: one for each source and query]
    units --> gate{Request<br/>allowed?}
    gate -- "no: budget spent, domain denied, private address" --> drop[Not made]
    gate -- yes --> sources[(arXiv, OpenAlex, Crossref,<br/>Europe PMC, maps, web)]
    sources --> records[One set of records, each value with its source]
    records --> level{Level?}

    subgraph survey [Survey]
        enrich[Places: look up missing contacts] --> grade1[Grade by match and sort]
        grade1 --> list[Write the summary and the tables]
    end

    subgraph study [Study]
        grade2[Grade each paper against the question] --> follow[Follow the references of the best 16, grade what is new]
        follow --> choose[Choose the best, from the whole period]
        choose --> read[Read the full text and take notes]
        read --> quote{Notes borne out<br/>by the text?}
        quote -- no: next best --> choose
        quote -- yes --> compare[Compare with rivals and your own results]
        compare --> redo[Redo stated calculations]
        redo --> write[Write the paper]
        write --> verify[Check each cited sentence, correct or remove it]
        verify --> final{Last check<br/>clean?}
        final -- yes --> done[Done]
        final -- no --> look[Needs a look by a person]
    end

    level -- survey --> enrich
    level -- study --> grade2
    list --> out([Report, PDF of a study, records])
    done --> out
    look --> out
    out -. "monitored: again each day, week or month" .-> units
```

The model plans, grades, reads and writes; the decisions (the diamonds) are the software's, which holds what the model says against the
sources. Calculations are redone in exact fractions, and certified by Lean where a lean-check service is set.
Without a model the search and the records remain, and the parts it would have written are marked as missing. Each step is
described below: [the request](#a-request), [survey](#level-1-survey), [study](#level-2-study), [what happens](#what-happens).

## A request

Only `topic` is required. What the owner sets is never changed; what is left open the model plans (`area`, `tags`,
`queries`, `fields`, `from`, `to`, `kind`), each value held to the same checks. An unknown or malformed parameter is refused.

| Parameter | What | Default |
|---|---|---|
| `topic` | what to find, in a sentence | required |
| `level` | `survey` or `study`, below | `survey` |
| `sort` | the records by `match`, `date` or `name` | `match` |
| `kind` | `places`, `papers` or `web` | planned |
| `sources` | of `osm`, `arxiv`, `openalex`, `crossref`, `europepmc`, `web` | the kind's |
| `area` | places: `GR`, `GR-M`, or a name in a country, `Crete, GR`; web: any region, in words. Left out of a web survey: everywhere | planned |
| `tags` | places: OpenStreetMap tags, `{"tourism": "hotel"}` | planned |
| `queries` | papers, web: up to 20; papers: `neural network AND plasma` wants both phrases | planned, else the topic |
| `start_from` | papers: up to 50 to start from, each a DOI, an arXiv number or an address that has one, below | none |
| `fields` | web: what to extract for each item | planned |
| `from`, `to` | papers: dates, `YYYY-MM-DD` | none |
| `max_records` | collecting ends there | 1000 |
| `every` | look again that often: `6h`, `1d`, `2w`, `1m` (hours, days, weeks, months), below | once |
| `until` | with `every`: the last day, YYYY-MM-DD | until stopped |
| `max_requests` | requests in all (with `every`: per round), retries included; robots.txt is not counted | 500 |
| `max_units`, `parallel` | units per phase; requests at once per unit | 20, 3 |
| `pages` | web: pages of search results per query | 2 |
| `allow`, `deny` | domains (with their subdomains) pages may be read from | all, none |
| `enrich` | read places' own sites for a missing e-mail address | true |
| `read` | study: papers to read in full, 1 to 60 | 20 |
| `own` | study: your own results, up to 10 `{"title", "text", "url"}` | none |
| `compare` | study: compare with `own` and the catalogue of your reports | true |
| `catalog` | study: look in that catalogue at all; always false for an account that is no administrator's | true |
| `verify` | study: redo the calculations and identities the papers state, below | true |
| `authors` | study: the paper's authors | "eAgent research swarm" |
| `language`, `instructions` | the report's language, and what it should look at | English |

## Level 1: survey

Every record gets two figures, 0 to 100, and the list is sorted by the first, then the second:

- **`match`**: how well it answers the request. The model grades papers and web items: 100 is what was asked for, 67 about it
  in part, 33 touches it, 0 off the topic (kept, last, with the model's reason in `excluded`). Without a model: the share of the request's words it has. Places are
  found by exact map tags, so all have 100 and `adequacy` decides.
- **`adequacy`**: how usable it is, counted: up to 80 for the fields such a record should have (a place: e-mail, phone,
  web site, street, city; a paper: authors, date, venue, DOI, abstract; a web item: your `fields`), 20 for a second source.

## Level 2: study

1. **Collect** the papers of the period (`from`, `to`) and **grade** them, as in a survey. Papers named in `start_from` are
   taken whatever their date, count as on the topic and are read first; the papers they cite, and those that cite them, are
   asked of Semantic Scholar and held to the period and the grading like the rest. One that no index has is named in the report.
   The report explains the grades and has a table from the papers found to the papers cited.
   Then the references of the 16 best papers are asked of Semantic Scholar, once, held to the period and graded like the rest: the works a
   field rests on often lack the words that were searched for. They may add up to a tenth of `max_records`, at least 200.
   The model grades up to 3000 records; of more, those first that have the most of the request's words.
2. **Read** the best `read` of them in full, where the text is open: Europe PMC, arXiv, or the PDF OpenAlex names. Up to a quarter of the
   places go first to papers that two or more of the best 16 cite, unless graded off the topic. Of papers with the
   same grade, those the model graded come before those that only have the request's words; then they are taken in turn from up to eight
   equal parts of the period (none under three months), the most cited of each first, so that neither the newest nor the oldest fill the list. When some
   cannot be read, the next best are, in up to five rounds. The model notes each paper's question, approach, data, findings
   and limits; a finding is kept only with a quotation that the paper's text really has.
3. **Compare with your own results**: the works in `own`, and those in the catalogue (`OWN_CATALOG`) that the model finds
   similar, read from their PDFs. A table of published against ours, with a verdict for each row, then an assessment.
4. **Write** the paper: abstract, introduction, selection, analysis by theme, the studies side by side, agreement and
   gaps, directions and perspectives, what can be implemented now (only what a paper read in full bears out), limitations, conclusion, the comparison with our own results as an appendix, references (each marked as read in full or abstract only).

Each cited sentence is read a second time by the model against the notes and quotations of just the papers it cites, and corrected or
removed when they say otherwise. What else is checked in the prose: citations must exist, and a sentence with a figure that the papers it cites do not have is
removed, as is one about "all" or "none" of the papers, since most are known by their
abstracts, and one that names an author who did not write the paper it cites. The paper says how many were. What is not: whether a sentence reads its source rightly. It is a preprint for a
specialist to review, and says so. It reviews and compares; it makes no experiments.

### Figures and their conditions

A right figure given to the wrong model size, hardware or baseline makes a convincing false sentence. So each paper read
in full also gives a list of **results** (`study.results` in `records.json`), each figure with what it holds for: the method and
its size, precision, data, hardware, measured or estimated, static power, the baseline and its figure, and the words quoted.

- **Kept by software, not by the model's word:** the quotation is in the paper and the figure stands by it. A size that does not stand by
  the figure is left out ("not stated"), as are hardware or data the paper never names. Energy or speed called measured is put down as
  estimated when the text beside it speaks only of an estimate.
- **In the prose**, a sentence that joins such a figure with another size, or calls an estimate measured, goes back to the
  model to be put right and is removed if it still does. Where one reference stands for several papers this cannot be told.
- **Published versions:** for a preprint that a journal has published, the published abstract is asked for, and the paper lists
  the figures that are only there. The journal's full text is not read unless it is open.
- **A last look** by software (`rse_proof`): a part left empty is asked for once more, and else says so; names listed twice
  in a row and sentences said twice go. The PDF writes "[non-Latin text]" for scripts its fonts lack; `report.md` has them as they are.

- **A baseline of another precision** (INT8 "within 0.42 points of FP32", when it was of another INT8) is pointed out to the second reading, which decides.

Not caught: a result the model did not list, a wrong baseline or precision that the second reading lets pass, and what is only in a figure's image.

arXiv asks for 15 seconds between pages, and that is kept to: 20 papers take five minutes to fetch, and the model's reading
comes on top. Headings are in English whatever the `language`; a paper in a Cyrillic language needs a LaTeX with T2A fonts.
Your own reports are sent to the language model you set, and nowhere else.

### What is proved

The calculations a text states ("26 of 31 cells, 83.9%", "17,000 times faster") and the algebraic identities in it are redone,
for the papers read in full and for your own works. The model only points at them, as an expression in digits, names and
`+ - * / ^ ( )`, with a quotation; one whose numbers or quotation are not in the text is dropped. `rse_formal` computes it in
exact fractions, writes it as a Lean 4 statement, and [lean-check](https://github.com/quanterall/erlang-lean4) says whether
Lean's kernel accepts the proof. The results are a table in the paper, and `checks.lean`, to be checked by anyone.

| Result | Meaning |
| --- | --- |
| holds | the printed numbers give the printed result, to its last digit; or the two sides of an identity are equal |
| holds within rounding | not from the printed numbers, but from numbers that round to them; this one is computed, not certified |
| differs | they do not: an error in the paper, or the model took the wrong numbers. Look it up before you conclude |
| no proof found | the sides of an identity were equal at every point tried, and nothing proved it |

- **What a proof means:** the stated result follows from the stated numbers. Not that a measurement is right, that an experiment
  shows what its authors say, or that the statement is what the sentence meant. Most claims of an empirical paper cannot be
  put in this form. Integrals, derivatives, limits and logical arguments in prose are not tried.
- **To have it:** `LEAN_CHECK_URL`, and the token in `LEAN_CHECK_TOKEN` or `LEAN_CHECK_TOKEN_FILE`, the same as eAgent's. eAgent's
  `examples/formal-check` has a lean-check container with an HTTP front; it needs about 3 GB of memory. Without it the
  calculations are still redone in exact fractions, and the paper says that none is certified.
- **[PQCF](https://github.com/quanterall/pqcf)** is optional (`PQCF_DIR`, a folder with its compiled modules; its Rust part is not needed): a
  polynomial identity that Lean's own tactics leave open is tried with PQCF's certificate, which Lean then checks.
- **Other provers** (Z3, cvc5, Coq, Isabelle) are not used: for arithmetic and algebra they add nothing to Lean, whose small
  kernel checks every proof. An SMT solver would be of use for systems of inequalities and finite logical conditions.

## Monitoring, for months

With `every`, a job of either level is run again and again, in **rounds**, until the day `until` or until you stop it. "From" and
"to" are about when a paper was published; `every` and `until` are about when to look.

- **What is new** is in `updates.md`, a section per round, newest first: the records first seen in that round, and values that
  the same address now gives differently (a hotel's new e-mail). It is counted, not written by the model. The report is
  written again when something is new; as it was after each round it is in `rounds/N/`.
- **What is asked:** for papers, those published since the last complete round less 60 days (`overlap_days`: indexes are
  late); for places and the web, everything again. `max_records` and `max_requests` are per round. A study reads up to
  `read` of the new papers in full each round, and writes the paper from the best of all of them.
- **When a source fails**, the round says it is incomplete, and the next one asks from the same day again. A round that breaks
  off is taken up at the next due time, and what it had found still counts as new.
- **Between rounds** the job is `waiting`: only files, no place among the running jobs. The service may be restarted; a round
  missed meanwhile is run once when it is back. So the service itself has to be kept running: `tools/install_service` does that with systemd.
- **By hand:** `POST /api/jobs/ID/run` starts the next round now; `pause`, `resume` and `stop` as for any job.

Not seen: that something has **disappeared** (a closed hotel stays in the records), and a changed e-mail that came from a
place's own site, which is read only while the address is missing. A web page's values are read by the model, so a
"changed" value there may be only its wording. The searches are planned once, in the first round. No message is sent:
look at the console, `updates.md`, or ask through eAgent (`research_updates`).

## Several at once

Up to `max_jobs` jobs (`MAX_JOBS`, 4) run side by side, the others wait in order. They share the pace kept to each host, the
requests in progress (`workers`) and the calls to the model, so more jobs do not press harder on any site: jobs on
the same sources mostly wait for each other, jobs on different ones do not.

## What happens

1. **Plan.** The model fills in what is open. A region is given by name, never by a code from the model's memory.
2. **Collect.** One unit per source and query. The units draw on one pot of requests. A passing failure (429, 5xx, a
   timeout) is tried again later, at a mirror when the source has one.
3. **Enrich** (places). Sites of places without an e-mail address: the first page, then up to two "contact" pages.
   (A study ranks and reads here instead.)
4. **Report.** The records are graded and sorted; what is off the topic (`on_topic`) stays in them, last, and out of the
   summary. Then the figures, the summary, the table, and how it was collected.

Files, in `data/jobs/ID`: `job.json`, `records.log`, `records.json`, `records.csv`, `report.md`, `history.jsonl`, `history.md`, `model/`, and for a study `paper/paper.tex`, `paper.pdf` and `checks.lean`; for a monitored job `updates.md`, `rounds.log`, `rounds/N/`. A job cut short by a restart
goes on: finished units are not run again, the others start over, with a fresh pot of `max_requests`.

## Writing a report again

`POST /api/jobs/ID/rewrite` (in the console: "Write the report again") writes the report of a finished job anew from what the job has,
for instance after the service was improved. Nothing is searched and no paper is fetched; the text of the papers read is in the
job's history. The report before is kept in `earlier/N/`. Not for monitored jobs: they write theirs again each round.

## The history of a job

How each job was done is kept beside its results, to look at and analyse later. Nothing in it is ever deleted by the service.

- `history.jsonl`: a line for each thing as it happened: each run and change of state (with the plan and the notes), the owner's
  orders, every request (address, outcome, new records, time, which attempt) and every call to the model (step, time, sizes).
- `model/`: each question put to the model, whole, with its answer (`zcat model/NAME.json.gz`). For a study that includes the text of
  the papers read: keep it to yourself.
- `history.md`: the same to read: the steps and how long each took, requests by source, the model's calls by step, what failed
  and why. Over HTTP (`GET /api/jobs/ID/history.md`, `history.jsonl`) and in the console, also while the job runs.

## A method beside its strongest competitor

Of each paper read in full, a study keeps the comparisons the paper itself makes: the rows of its tables and of its running text, each
only when the figure stands by its name there. From these the software, not the model, works out which other method is the strongest,
by how much, and whether the power counted is total, dynamic or only computed. They are used three times: the model has them
when it writes; a sentence is corrected or taken out when it gives a method another's figure, a factor to the wrong competitor, or a win
to the one that lost; and the paper has a table of them. Which rows are compared, and which are the paper's own, is the model's reading.

A method said to beat another must have the better figure in a table with both, and "the strongest baseline" must be the strongest: an oracle or
upper bound is a ceiling, and the paper's own method without a part is no competitor. This sees only sentences whose paper is known.
The text is also held against these tables sentence by sentence (`rse_claims`): who is said to win in which quantity, figures set side by side
("2.7 vs 6.5 mJ"), a gain called a drop, or taken against the wrong precision, and ranges of factors. In a sentence about several papers each
part is held against its own paper. Where a paragraph tells of a gain in energy and not that another method in the same paper needs less, or
what the authors concede themselves ("not competitive with GPU systems for ..."), the software adds a sentence that says so. Which papers have only estimates of
energy, and how many were read in full, is counted, not written by the model. Power read from an FPGA tool's report is "from synthesis", not measured.
An energy counts as measured only on a device that is named (on a GPU, only when the paper says how its power was read), and as total only when the paper
speaks of static, idle or total power. A sentence that begins with "Its ..." is held against the paper the sentence before it is about.
A number that a paper gives a method in its own list of references ("Garl-TTC [25]") is taken out: in the study's list it is another paper.
What no table of the paper has, these checks cannot find.

## How a paper is trained, and what it ran on

Of each paper read in full the model names the learning rule (surrogate gradients, a straight-through estimator, adjoint, gradients through spike
times, gradient-free, local plasticity, conversion, ordinary backpropagation) and what its networks ran on (a chip, an FPGA, a device, synthesis only,
no hardware, or only planned), each with the paper's own words (`rse_traits`). One is kept only when the words are in the paper and speak of it,
and of its own networks: not "SNNs have shown ... with surrogate gradients", nor a "surrogate prediction", which trains nothing. The study has a
table of them, and its sentences are held against them: "avoids gradients" of a paper that propagates them, "simulation only" of one that ran on an FPGA,
"only [27] runs on Loihi 2" when another did too. A figure is not put down to a device that nothing has run on yet.

Where a paper was read as a preprint and the published abstract gives another gain of the same kind (28 times less energy, not 10), the software says so
beside it (`rse_published`), and the table of versions has the words, not only the number.

The model takes up what fits its themes and is silent on the rest, often on what speaks against them. So the papers read in full that neither the analysis nor the
gaps cite are given to it once more, alone, and what it says of them stands under "What else the papers show". Those still left out are named under Limitations.
That part is to tell of the papers, not to review the analysis: a clause such as "a limit the analysis overlooks" is taken out (`rse_whole`), and papers still left out are asked for once more.

When a study is summed up, its first theme draws the most. So the model gets the names of all themes, and is asked afterwards which of them the abstract and the conclusion do not speak of;
those parts, and a title that is only the name of one theme, are then written once more.

## The last check

When a study's report is written, it is read once more as it lies there (`rse_final`): every section, also the abstract, the recommendations and the
comparison with your own work. Looked for are the faults above; references that are not in the list; counts that are not the records' own; parts that were not written;
headings with nothing under them or cut short; sentences said twice, or again in other words within one section; sentences that argue with the report; a title that names one
theme of several; gains that a published version has replaced; and papers read in full that the text never
speaks of, when they are more than a quarter. When something is found, the job ends as
**`needs_review`**, not `done`, and `review` in the job (in the console: under its buttons) says what and where. The report can be read all the same.

You may put `report.md` right by hand and have it checked again: `POST /api/jobs/ID/check` (in the console: "Check the report again"). That writes nothing in the
report, and does not make a new PDF: `paper/paper.tex` is a file of its own, to be changed too. A report that passes is free of what these checks know, no more: it is still to be read.

## What can be relied on

- **Every record has its sources,** and `evidence` in records.json gives the address each value came from.
- **Figures are counted** from the records, not written by the model.
- **Web items:** the model's value is kept only if the page's text has it (`summary` is its own words). That stops
  invented values, not a true value put with the wrong item.
- **The summary** is the model's, from the 60 best matches at most, and says so. Citations of rows that do not exist are removed;
  whether a cited row supports the sentence is for the reader to check.
- **"All" means all that the sources have.** OpenStreetMap does not have every hotel, nor every hotel's contacts. The figures
  show how many records have each field, and the method table what failed or was not asked.

## Manners and the law

- One request a second to a host (3.1 s for arXiv's index, 15 s for its papers); `Retry-After` is kept to; robots.txt is followed for every page.
- Set `USER_AGENT` with a contact address before anything large. The public Overpass servers are for small use: for
  whole countries often, run your own and set `overpass_urls`.
- OpenStreetMap's data are under the ODbL: say where they are from (the report does), and share a derived database alike.
- Contact details may be personal data (the GDPR), and unsolicited e-mail is regulated. What the records are used for is
  the owner's responsibility.

## Adding a source

A module with `rse_source`'s two callbacks, `start/1` (the first requests) and `handle/3` (an answer into records and further
requests), its name in `rse_source`, and its units in `rse_plan:units/1`. `rse_src_arxiv` is a small example. A source never
fetches: it returns tasks, and the rules, the pace and the retries are the same for all.

## Not there yet

Sources behind a login or needing JavaScript; OCR; messages when something new is found; several nodes; a second factor at
sign-in, and deleting a research from the pages ([public.md](public.md)).
