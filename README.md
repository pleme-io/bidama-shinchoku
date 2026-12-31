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

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/shinchoku/shinchoku.b
```

`nix flake update blue` takes a new blue.

## History

Split from pleme-io/blue's `bidamas/shinchoku` with its history.
