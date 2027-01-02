"""NOVEL against the greedy baselines, BDTR and STAR: paired tests, tables and plots.

Reads saved run CSVs (NOVEL/results, GREEDY/results, BDTR/results, STAR/results,
studies/heldout_seeds/results). Writes NOVEL/results/summary_*.csv and NOVEL/plots.

Usage (from V3, needs numpy, pandas, scipy, matplotlib):
    python NOVEL/stats/novel_compare.py
"""
from __future__ import annotations

from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from scipy import stats

V3 = Path(__file__).resolve().parents[2]
NOVEL = V3 / "NOVEL"
SCENARIOS = ("small", "large")
STRATEGIES = {"random": "Random", "balanced": "Balanced", "directed": "Direct"}
KEYS = ["strategy_code", "strength", "seed"]
TIE = 1e-9
METHODS = {"bdtr": "BDTR", "greedy": "Greedy (affected tasks)", "greedy-fleet": "Greedy (whole fleet)",
           "star": "STAR", "novel": "NOVEL"}
COLORS = {"bdtr": "#cc5229", "greedy": "#e0b040", "greedy-fleet": "#5a9e6f", "star": "#146bb3", "novel": "#7b3fa0"}
CONTRASTS = [("novel", "greedy-fleet"), ("novel", "greedy"), ("novel", "star"), ("novel", "bdtr"),
             ("star", "greedy-fleet")]
METRICS = {"completionPct": "Completion (pp)", "nDeadlineMiss": "Deadline misses per run",
           "R_task": "R_task", "R_time": "R_time", "CRI": "CRI"}
N_BOOT = 10000


def holm(p_values):
    values = np.asarray(p_values, dtype=float)
    order = np.argsort(values)
    steps = values[order] * np.arange(values.size, 0, -1)
    adjusted = np.empty_like(values)
    adjusted[order] = np.minimum(1.0, np.maximum.accumulate(steps))
    return adjusted


def boot_ci(diff, rng):
    n = diff.size
    idx = rng.integers(0, n, size=(N_BOOT, n))
    means = diff[idx].mean(axis=1)
    return float(np.percentile(means, 2.5)), float(np.percentile(means, 97.5))


def paired_stats(diff, rng):
    diff = np.where(np.abs(diff) < TIE, 0.0, np.round(diff, 10))
    n = diff.size
    mean = float(diff.mean())
    sd = float(diff.std(ddof=1))
    half = float(stats.t.ppf(0.975, n - 1)) * sd / np.sqrt(n)
    nonzero = diff[diff != 0]
    if nonzero.size:
        ranks = stats.rankdata(np.abs(nonzero))
        rb = float((ranks[nonzero > 0].sum() - ranks[nonzero < 0].sum()) / ranks.sum())
        p = float(stats.wilcoxon(nonzero, method="approx", correction=True).pvalue)
    else:
        rb, p = 0.0, 1.0
    lo, hi = boot_ci(diff, rng)
    return {"n": n, "diff": mean, "boot_ci_low": lo, "boot_ci_high": hi,
            "t_ci_low": mean - half, "t_ci_high": mean + half,
            "cohen_dz": mean / sd if sd > 0 else float("nan"), "rank_biserial": rb,
            "wins": int((diff > 0).sum()), "ties": int((diff == 0).sum()), "losses": int((diff < 0).sum()),
            "p_wilcoxon": p}


def prep(frame):
    out = frame.sort_values(KEYS).reset_index(drop=True)
    out['completionPct'] = 100 * out.completionRate
    return out


def by_seed(frame, cols):
    return frame.groupby("seed")[cols].mean()


def load_all():
    data = {}
    for kind in ("mc", "attack"):
        for sc in SCENARIOS:
            runs = {
                "bdtr": pd.read_csv(V3 / "BDTR" / "results" / ("montecarlo" if kind == "mc" else "attack") / f"bdtr_{kind}_runs.csv"),
                "star": pd.read_csv(V3 / "STAR" / "results" / ("montecarlo" if kind == "mc" else "attack") / f"star_realloc_{kind}_runs.csv"),
                "greedy": pd.read_csv(NOVEL / "results" / f"runs_greedy_{kind}_{sc}.csv"),
                "greedy-fleet": pd.read_csv(NOVEL / "results" / f"runs_greedy-fleet_{kind}_{sc}.csv"),
                "novel": pd.read_csv(NOVEL / "results" / f"runs_novel_{kind}_{sc}.csv"),
            }
            runs = {m: f[f.scenario == sc] for m, f in runs.items()}
            data[kind, sc] = {m: prep(f) for m, f in runs.items()}
    for sc in SCENARIOS:
        folder = V3 / "studies" / "heldout_seeds" / "results"
        runs = {m: pd.read_csv(folder / f"runs_{m}_{sc}.csv") for m in ("bdtr", "star", "greedy", "greedy-fleet")}
        for m in ("greedy", "greedy-fleet"):
            own = NOVEL / "results" / "heldout" / f"runs_{m}_{sc}.csv"
            if own.exists():
                runs[m] = pd.read_csv(own)
        runs["novel"] = pd.read_csv(NOVEL / "results" / "heldout" / f"runs_novel_{sc}.csv")
        data["heldout", sc] = {m: prep(f) for m, f in runs.items()}
    for key, runs in data.items():
        first = runs["novel"]
        for m, f in runs.items():
            if len(f) != len(first) or not (f[KEYS].to_numpy() == first[KEYS].to_numpy()).all():
                raise ValueError(f"{key}: {m} is not paired with NOVEL ({len(f)} vs {len(first)} rows)")
    return data


def contrasts(runs, labels, metrics, rng):
    means = {m: by_seed(f, list(metrics)) for m, f in runs.items()}
    return [{**labels, "metric": text, "first": METHODS[a], "second": METHODS[b],
             "first_mean": means[a][c].mean(), "second_mean": means[b][c].mean(),
             **paired_stats((means[a][c] - means[b][c]).to_numpy(), rng)}
            for c, text in metrics.items() for a, b in CONTRASTS]


def main():
    rng = np.random.default_rng(20270102)
    data = load_all()
    out = NOVEL / "results"
    plots = NOVEL / "plots"
    plots.mkdir(exist_ok=True)
    means, tests = [], []
    for (kind, sc), runs in data.items():
        for m, f in runs.items():
            means.append({"data": kind, "scenario": sc, "method": METHODS[m], "runs": len(f),
                          **f[["completionPct", "R_task", "R_time", "CRI"]].mean().to_dict(),
                          "deadline_misses": int(f.nDeadlineMiss.sum()),
                          "solver_ms_median": float(f.solver_ms_median.median()) if "solver_ms_median" in f else np.nan,
                          "solver_ms_p95_median": float(f.solver_ms_p95.median()) if "solver_ms_p95" in f else np.nan})
        tests += contrasts(runs, {"data": kind, "scenario": sc}, METRICS, rng)
    pd.DataFrame(means).to_csv(out / "summary_means.csv", index=False)
    t = pd.DataFrame(tests)
    t["p_holm"] = holm(t.p_wilcoxon)
    t.to_csv(out / "summary_tests.csv", index=False)

    rows = []
    for sc in SCENARIOS:
        runs = data["attack", sc]
        for code, label in STRATEGIES.items():
            for strength in (0.40, 0.55, 0.70):
                cell = {m: f[(f.strategy_code == code) & np.isclose(f.strength, strength)] for m, f in runs.items()}
                rows += contrasts(cell, {"scenario": sc, "strategy": label, "strength": strength},
                                  {"completionPct": METRICS["completionPct"]}, rng)
    cells = pd.DataFrame(rows)
    cells["p_holm"] = holm(cells.p_wilcoxon)
    cells.to_csv(out / "summary_attack_cells.csv", index=False)

    # headline table: NOVEL - GREEDY-FLEET completion in every cell
    head = []
    for (kind, sc), runs in data.items():
        a = by_seed(runs["novel"], ["completionPct"]).completionPct
        b = by_seed(runs["greedy-fleet"], ["completionPct"]).completionPct
        head.append({"cell": f"{kind} {sc}", "novel": a.mean(), "greedy_fleet": b.mean(),
                     **paired_stats((a - b).to_numpy(), rng)})
    for sc in SCENARIOS:
        runs = data["attack", sc]
        for code, label in STRATEGIES.items():
            for strength in (0.40, 0.55, 0.70):
                sel = (runs["novel"].strategy_code == code) & np.isclose(runs["novel"].strength, strength)
                a = runs["novel"][sel].completionPct.to_numpy()
                b = runs["greedy-fleet"][sel].completionPct.to_numpy()
                head.append({"cell": f"attack {sc} {label} {int(strength*100)}%", "novel": a.mean(),
                             "greedy_fleet": b.mean(), **paired_stats(a - b, rng)})
    h = pd.DataFrame(head)
    h["p_holm"] = holm(h.p_wilcoxon)
    h.to_csv(out / "summary_novel_vs_greedy_fleet.csv", index=False)

    plot_completion(data, plots)
    plot_cells(h, plots)
    plot_ablations(plots)
    pd.set_option("display.width", 250)
    pd.set_option("display.max_rows", 200)
    print(pd.DataFrame(means).round(4).to_string(index=False))
    print(h[["cell", "novel", "greedy_fleet", "diff", "boot_ci_low", "boot_ci_high", "wins", "ties", "losses",
             "p_wilcoxon", "p_holm"]].round(4).to_string(index=False))


def plot_completion(data, plots):
    names = {"mc": "Monte Carlo\n(300 seeds)", "attack": "Attack grid\n(30 seeds, 9 cases)", "heldout": "Held-out\n(100 seeds)"}
    fig, axes = plt.subplots(1, 2, figsize=(13, 4.8), sharey=True)
    for ax, sc in zip(axes, SCENARIOS):
        for i, (m, label) in enumerate(METHODS.items()):
            vals = [by_seed(data[k, sc][m], ["completionPct"]).completionPct for k in names]
            bars = ax.bar(np.arange(3) + (i - 2) * 0.17, [v.mean() for v in vals], 0.16, color=COLORS[m], label=label,
                          yerr=[1.96 * v.std() / np.sqrt(v.size) for v in vals], capsize=3)
            ax.bar_label(bars, fmt="%.1f", fontsize=7, padding=2, rotation=90)
        ax.set_xticks(range(3), names.values())
        ax.set_title("Small (5 UAVs, 80 tasks)" if sc == "small" else "Large (10 UAVs, 120 tasks)")
        ax.set_ylim(0, 112)
        ax.grid(axis="y", alpha=0.3)
        ax.set_axisbelow(True)
    axes[0].set_ylabel("Completion (%)")
    fig.legend(*axes[0].get_legend_handles_labels(), loc="lower center", ncols=5, frameon=False)
    fig.suptitle("Completion by method (mean and 95% CI over seeds)")
    fig.tight_layout(rect=(0, 0.06, 1, 1))
    fig.savefig(plots / "completion_by_method.png", dpi=150)
    plt.close(fig)


def plot_cells(h, plots):
    fig, axes = plt.subplots(1, 2, figsize=(13, 4.8), sharey=True)
    for ax, sc in zip(axes, SCENARIOS):
        labels, diffs, lo, hi = [], [], [], []
        for _, r in h.iterrows():
            c = r.cell
            if c.endswith(sc) and not c.startswith("attack"):
                labels.append(c.replace(f" {sc}", "").replace("heldout", "held-out"))
            elif c.startswith(f"attack {sc}"):
                labels.append(c.replace(f"attack {sc} ", "").replace(" ", "\n"))
            else:
                continue
            diffs.append(r["diff"]); lo.append(r["diff"] - r.boot_ci_low); hi.append(r.boot_ci_high - r["diff"])
        ax.errorbar(range(len(diffs)), diffs, yerr=[lo, hi], fmt="o", capsize=3, color=COLORS["novel"])
        ax.axhline(0, color="0.3", lw=1)
        ax.axhline(1, color="0.6", lw=1, ls="--")
        ax.set_xticks(range(len(labels)), labels, fontsize=7)
        ax.set_title(sc.capitalize())
        ax.grid(alpha=0.3)
    axes[0].set_ylabel("NOVEL minus whole-fleet greedy (pp)")
    fig.suptitle("NOVEL against whole-fleet greedy per cell (paired bootstrap 95% CI; dashed line = +1 pp)")
    fig.tight_layout()
    fig.savefig(plots / "novel_vs_greedy_by_cell.png", dpi=150)
    plt.close(fig)


def plot_ablations(plots):
    folder = NOVEL / "results" / "ablations"
    files = [folder / f"ablation_summary_mc_{sc}.csv" for sc in SCENARIOS]
    if not all(f.exists() for f in files):
        return
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.6), sharey=True)
    for ax, sc, f in zip(axes, SCENARIOS, files):
        t = pd.read_csv(f)
        t = t[t.variant != "GREEDY-FLEET"]
        ax.barh(t.variant, t.diffVsGreedyFleet_pp, color=[COLORS["novel"] if v == "NOVEL" else "#9aa5b1" for v in t.variant])
        ax.axvline(0, color="0.3", lw=1)
        ax.set_title(sc.capitalize())
        ax.set_xlabel("Completion minus whole-fleet greedy (pp)")
        ax.grid(axis="x", alpha=0.3)
    fig.suptitle("NOVEL ablations (Monte Carlo)")
    fig.tight_layout()
    fig.savefig(plots / "novel_ablations.png", dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    main()
