---
kind: reference
lists: bidamas/*/, bidamas/shinchoku/*/
checked: 2027-01-01
---
# The bidama name ledger

Every bidama and level in this repository has a row here, carried from pleme-io/blue's `bidamas/NAMES.md` when the bidama moved.

## Moved names

| bidama | old | new | since |
|---|---|---|---|
| `shinchoku` | `load_and_cores` | `shisutemu::load_and_cores` | 0.1.1 |
| `shinchoku` | `run_capture` | `shisutemu::run_capture` | 0.1.1 |

## The ledger

| name | kanji | gloss | swept | verdict | note |
|---|---|---|---|---|---|
| `shinchoku` | 進捗 | progress — operational probes that judge by progress over a window, never by a single reading: `progress` (timestamped counter samples to moving{rate} / stalled{since} / blind{why}, a failed sample blind), `gh_budget` (gh api rate_limit as typed buckets), `agents_allowed` (how many more agents may start, the thresholds settei settings), `job_from_cronjob` (a batch/v1 Job rendered from a CronJob's jobTemplate, for engenho which takes no protobuf Job), `reconcile_liveness` (an InfrastructureTemplate read twice through k-ryn: moving / stalled / queued-behind / blind / settled) | 2026-10-21 | KEEP_WITH_NOTE | The plain noun for the subject (進捗 = progress of work, as in 進捗確認, a progress check). Swept 2026-10-21 with firing controls (`shikumi` 1,831 files `--no-ignore`, `caixa` 138 repo dirs): `shinchoku` and 進捗 0 content hits, 0 repo dirs, 0 design docs, 0 `keywords.tlisp` rows. `kehai` (気配, a sign of presence) was the alternative and is also clean, but teaches presence, not progress. **Adjacent in the distribution:** `shinsuu` (進数) shares 進 and the `shin` onset; the second morpheme differs (choku/suu) and neither is a substring of the other. The fleet's `shinka` (進化) and `shinryu` share the onset only. Replaces the Python probes of 2026-10-21 (receipts: `reference_progress_not_cpu_proves_liveness`, `reference_parallel_agents_exhaust_gh_rate_limit`, `reference_engenho_job_from_cronjob_needs_json_apply`). |
| `shinchoku/genjou` | 現状 | the present state — one question put to its source and answered with source and time: `state` reads each target once (yes, no, not known), `wait` repeats the same reading until it is done, failed or not known, with an end and a sign of life | 2026-12-31 | KEEP | The plain noun for how things stand now (現状確認, checking the present state). Swept 2026-12-31 over `.b`, `.md`, `.nix`, `.tlisp` and `.rs` with `--no-ignore` and a firing control (`machi` 3): `genjou` 0. `jijitsu` (事実, a fact) was as clean, but a fact has no time. |
| `shinchoku/road` | 道 | the way to one wish — a list of steps, each with a proof and needs, asked one step at a time: `next`, `show`, `check` (the laws), `render` (the page); the state is worked out at each call, a proof that cannot be read is not known | 2026-12-31 | KEEP | The plain word for the subject and the word of its command, `shinchoku road`. `blue arika word road` and `michi` name no word (control `cycle` finds `gurafu::cycle`). `michi` (道) says the same with a reader one step further from the command. Not `kouteihyou` (工程表, the plan of blue's own units): there a status is typed into the ledger, here it is only read. |
| `shinchoku/rinen` | 理念 | the guiding idea — why a project goes the way it goes: its beliefs and its words, each with evidence, days and every text it ever had; `why show`, `changed`, `old`, `check` (the laws), `render` (the page and the lock that refuses a rewritten history) | 2027-01-01 |
| `shinchoku/tokens` | tokens | what work with a model costs and which waste is in it, read from the transcripts of Claude Code: calls, context, price by parts, waits, and seven wastes by rule with the one remedy each, the three dearest first | 2026-12-31 | KEEP | The plain word for the subject and the word of its command, `shinchoku tokens`. `blue arika word tokens` names two lexers (`shinsatsu::tokens`, `toriyose/danpen::tokens`): their words are functions of other packages, no level. The usage records of `arnes` and the price table of `sodan` are the same fields at the moment of a call; here they are read back from a file. |
| `shinchoku/notice` | notice | one line to a session or a helper at the moment a dear case begins, from the event of a `PostToolUse` hook; the limits are those of `shinchoku/tokens` | 2026-12-31 | KEEP | The plain word for the subject and the word of its command, `shinchoku notice`. A level of its own, so the hook and the report are proved apart. |
| `shinchoku/cases` | 事例 | questions that were answered wrongly once, each with its right answer, asked with our pages and without them, so that it shows whether what we wrote down helps: `check`, `render`, `ask`, `results`, `show` | 2027-01-01 | KEEP | The plain word for the subject and the word of its command, `shinchoku cases`. `shitsumon/cases` holds the same kind of thing for the work of one program and is reached through its own package. |
| `shinchoku/pages` | 頁 | documentation that code holds: which written pages are owed a look, read from the days and the watched code in their headers, with an allowance that shrinks every week | 2027-01-01 | KEEP | The plain word for the subject and the word of its command, `shinchoku pages`. `hon` writes the pages that a program renders; here only the ones a person writes are judged. |
| `shinchoku/score` | 点 | how whole the knowledge of a project is: why, what, next and the questions that prove it, counted from its files, with what is missing | 2027-01-01 | KEEP | The plain word for the subject and the word of its command, `shinchoku score`. It counts and orders; it says nothing about right or wrong. |
