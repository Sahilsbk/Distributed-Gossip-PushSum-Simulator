# Convergence experiments

## Historical datasets

The archived CSVs and raw logs in `data/historical/` preserve original measurements from two earlier implementations. They predate the revised deadline and stable-count reporting and should not be merged with new runs.

- Baseline: 32 runs (requested sizes 10, 25, 50, 100; four topologies; two algorithms; one run per setting). Grid rounding is recorded in the actual-node column. All 32 recorded runs reported convergence.
- Extended failure sweep: 72 runs (10 nodes, node/temporary/permanent modes, Full/Line, both algorithms, probabilities 0%, 5%, 10%, two trials per setting, 3-second nominal deadline and 100 ms recovery). 51 reported convergence, 4 completed with failures, 17 timed out. The historical deadline could be exceeded if the coordinator mailbox remained busy.

At 100 actual actors, the recorded baseline results were:

| Topology | Gossip (ms) | Push-Sum (ms) |
|---|---:|---:|
| Full | 1.859 | 21.303 |
| Line | 39.533 | 48,990.415 |
| 2D | 3.597 | 458.328 |
| Imperfect 2D | 3.763 | 43.071 |

These are single measurements, not medians. Longer communication paths can slow dissemination and averaging. The historical results suggest that Line Push-Sum is sensitive to missing transfers, but two trials per failure setting cannot establish general reliability. Local stability and error relative to the intended global average are separate metrics.

The historical plots in docs/figures/ were regenerated directly from the archived CSVs.

## New experiments

```bash
make benchmark
make benchmark-failures
```

The baseline sweep uses 10, 25, 50 and 100 requested nodes, all four topologies and both algorithms, with three trials and a five-second deadline. The extended failure sweep uses ten nodes, all three failure modes, Full/Line, both algorithms and probabilities 0%, 5%, 10%, three trials per setting. Both sweeps may take several minutes.

For faster exploratory sweeps:

```bash
python3 scripts/benchmark.py --mode baseline --sizes 10 25 --trials 2 --timeout 3
python3 scripts/benchmark.py --mode failures --trials 2 --timeout 2
```

Each run records status, elapsed simulation time, end-to-end CLI time, reported actors, failed actors and available ratio error. Raw logs are preserved. Median successful latency excludes failed and timed-out runs; strict convergence rate includes all trials in its denominator. An external subprocess deadline prevents an unresponsive VM from hanging the sweep.

New measurements should be reported alongside device, OTP version, scheduler count, trial count, node counts, timeout, recovery parameters and accuracy metrics. A five-second cutoff may censor slow Line runs; it is not equivalent to the old baseline's longer timeout. 

## Plots

After installing Matplotlib, run `make plots` for new output in `results/`. Regenerate archived charts with:

```bash
python3 scripts/plot_results.py --historical
```

## Apple M5 Benchmark Results

### Test Environment

- Device: Apple M5 MacBook Air
- Operating System: macOS
- Erlang/OTP Version: 29
- Online Schedulers: 10
- Trials per Configuration: 3
- Convergence Deadline: 5 seconds
- Temporary Link Recovery: 100 ms

### Experiment Summary

| Experiment | Trials | Converged | Completed with Failures | Timeout | Process Errors |
|---|---:|---:|---:|---:|---:|
| Baseline | 96 | 93 | 0 | 3 | 0 |
| Failure Models | 108 | 77 | 5 | 26 | 0 |
| Total | 204 | 170 | 5 | 29 | 0 |

### Baseline Convergence at 100 Actors

| Topology | Median Gossip Time | Median Push-Sum Time |
|---|---:|---:|
| Full | 3.549 ms | 22.122 ms |
| Line | 30.175 ms | Timeout (3/3 trials) |
| 2D Grid | 4.009 ms | 437.996 ms |
| Imperfect 2D Grid | 2.570 ms | 48.077 ms |

![Baseline convergence](figures/current_convergence.png)

### Failure-Model Outcomes

| Algorithm | Trials | Converged | Completed with Failures | Timeout |
|---|---:|---:|---:|---:|
| Gossip | 54 | 42 | 4 | 8 |
| Push-Sum | 54 | 35 | 1 | 18 |

![Failure-model outcomes](figures/current_failures.png)

### Observations

- Baseline strict convergence rate was 96.88%.
- All three baseline timeouts occurred in the 100-actor Line
  Push-Sum configuration.
- Push-Sum recorded more timeouts than Gossip in the
  extended failure-model experiments.
- Permanent directed-link failures and temporary link failures
  in Line configurations were particularly challenging for Push-Sum.
- No process errors were recorded across 204 simulations.

These findings describe the measured configurations and do not
establish universal convergence or fault-tolerance guarantees.

### Experimental Data

Raw per-trial measurements and aggregate summaries are available in
[data/current](../data/current/).

Historical and current experiments are preserved separately because
of implementation revisions, different deadlines and different
trial counts.