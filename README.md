# bidama-shinchoku

shinchoku (進捗): progress — operational probes that judge by progress over a window, never by a single reading: `progress` (timestamped counter samples to moving{rate} / stalled{since} / blind{why}, a failed sample blind), `gh_budget` (gh api rate_limit as typed buckets), `agents_allowed` (how many more agents may start, the thresholds settei settings), `job_from_cronjob` (a batch/v1 Job rendered from a CronJob's jobTemplate, for engenho which takes no protobuf Job), `reconcile_liveness` (an InfrastructureTemplate read twice through k-ryn: moving / stalled / queued-behind / blind / settled)

shinchoku (進捗): a blue bidama: progress — operational probes that judge by progress over a window, never by a single reading

## Use

In a project's Bluefile:

```
source("bidama-shinchoku", "github:pleme-io/bidama-shinchoku", "bidamas")
```

Then run `blue lock .` and load it from a `.b` file:

```
use("shinchoku", ...)
```

## Wait and state

Two verbs of the `shinchoku` command, both read only (level `shinchoku/genjou`):

```
shinchoku state on:OWNER/REPO/main@FULL_SHA pr:OWNER/REPO#12
shinchoku wait --timeout-s 900 checks:OWNER/REPO@FULL_SHA
shinchoku wait --first pid:4711 file:/tmp/build.log::DONE
```

| | `state` | `wait` | exit |
|---|---|---|---|
| it holds | yes | done | 0 |
| it does not | no | failed (also when the time is up) | 1 |
| the answer could not be read or judged | not known | not known | 2 |
| the line cannot be read | | | 64 |

`shinchoku wait --help` lists the kinds of target and the limits. The answer is on stdout, one line for a wait; the signs of life are on stderr.

## Road

A road is the way to one wish: a blue file with a list of steps, each with a proof and the steps it needs (level `shinchoku/road`). It is read as data and never run.

```
@moduledoc """
tea: a house for tea in the garden. Design: TEA.md
"""

def steps()
  [
    {id: "plot", says: "the plot is ours", proof: "yes the plot", said: "take it, 2026-02-01", needs: [], where: "garden", price: "nothing", by: ""},
    {id: "door", says: "the door opens", proof: "test shop TestTheDoorOpens", needs: ["plot"], where: "shop: door.go", price: "S", by: ""},
    {id: "guest", says: "a guest had tea", proof: "look a guest had tea", needs: ["door", "garden:path"], where: "garden", price: "S", by: ""}
  ]
end
```

| Verb | Answer | exit |
|---|---|---|
| `shinchoku road next FILE...` | the ready and free step that opens most, its needs and proof; last line: what waits for the operator | 0 |
| `shinchoku road show ID FILE...` | one step whole, why it stands as it does, what needs it | 0, 1 when there is none |
| `shinchoku road check FILE...` | a line for each law that is broken | 0, 1 |
| `shinchoku road render FILE [--check]` | the page `FILE.md` beside the road; `--check` refuses a stale one | 0, 1 |

A road that cannot be read is exit 2, a line that cannot be read 64.

| Proof | Holds when |
|---|---|
| `test REPO NAME` | the test is declared on the default branch, as the checkout under `SHINCHOKU_CODE` (`~/code/github`) last fetched it; nothing is fetched or switched |
| a target of `shinchoku state` | its source says yes |
| `look ...` | `seen` says what was seen, and the day |
| `yes ...` | `said` says what was said, and the day |

Where two owners have the repo, write `OWNER/REPO`, or name whose come first in `SHINCHOKU_OWNERS`. A need `garden:path` is the step `path` of `garden.b` beside. What cannot be read is not known: never done, never offered.

## Tokens

What work with a model cost, and the waste in it, read from the transcripts of Claude Code by rule, without a model (level `shinchoku/tokens`). The price is in units of one fresh input token.

```
shinchoku tokens
shinchoku tokens --days 7
shinchoku tokens --session 75725560 --full
```

| Flag | Answer |
|---|---|
| none | the last 24 hours in under 300 tokens: calls, context, price, waits, the three dearest wastes with place and remedy |
| `--days N` | the same over N times 24 hours, with a price for each day |
| `--session TEXT` | only the transcripts with this text in their path |
| `--full` | every waste, and a line for each session and helper |
| `--json` | the whole record |

| Waste | Rule (setting `SHINCHOKU_TOKENS_...`) |
|---|---|
| long wait with a large context | `WAIT_S` 300, `WAIT_CONTEXT` 40000 written again, more than was read |
| large answer | `LARGE` 10000; it is read again at every later call |
| same read again, same command with the same answer | `AGAIN` 200 tokens, in one context |
| small calls in a row | `ROW` 3 calls that only read, `ROW_ANSWER` 1000, none with a word from an answer before it |
| context over the limit | `CONTEXT` 300000 |
| instruction loaded again | a skill or instruction file with the same text, in one context |

The size of an answer is its characters by `CHARS_EACH` 4; calls, context and price are the counts of the transcript itself. The wastes overlap, so their sums do not add up. Of a transcript only the name of a tool and 60 characters of a command are told, with secrets masked. It needs `duckdb` on the path.

### Notice

`shinchoku notice` is a `PostToolUse` hook of Claude Code (level `shinchoku/notice`): the event on standard input, and one line of at most 40 tokens back when an answer is over the limit or a wait in a tool lost a large context from the cache, once per case. It never blocks. The option is `blackmatter.components.claude.tokenNotice`, off by default.

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/shinchoku/shinchoku.b
```

`nix flake update blue` takes a new blue.

## History

Split from pleme-io/blue's `bidamas/shinchoku` with its history.
