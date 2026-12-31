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

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/shinchoku/shinchoku.b
```

`nix flake update blue` takes a new blue.

## History

Split from pleme-io/blue's `bidamas/shinchoku` with its history.
