"""BDTR, greedy and STAR side by side: paired tests, tables and plots.

Reads saved run CSVs. Writes to V2/GREEDY/results, V2/GREEDY/plots and
V2/studies/periodic_replanning.

Usage (needs numpy, pandas, scipy and matplotlib):
    python V2/studies/review_stats/compare_methods.py
"""

from __future__ import annotations

import logging

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from analyse import KEYS, SCENARIOS, STRATEGIES, STUDIES, V2, by_seed, holm, load_main, paired_stats, save, write

GREEDY = V2 / "GREEDY"
METHODS = {"bdtr": "BDTR", "greedy": "Greedy (affected tasks)", "greedy-fleet": "Greedy (whole fleet)", "star": "STAR"}
COLORS = {"bdtr": "#cc5229", "greedy": "#e0b040", "greedy-fleet": "#5a9e6f", "star": "#146bb3"}
CONTRASTS = [("star", "greedy"), ("greedy", "bdtr"), ("star", "greedy-fleet"), ("greedy-fleet", "bdtr")]
METRICS = {"completionPct": "Completion (pp)", "nDeadlineMiss": "Deadline misses per run",
           "R_task": "R_task", "R_time": "R_time", "CRI": "CRI"}

Runs = dict[str, pd.DataFrame]


def prepare(frame: pd.DataFrame) -> pd.DataFrame:
    """Sort runs and add completion in percent."""
    frame = frame.sort_values(KEYS).reset_index(drop=True)
    return frame.assign(completionPct=100 * frame.completionRate)


def check_paired(runs: Runs) -> Runs:
    """Make sure every method ran the same cases."""
    first = next(iter(runs.values()))
    for name, frame in runs.items():
        if not frame[[*KEYS, "nImpossible"]].equals(first[[*KEYS, "nImpossible"]]):
            raise ValueError(f"{name} is not paired with the other methods")
    return runs


def load_all() -> dict[tuple[str, str], Runs]:
    """Return runs per method for every data set and scenario."""
    data = {}
    for kind in ("mc", "attack"):
        bdtr, star = load_main(kind)
        for scenario in SCENARIOS:
            runs = {"bdtr": bdtr[bdtr.scenario == scenario], "star": star[star.scenario == scenario]}
            for name in ("greedy", "greedy-fleet"):
                runs[name] = pd.read_csv(GREEDY / "results" / f"runs_{name}_{kind}_{scenario}.csv")
            data[kind, scenario] = check_paired({m: prepare(runs[m]) for m in METHODS})
    for scenario in SCENARIOS:
        folder = STUDIES / "heldout_seeds" / "results"
        data["heldout", scenario] = check_paired(
            {m: prepare(pd.read_csv(folder / f"runs_{m}_{scenario}.csv")) for m in METHODS})
    return data


def contrast_rows(runs: Runs, labels: dict[str, object], metrics: dict[str, str]) -> list[dict[str, object]]:
    """Compare every contrast on per-seed means."""
    means = {m: by_seed(f, list(metrics)) for m, f in runs.items()}
    return [
        {**labels, "metric": text, "first": METHODS[a], "second": METHODS[b],
         "first_mean": means[a][column].mean(), "second_mean": means[b][column].mean(),
         **paired_stats((means[a][column] - means[b][column]).to_numpy())}
        for column, text in metrics.items() for a, b in CONTRASTS
    ]


def main_tables(data: dict[tuple[str, str], Runs]) -> pd.DataFrame:
    """Means of all methods, and paired tests for all metrics."""
    means, tests = [], []
    for (kind, scenario), runs in data.items():
        for name, frame in runs.items():
            means.append({"data": kind, "scenario": scenario, "method": METHODS[name], "runs": len(frame),
                          **frame[["completionPct", "R_task", "R_time", "CRI"]].mean(),
                          "deadline_misses": int(frame.nDeadlineMiss.sum())})
        tests += contrast_rows(runs, {"data": kind, "scenario": scenario}, METRICS)
    table = pd.DataFrame(tests)
    table["p_holm"] = holm(table.p_wilcoxon)
    write(pd.DataFrame(means), GREEDY / "results" / "summary_means.csv")
    write(table, GREEDY / "results" / "summary_tests.csv")
    return table


def attack_cells(data: dict[tuple[str, str], Runs]) -> pd.DataFrame:
    """Completion tests for each attack type and strength."""
    rows = []
    for scenario in SCENARIOS:
        runs = data["attack", scenario]
        for code, label in STRATEGIES.items():
            for strength in (0.40, 0.55, 0.70):
                cell = {m: f[(f.strategy_code == code) & np.isclose(f.strength, strength)] for m, f in runs.items()}
                rows += contrast_rows(cell, {"scenario": scenario, "strategy": label, "strength": strength},
                                      {"completionPct": METRICS["completionPct"]})
    table = pd.DataFrame(rows)
    table["p_holm"] = holm(table.p_wilcoxon)
    write(table, GREEDY / "results" / "summary_attack_cells.csv")
    return table


def plot_completion(data: dict[tuple[str, str], Runs]) -> None:
    """Completion of every method for the three data sets."""
    names = {"mc": "Monte Carlo\n(300 seeds)", "attack": "Attack grid\n(30 seeds, 9 cases)", "heldout": "Held-out\n(100 seeds)"}
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.6), sharey=True)
    for ax, scenario in zip(axes, SCENARIOS, strict=True):
        for i, (name, label) in enumerate(METHODS.items()):
            values = [by_seed(data[kind, scenario][name], ["completionPct"]).completionPct for kind in names]
            bars = ax.bar(np.arange(3) + (i - 1.5) * 0.2, [v.mean() for v in values], 0.19, color=COLORS[name], label=label,
                          yerr=[1.96 * v.std() / np.sqrt(v.size) for v in values], capsize=3)
            ax.bar_label(bars, fmt="%.1f", fontsize=8, padding=2)
        ax.set_xticks(range(3), names.values())
        ax.set_title("Small (5 UAVs, 80 tasks)" if scenario == "small" else "Large (10 UAVs, 120 tasks)")
        ax.set_ylim(0, 105)
        ax.grid(axis="y", alpha=0.3)
        ax.set_axisbelow(True)
    axes[0].set_ylabel("Completion (%)")
    fig.legend(*axes[0].get_legend_handles_labels(), loc="lower center", ncols=4, frameon=False)
    fig.suptitle("Completion by method (mean and 95% CI over seeds)")
    fig.tight_layout(rect=(0, 0.06, 1, 1))
    save(fig, GREEDY / "plots" / "completion_by_method.png")


def plot_attack(table: pd.DataFrame) -> None:
    """STAR's completion margin over both greedy versions, per attack cell."""
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.6), sharey=True)
    for ax, scenario in zip(axes, SCENARIOS, strict=True):
        for offset, other in ((-0.12, "greedy"), (0.12, "greedy-fleet")):
            part = table[(table.scenario == scenario) & (table["first"] == "STAR") & (table.second == METHODS[other])]
            ax.errorbar(np.arange(9) + offset, part["diff"], yerr=part["diff"] - part.ci_low, fmt="o", capsize=3,
                        color=COLORS[other], label=f"STAR minus {METHODS[other]}")
        ax.axhline(0, color="0.3", lw=1)
        ax.set_xticks(range(9), [f"{s}\n{p}%" for s in STRATEGIES.values() for p in (40, 55, 70)], fontsize=8)
        ax.set_title(scenario.capitalize())
        ax.grid(alpha=0.3)
    axes[0].set_ylabel("Completion difference (pp)")
    axes[0].legend()
    fig.suptitle("STAR against the greedy baselines for each attack (mean and 95% CI, 30 paired seeds)")
    fig.tight_layout()
    save(fig, GREEDY / "plots" / "star_vs_greedy_by_attack.png")


def periodic(data: dict[tuple[str, str], Runs]) -> None:
    """Replanning on a timer, for STAR and the whole-fleet greedy."""
    folder = STUDIES / "periodic_replanning"
    rows, curves = [], {}
    for scenario in SCENARIOS:
        only = data["mc", scenario]
        base = {name: only[name].completionPct.to_numpy() for name in ("star", "greedy-fleet")}
        for every in (0, 60, 30, 10):
            value = base if every == 0 else {
                name: prepare(pd.read_csv(folder / "results" / f"runs_{name}_{every}s_{scenario}.csv")).completionPct.to_numpy()
                for name in base}
            for name in base:
                curves.setdefault((scenario, name), []).append(value[name])
                if every:
                    rows.append({"scenario": scenario, "every_s": every, "contrast": f"{METHODS[name]}: timer - failures only",
                                 "first_pct": value[name].mean(), "second_pct": base[name].mean(),
                                 **paired_stats(value[name] - base[name])})
            if every:
                rows.append({"scenario": scenario, "every_s": every, "contrast": "STAR - Greedy (whole fleet), same timer",
                             "first_pct": value["star"].mean(), "second_pct": value["greedy-fleet"].mean(),
                             **paired_stats(value["star"] - value["greedy-fleet"])})
    table = pd.DataFrame(rows)
    table["p_holm"] = holm(table.p_wilcoxon)
    write(table, folder / "results" / "summary.csv")

    fig, axes = plt.subplots(1, 2, figsize=(10.5, 4.2), sharey=True)
    for ax, scenario in zip(axes, SCENARIOS, strict=True):
        for name in ("star", "greedy-fleet"):
            values = curves[scenario, name]
            ax.errorbar(range(4), [v.mean() for v in values], yerr=[1.96 * v.std(ddof=1) / np.sqrt(v.size) for v in values],
                        marker="o", capsize=3, color=COLORS[name], label=METHODS[name])
        ax.set_xticks(range(4), ["Failures\nonly", "+ every\n60 s", "+ every\n30 s", "+ every\n10 s"])
        ax.set_title(scenario.capitalize())
        ax.grid(alpha=0.3)
    axes[0].set_ylabel("Completion (%)")
    axes[0].legend()
    fig.suptitle("Completion with extra replanning on a timer (300 seeds, mean and 95% CI)")
    fig.tight_layout()
    save(fig, folder / "plots" / "periodic_replanning.png")


def main() -> None:
    """Write every table and figure."""
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    data = load_all()
    main_tables(data)
    plot_completion(data)
    plot_attack(attack_cells(data))
    periodic(data)


if __name__ == "__main__":
    main()
