# Distributed Gossip & Push-Sum Simulator

An Erlang-based simulator of asynchronous information dissemination and distributed average estimation. Lightweight actors exchange messages over configurable network topologies, while a coordinator tracks convergence, timing and simulated failures.

## Features

- Gossip rumor propagation with a reception threshold of ten messages.
- Push-Sum mass exchange and local ratio stability detection.
- Full, Line, 2D Grid and Imperfect 2D Grid topologies.
- Configurable startup node failures, temporary and permanent directed-link failures, and link recovery duration.
- Separate baseline and extended implementations within a single CLI.
- Per-run convergence status, elapsed time and Push-Sum accuracy diagnostics.
- Automated tests for graph invariants, small-network correctness, invalid inputs and deterministic failure boundaries.
- Repeated benchmark sweeps, CSV summaries and comparison plots.

## Architecture

```mermaid
flowchart TD
    CLI["CLI: nodes, topology, algorithm, failure parameters"] --> T["Topology builder"]
    T --> C["Coordinator"]
    C --> A["Actor 1"]
    C --> B["Actor 2"]
    C --> N["Actor N"]
    A <-->|Rumor or mass exchange| B
    B <-->|Rumor or mass exchange| N
    A -->|Status| C
    B -->|Status| C
    N -->|Status| C
    C --> R["Elapsed time, convergence status, ratio error"]
```

The topology builder constructs neighbor lists; each participant is an independent Erlang process. Network traffic is simulated through asynchronous messages within one BEAM VM, not across separate physical machines.

## Algorithms

**Gossip:** An informed actor forwards a rumor to randomly selected live neighbors. It stops forwarding after ten rumor receptions. The coordinator reports convergence when all nonfailed actors have been informed.

**Push-Sum:** Actor i starts with mass s=i and weight w=1. An actor sends half of its mass and keeps half; received mass is added to its retained values. The ratio s/w estimates the global average. A change of at most 10^-10 for three consecutive checks is the local stability threshold. The coordinator tracks actors' latest status reports; local stability is not a guarantee of global accuracy, so the program reports maximum ratio error separately.

## Build and run

Requires Erlang/OTP 27 or newer, GNU Make and Python 3. Optional plots require Matplotlib.

```bash
make
./gossip 25 full gossip
./gossip 25 2D push-sum
```

The default launcher selects the extended implementation. Use `--baseline` for the earlier baseline protocol:

```bash
./gossip --baseline 25 line push-sum 0 10
```

Grid topologies round the requested actor count up to a square.

| Topology | Neighbor selection |
|---|---|
| full | Every other actor |
| line | Adjacent actors |
| 2D | Up, down, left and right where available |
| imp2D | Grid neighbors plus one random additional outgoing neighbor where possible |

### Failure modeling

```bash
./gossip 10 full gossip 0.05 5 0 0 100
./gossip 10 full push-sum 0 5 0.05 0 100
./gossip 10 line gossip 0 5 0 0.10 100
```

Extended CLI format:

```text
./gossip N TOPOLOGY ALGORITHM [NODE_P [TIMEOUT_S [TEMP_P [PERM_P RECOVERY_MS]]]]
```

Use probabilities between 0 and 1; temporary and permanent probabilities must sum to at most 1. Defaults: zero failure probabilities, 60-second timeout and 1000 ms recovery. Temporary and permanent link failures are sampled on attempted sends over an available directed link. Temporary failures recover after the configured delay and may fail again; permanent failures persist for the run. Node failures are sampled at startup. The baseline mode instead accepts an optional sixth argument for independent per-message loss; use baseline mode with no failures for comparison.

### Output interpretation

- `converged`: all actors reached the protocol's completion criterion and no node failures were recorded.
- `completed_with_failures`: the criterion was met among surviving actors; this is not strict convergence.
- `timeout`: the coordinator's deadline was reached before completion.
- Elapsed time is reported in microseconds for every status. Only converged rows should be used to report successful convergence latency.

## Historical experiments

The archived data includes **32 baseline runs** across four network sizes, four topologies and two algorithms, and **72 failure-model runs** across three failure modes, two topologies, two algorithms and three probability levels (two trials per setting).

![Historical baseline convergence](docs/figures/historical_convergence.png)

![Historical failure sweep](docs/figures/historical_failures.png)

The 72-run failure sweep recorded 51 converged runs, 4 completed with failures, and 17 timeouts. These results are exploratory, not a statistically powered reliability claim.

See [historical data and benchmark methodology](docs/benchmarks.md). These measurements predate the deadline/status-reporting corrections and are not claimed as new runs.

## Performance Benchmarks

Benchmarked on an Apple M5 MacBook Air using Erlang/OTP 29
with 10 online schedulers.

The evaluation consists of 204 new simulations, with three
trials per configuration and a five-second convergence deadline.

### Baseline Convergence at 100 Actors

| Topology | Median Gossip Time | Median Push-Sum Time |
|---|---:|---:|
| Full | 3.549 ms | 22.122 ms |
| Line | 30.175 ms | Timeout (3/3 trials) |
| 2D Grid | 4.009 ms | 437.996 ms |
| Imperfect 2D Grid | 2.570 ms | 48.077 ms |

![Convergence benchmarks](docs/figures/current_convergence.png)

### Network Failure Experiments

| Algorithm | Converged | Completed with Failures | Timeout |
|---|---:|---:|---:|
| Gossip | 42 | 4 | 8 |
| Push-Sum | 35 | 1 | 18 |
| Total | 77 | 5 | 26 |

![Failure-model benchmarks](docs/figures/current_failures.png)

### Key Findings

- Executed 204 benchmark simulations with zero process errors.
- Achieved strict convergence in 93 of 96 baseline trials (96.88%).
- Evaluated network behavior across four topologies and three failure models.
- Observed higher Push-Sum sensitivity to link failures under the tested configurations.
- Passed all nine automated correctness tests.
- Preserved 308 historical and current experimental records.

Results are hardware- and workload-specific. Timeouts are retained
as experimental outcomes. Median latency is calculated only over
converged trials.

The complete current benchmark datasets are available in
[data/current](data/current/).

## Tests and benchmarks

```bash
make test
make benchmark
make benchmark-failures
```

The benchmark runner writes per-trial CSVs, summaries and logs under `results/`. Default sweeps run three trials per combination with a five-second deadline; timeouts are expected for some larger and failure-prone configurations. For smaller smoke benchmarks, see [benchmark commands](docs/benchmarks.md).

To regenerate figures, optionally install the plotting dependency in a virtual environment and run:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements-plot.txt
make plots
```

GitHub Actions is configured to build and execute the correctness tests using OTP 27.

## Repository layout

## Repository layout

```text
src/                  Baseline and extended Erlang implementations
tests/                Topology and CLI integration tests
scripts/              Benchmark sweeps and chart generation
data/
  historical/         Archived measurement CSVs and logs
  current/            Apple M5 benchmark datasets and summaries
docs/
  figures/            Historical and current performance graphs
  architecture.md     Architecture and protocol details
  benchmarks.md       Benchmark methodology and results
.github/workflows/    Automated build and test workflow
gossip                CLI launcher
Makefile              Build, test and benchmark targets
requirements-plot.txt Optional plotting dependencies
```

## Scope and limitations

See [architecture and limitations](docs/architecture.md) for details. Random scheduling, topology choices and failures can produce different convergence times and outcomes. Local stability does not prove global agreement, particularly if network paths or node mass are lost. The elapsed-time deadline is checked between coordinator messages, not a real-time scheduling guarantee. This is a single-VM research simulator, not a production network service.
