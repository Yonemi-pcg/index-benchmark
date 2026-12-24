#!/usr/bin/env python3
"""Summarize and plot per-run results of `bin/run_per_run_stats.sh`.

Usage:
  python bin/plot_per_run.py runs.csv -o out/per_run.pdf [--impl sali] [--threads 64 112]

Outputs:
  - a summary table on the standard output: throughput (mean/min/max) per
    implementation and thread count, and Spearman's rank correlations between
    the throughput of `--impl` and its counters (per thread count);
  - a PDF figure:
      (a) the throughput of every run for each thread count (all implementations),
      (b)-(f) scatter plots of the throughput of `--impl` against its counters,
          for each thread count in `--threads`.
"""

import argparse
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import pandas as pd  # noqa: E402
from matplotlib.ticker import EngFormatter  # noqa: E402

# Okabe-Ito colors (distinguishable for color-blind readers)
COLORS = ["#0072B2", "#D55E00", "#009E73", "#CC79A7", "#E69F00", "#56B4E9", "#F0E442"]
MARKERS = ["o", "s", "^", "D", "v", "P", "X"]

# derived metrics of the instrumented implementation: (column, axis label)
METRICS = [
    ("insert_restarts_per_op", "Insert restarts per insert"),
    ("rebuild_ns_per_op", "Rebuild time per insert [ns/op]"),
    ("rebuild_max_s", "Longest single rebuild [s]"),
    ("rebuild_max_keys", "Keys in the largest rebuild"),
    ("rebuilds_root", "Rebuilds of the root"),
]


def add_derived_metrics(df: pd.DataFrame) -> pd.DataFrame:
    """Add per-operation metrics computed from raw counters."""
    df = df.copy()
    ops = df["insert_ops"].where(df["insert_ops"] > 0)
    df["throughput_mops"] = df["throughput"] / 1e6
    df["insert_restarts_per_op"] = df["insert_restarts"] / ops
    df["rebuild_ns_per_op"] = df["rebuild_ns"] / ops
    df["rebuild_max_s"] = df["rebuild_max_ns"] / 1e9
    return df


def print_summary(df: pd.DataFrame, impl: str) -> None:
    """Print throughput statistics and rank correlations."""
    summary = (
        df.groupby(["impl", "thread"])["throughput_mops"]
        .agg(runs="count", mean="mean", min="min", max="max")
        .reset_index()
    )
    summary["max/min"] = summary["max"] / summary["min"]
    print("# Throughput [Mops/s]")
    print(summary.to_string(index=False, float_format=lambda v: f"{v:.2f}"))

    target = df[df["impl"] == impl]
    if target.empty or target["insert_ops"].isna().all():
        print(f"\n(no counters of {impl}; build run_bench with -DINDEX_BENCH_RETRY_STATS=ON)")
        return
    print(f"\n# Spearman's rank correlation between the throughput of {impl} and counters")
    print("# (negative: runs with larger values tend to be slower; needs several runs per thread)")
    rows = []
    for thread, group in target.groupby("thread"):
        row = {"thread": thread, "runs": len(group)}
        for col, _ in METRICS:
            if group[col].nunique() > 1 and len(group) >= 3:
                row[col] = group["throughput_mops"].corr(group[col], method="spearman")
            else:
                row[col] = float("nan")
        rows.append(row)
    print(pd.DataFrame(rows).to_string(index=False, float_format=lambda v: f"{v:+.2f}"))


def plot(df: pd.DataFrame, impl: str, threads: list[int], output: str) -> None:
    """Draw the per-run throughput and scatter plots."""
    fig, axes = plt.subplots(2, 3, figsize=(10.5, 6.0), constrained_layout=True)
    axes = axes.flatten()

    # (a) per-run throughput for each thread count
    ax = axes[0]
    thread_list = sorted(df["thread"].unique())
    positions = {t: i for i, t in enumerate(thread_list)}
    impls = list(dict.fromkeys(df["impl"]))
    width = 0.6 / max(len(impls), 1)
    for k, name in enumerate(impls):
        sub = df[df["impl"] == name]
        offset = (k - (len(impls) - 1) / 2) * width
        xs = [positions[t] + offset for t in sub["thread"]]
        ax.scatter(xs, sub["throughput_mops"], s=14, alpha=0.75, color=COLORS[k % len(COLORS)],
                   marker=MARKERS[k % len(MARKERS)], label=name)
    ax.set_xticks(range(len(thread_list)), [str(t) for t in thread_list])
    ax.set_xlabel("Number of threads")
    ax.set_ylabel("Throughput [Mops/s]")
    ax.set_title("(a) Throughput of each run", fontsize=10)
    ax.set_ylim(bottom=0)
    ax.legend(fontsize=8, frameon=False)
    ax.grid(axis="y", alpha=0.3)

    # (b)-(f) scatter plots of the instrumented implementation
    target = df[(df["impl"] == impl) & (df["thread"].isin(threads))]
    for idx, (col, label) in enumerate(METRICS, start=1):
        ax = axes[idx]
        for k, thread in enumerate(threads):
            sub = target[target["thread"] == thread]
            ax.scatter(sub[col], sub["throughput_mops"], s=18, alpha=0.8,
                       color=COLORS[k % len(COLORS)], marker=MARKERS[k % len(MARKERS)],
                       label=f"{thread} threads")
        ax.set_xlabel(label)
        if col == "rebuild_max_keys":
            ax.xaxis.set_major_formatter(EngFormatter(sep=""))  # e.g., 10M instead of 10000000
        ax.set_ylabel(f"Throughput of {impl} [Mops/s]")
        ax.set_title(f"({chr(ord('a') + idx)}) {label}", fontsize=10)
        ax.set_ylim(bottom=0)
        ax.grid(alpha=0.3)
        if idx == 1:
            ax.legend(fontsize=8, frameon=False)

    fig.savefig(output)
    print(f"\nsaved: {output}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("csv", help="an output of bin/run_per_run_stats.sh")
    parser.add_argument("-o", "--output", default="per_run.pdf", help="an output PDF file")
    parser.add_argument("--impl", default="sali", help="an instrumented implementation")
    parser.add_argument("--threads", type=int, nargs="+",
                        help="thread counts in scatter plots (default: the two largest)")
    args = parser.parse_args()

    df = pd.read_csv(args.csv)
    if df.empty:
        print("no runs in the input", file=sys.stderr)
        return 1
    df = add_derived_metrics(df)
    threads = args.threads or sorted(df["thread"].unique())[-2:]

    print_summary(df, args.impl)
    plot(df, args.impl, threads, args.output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
