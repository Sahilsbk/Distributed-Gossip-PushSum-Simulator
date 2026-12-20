"""Run repeated experiments, retaining timeouts and failures separately."""
import argparse
import csv
from itertools import product
from pathlib import Path
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument("--mode", choices=["baseline", "failures"], required=True)
p.add_argument("--sizes", nargs="+", type=int, default=[10, 25, 50, 100])
p.add_argument("--failure-size", type=int, default=10)
p.add_argument("--trials", type=int, default=3)
p.add_argument("--timeout", type=int, default=5)
p.add_argument("--recovery", type=int, default=100)
args = p.parse_args()
if min([*args.sizes, args.failure_size, args.trials, args.timeout, args.recovery]) < 1:
    p.error("sizes, trials, timeout and recovery must be positive")

if args.mode == "baseline":
    cases = [(n,t,a,"none",0.0) for n,t,a in product(args.sizes,
             ("full","line","2D","imp2D"), ("gossip","push-sum"))]
else:
    cases = [(args.failure_size,t,a,m,prob) for t,a,m,prob in product(
             ("full","line"), ("gossip","push-sum"), ("node","temporary","permanent"),
             (0.0,0.05,0.10))]

outdir = ROOT / "results"
outdir.mkdir(exist_ok=True)
raw_path = outdir / f"{args.mode}_runs.csv"
summary_path = outdir / f"{args.mode}_summary.csv"
log_path = outdir / f"{args.mode}_runs.log"
keys = ["implementation","requested_nodes","actual_nodes","topology","algorithm","failure_mode",
        "probability","trial","timeout_s","recovery_ms","status","elapsed_us","cli_ms",
        "reported_actors","failed_actors","max_ratio_error"]
rows = []
with raw_path.open("w", newline="") as raw, log_path.open("w") as log:
    writer = csv.DictWriter(raw, fieldnames=keys)
    writer.writeheader()
    for n,t,a,mode,prob in cases:
        for trial in range(1,args.trials+1):
            cmd = [str(ROOT/"gossip")]
            if args.mode == "baseline":
                cmd += ["--baseline", str(n), t, a, "0", str(args.timeout), "0"]
            else:
                cmd += list(map(str,[n,t,a,prob if mode=="node" else 0,
                       args.timeout,prob if mode=="temporary" else 0,
                       prob if mode=="permanent" else 0,args.recovery]))
            start=time.perf_counter()
            fields={}
            try:
                r=subprocess.run(cmd,cwd=ROOT,capture_output=True,text=True,timeout=args.timeout+10)
                log.write(f"\n{cmd[1:]} trial={trial}\n{r.stdout}{r.stderr}")
                fields=dict(line.split(": ",1) for line in r.stdout.splitlines() if ": " in line)
                status=fields.get("Status","process_error") if r.returncode==0 else "process_error"
            except subprocess.TimeoutExpired:
                status="external_timeout"
                log.write(f"\n{cmd[1:]} trial={trial} external_timeout\n")
            row=dict(implementation="baseline" if args.mode=="baseline" else "extended",
                     requested_nodes=n,actual_nodes=fields.get("Nodes actual",""),topology=t,
                     algorithm=a,failure_mode=mode,probability=prob,trial=trial,
                     timeout_s=args.timeout,recovery_ms=args.recovery,status=status,
                     elapsed_us=fields.get("Elapsed time","").split(" ")[0],
                     cli_ms=round((time.perf_counter()-start)*1000,3),
                     reported_actors=fields.get("Actors informed",fields.get("Actors locally stable","")),
                     failed_actors=fields.get("Failed actors",""),
                     max_ratio_error=fields.get("Maximum ratio error among completed actors",""))
            writer.writerow(row); raw.flush(); log.flush(); rows.append(row)
            print(f"{n} {t} {a} {mode} p={prob} trial={trial}: {status} {row['elapsed_us']} us", flush=True)
summary_keys=["implementation","requested_nodes","topology","algorithm","failure_mode","probability",
              "trials","converged","completed_with_failures","timeout","process_errors",
              "convergence_rate","median_converged_us"]
with summary_path.open("w",newline="") as f:
    writer=csv.DictWriter(f,fieldnames=summary_keys); writer.writeheader()
    for n,t,a,m,prob in cases:
        group=[r for r in rows if (r["requested_nodes"],r["topology"],r["algorithm"],r["failure_mode"],r["probability"])==(n,t,a,m,prob)]
        good=[float(r["elapsed_us"]) for r in group if r["status"]=="converged" and r["elapsed_us"]]
        count=lambda s:sum(r["status"]==s for r in group)
        writer.writerow(dict(implementation=group[0]["implementation"],requested_nodes=n,topology=t,algorithm=a,
          failure_mode=m,probability=prob,trials=len(group),converged=count("converged"),
          completed_with_failures=count("completed_with_failures"),timeout=count("timeout")+count("external_timeout"),
          process_errors=count("process_error"),convergence_rate=count("converged")/len(group),
          median_converged_us=statistics.median(good) if good else ""))
print(f"Wrote {raw_path.relative_to(ROOT)}, {summary_path.relative_to(ROOT)} and {log_path.relative_to(ROOT)}")
