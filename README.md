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

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/shinchoku/shinchoku.b
```

`nix flake update blue` takes a new blue.

## History

Split from pleme-io/blue's `bidamas/shinchoku` with its history.
