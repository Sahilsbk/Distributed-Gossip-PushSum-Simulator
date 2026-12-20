"""Plot historical results or new benchmark CSVs without merging implementations."""
import csv
import math
from pathlib import Path
import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument("--historical", action="store_true", help="plot archived datasets")
args = p.parse_args()
colors = {"full":"#2563eb", "line":"#dc2626", "2D":"#059669", "imp2D":"#7c3aed"}
dest = ROOT / ("docs/figures" if args.historical else "results")
dest.mkdir(exist_ok=True, parents=True)


def read(path):
    with path.open() as f:
        return list(csv.DictReader(f))


def plot_baseline(rows, historical):
    fig, axes = plt.subplots(1, 2, figsize=(11, 4.3), layout="constrained")
    for ax, algorithm in zip(axes, ("gossip", "push-sum")):
        for top in colors:
            points = []
            for r in rows:
                if historical:
                    if r["Topology"] != top or r["Algorithm"] != algorithm or r["Status"] != "converged":
                        continue
                    n, duration = int(r["Actual nodes"]), float(r["Convergence time (µs)"])
                else:
                    if r["topology"] != top or r["algorithm"] != algorithm:
                        continue
                    requested = int(r["requested_nodes"])
                    n = math.ceil(math.sqrt(requested))**2 if top in ("2D", "imp2D") else requested
                    duration = float(r["median_converged_us"]) if r["median_converged_us"] else math.nan
                points.append((n, duration/1000 if duration > 0 else math.nan))
            points.sort()
            if points:
                ax.plot(*zip(*points), marker="o", label=top, color=colors[top])
        ax.set_title(algorithm.title())
        ax.set_xlabel("Actual actors")
        ax.set_ylabel("Convergence time (ms, log scale)")
        ax.set_yscale("log")
        ax.grid(alpha=.25)
        ax.legend()
    fig.suptitle("Historical baseline · one run per setting" if historical else
                 "Baseline · median of converged trials only")
    fig.savefig(dest / ("historical_convergence.png" if historical else "convergence.png"), dpi=160)
    plt.close(fig)


def plot_failures(rows, historical):
    fig, axes = plt.subplots(1, 3, figsize=(12, 4.2), sharey=True, layout="constrained")
    for ax, mode in zip(axes, ("node","temporary","permanent")):
        series = [("full","gossip","#2563eb"),("full","push-sum","#7c3aed"),
                  ("line","gossip","#dc2626"),("line","push-sum","#d97706")]
        for idx, (top, algorithm, color) in enumerate(series):
            points = sorted((100*float(r["probability"]),100*float(r["convergence_rate"]))
                    for r in rows if r.get("mode", r.get("failure_mode"))==mode
                    and r["topology"]==top and r["algorithm"]==algorithm)
            if points:
                ax.bar([x+(idx-1.5)*0.88 for x,y in points], [y for x,y in points],
                       width=0.82, color=color, label=f"{top} / {algorithm}")
        ax.set_title(mode.title())
        ax.set_xlabel("Failure probability (%)")
        ax.set_ylim(0,110)
        ax.set_xticks([0,5,10])
        ax.grid(alpha=.25)
    axes[0].set_ylabel("Strict convergence rate (%)")
    axes[-1].legend(fontsize=8, loc="lower left")
    fig.suptitle("Historical failure sweep · two trials per setting" if historical else
                 "Failure sweep · fraction of all trials reporting convergence")
    fig.savefig(dest / ("historical_failures.png" if historical else "failures.png"), dpi=160)
    plt.close(fig)


if args.historical:
    plot_baseline(read(ROOT/"data/historical/baseline_runs.csv"), True)
    plot_failures(read(ROOT/"data/historical/failure_summary.csv"), True)
else:
    if (dest/"baseline_summary.csv").exists():
        plot_baseline(read(dest/"baseline_summary.csv"), False)
    if (dest/"failures_summary.csv").exists():
        plot_failures(read(dest/"failures_summary.csv"), False)
    if not any((dest/f).exists() for f in ("baseline_summary.csv","failures_summary.csv")):
        p.error("Run a benchmark first or use --historical")
print("Plots saved to", dest.relative_to(ROOT))
