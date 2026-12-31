"""Paired statistics and plots for the BDTR vs STAR studies.

Reads the saved run CSVs. Writes the official metric tables to
V2/comparison_tables and the study tables and figures under V2/studies.

Usage (needs numpy, pandas, scipy and matplotlib):
    python V2/studies/review_stats/analyse.py
"""

from __future__ import annotations

import logging
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from scipy import stats

LOGGER = logging.getLogger(__name__)

STUDIES = Path(__file__).resolve().parents[1]
V2 = STUDIES.parent
SCENARIOS = ("small", "large")
STRATEGIES = {"random": "Random", "balanced": "Balanced", "directed": "Direct"}
KEYS = ["strategy_code", "strength", "seed"]
TIE = 1e-9
COLORS = {"random": "#2e7ab8", "balanced": "#2e946b", "directed": "#d15c2e"}


def paired_stats(diff: np.ndarray) -> dict[str, float]:
    """Return paired statistics for STAR minus BDTR (positive favours STAR)."""
    diff = np.where(np.abs(diff) < TIE, 0.0, np.round(diff, 10))
    n = diff.size
    mean = float(diff.mean())
    sd = float(diff.std(ddof=1))
    half = float(stats.t.ppf(0.975, n - 1)) * sd / np.sqrt(n)
    nonzero = diff[diff != 0]
    if nonzero.size:
        ranks = stats.rankdata(np.abs(nonzero))
        rank_biserial = float((ranks[nonzero > 0].sum() - ranks[nonzero < 0].sum()) / ranks.sum())
        p_value = float(stats.wilcoxon(nonzero, method="approx", correction=True).pvalue)
    else:
        rank_biserial, p_value = 0.0, 1.0
    return {
        "n": n,
        "diff": mean,
        "ci_low": mean - half,
        "ci_high": mean + half,
        "cohen_dz": mean / sd if sd > 0 else float("nan"),
        "rank_biserial": rank_biserial,
        "wins": int((diff > 0).sum()),
        "ties": int((diff == 0).sum()),
        "losses": int((diff < 0).sum()),
        "p_wilcoxon": p_value,
    }


def holm(p_values: pd.Series) -> np.ndarray:
    """Return Holm-adjusted p-values in the original order."""
    values = p_values.to_numpy(dtype=float)
    order = np.argsort(values)
    steps = values[order] * np.arange(values.size, 0, -1)
    adjusted = np.empty_like(values)
    adjusted[order] = np.minimum(1.0, np.maximum.accumulate(steps))
    return adjusted


def aligned(left: pd.DataFrame, right: pd.DataFrame, keys: list[str]) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Sort two run tables by key and check that they describe the same cases."""
    left = left.sort_values(keys).reset_index(drop=True)
    right = right.sort_values(keys).reset_index(drop=True)
    if not left[keys].equals(right[keys]):
        raise ValueError("Runs are not paired")
    return left, right


def load_pair(folder: Path, name: str, scenario: str) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Load matching BDTR and STAR study runs."""
    frames = [pd.read_csv(folder / f"runs_{algo}_{name}{scenario}.csv") for algo in ("bdtr", "star")]
    return aligned(frames[0], frames[1], KEYS)


def load_main(kind: str) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Load the main attack or Monte Carlo results (read only)."""
    folder, suffix = ("attack", "attack") if kind == "attack" else ("montecarlo", "mc")
    bdtr = pd.read_csv(V2 / "BDTR" / "results" / folder / f"bdtr_{suffix}_runs.csv")
    star = pd.read_csv(V2 / "STAR" / "results" / folder / f"star_realloc_{suffix}_runs.csv")
    return aligned(bdtr, star, ["scenario", *KEYS])


def write(table: pd.DataFrame, path: Path) -> None:
    """Write one summary table."""
    path.parent.mkdir(parents=True, exist_ok=True)
    table.to_csv(path, index=False, float_format="%.6g")
    LOGGER.info("\n%s\n%s", path.relative_to(V2), table.to_string(index=False, float_format=lambda v: f"{v:.4g}"))


def attack_strengths() -> None:
    """A1: every attack cell at 20/30/40/55/70%, with a Holm correction over unique cells."""
    folder = STUDIES / "paper_attack_strengths"
    main_bdtr, main_star = load_main("attack")
    rows = []
    for scenario in SCENARIOS:
        bdtr_low, star_low = load_pair(folder / "results", "", scenario)
        high = (main_bdtr.scenario == scenario) & (main_bdtr.strength > 0.41)
        bdtr = pd.concat([bdtr_low, main_bdtr[high]], ignore_index=True)
        star = pd.concat([star_low, main_star[high]], ignore_index=True)
        for strategy in STRATEGIES:
            for strength in sorted(bdtr.strength.unique()):
                cell = (bdtr.strategy_code == strategy) & np.isclose(bdtr.strength, strength)
                before, after = 100 * bdtr.completionRate[cell], 100 * star.completionRate[cell]
                rows.append({
                    "scenario": scenario, "strategy": STRATEGIES[strategy], "strength": strength,
                    "slots_lost": int(bdtr.realised_slots[cell].iloc[0]),
                    "bdtr_pct": before.mean(), "star_pct": after.mean(),
                    **paired_stats((after - before).to_numpy()),
                })
    table = pd.DataFrame(rows)
    # Small 20% and 30% both round to two payload slots, so they are the same runs.
    duplicate = table.duplicated(["scenario", "strategy", "slots_lost"])
    table["same_runs_as_20pct"] = duplicate
    table.loc[~duplicate, "p_holm"] = holm(table.p_wilcoxon[~duplicate])
    table["p_holm"] = table.groupby(["scenario", "strategy", "slots_lost"]).p_holm.transform("first")
    write(table, folder / "results" / "summary.csv")

    fig, axes = plt.subplots(1, 2, figsize=(11, 4.4), sharey=True)
    for ax, scenario in zip(axes, SCENARIOS, strict=True):
        for offset, (code, label) in zip((-0.6, 0, 0.6), STRATEGIES.items(), strict=True):
            part = table[(table.scenario == scenario) & (table.strategy == label)]
            ax.errorbar(100 * part.strength + offset, part["diff"], yerr=part["diff"] - part.ci_low,
                        marker="o", capsize=3, color=COLORS[code], label=label)
        ax.axhline(0, color="0.4", lw=1)
        slots = table[table.scenario == scenario].drop_duplicates("strength")
        ax.set_xticks(100 * slots.strength, [f"{100 * s:.0f}%\n({n})" for s, n in zip(slots.strength, slots.slots_lost, strict=True)])
        ax.set_xlabel("Attack strength (payload slots lost)")
        ax.set_title("Small (5 UAVs, 80 tasks)" if scenario == "small" else "Large (10 UAVs, 120 tasks)")
        ax.grid(alpha=0.3)
    axes[0].set_ylabel("STAR minus BDTR completion (pp)")
    axes[0].legend(title="Attack")
    fig.suptitle("STAR's completion margin by attack strength (mean and 95% CI, 30 paired seeds)")
    fig.tight_layout()
    save(fig, folder / "plots" / "margin_vs_strength.png")


def save(fig: plt.Figure, path: Path) -> None:
    """Save and close a figure."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(path, dpi=200)
    plt.close(fig)


def by_seed(frame: pd.DataFrame, columns: list[str]) -> pd.DataFrame:
    """Average all cases of a seed, because they share the same tasks."""
    return frame.groupby("seed")[columns].mean()


def compare(pairs: dict[str, tuple[pd.DataFrame, pd.DataFrame]], metrics: dict[str, str]) -> pd.DataFrame:
    """Test every metric on per-seed means, Holm-corrected over the whole table."""
    rows = []
    for data, (bdtr, star) in pairs.items():
        before, after = by_seed(bdtr, list(metrics)), by_seed(star, list(metrics))
        for column, label in metrics.items():
            rows.append({
                "data": data, "metric": label,
                "bdtr": before[column].mean(), "star": after[column].mean(),
                **paired_stats((after[column] - before[column]).to_numpy()),
            })
    table = pd.DataFrame(rows)
    table["p_holm"] = holm(table.p_wilcoxon)
    return table


def main_pairs() -> dict[str, tuple[pd.DataFrame, pd.DataFrame]]:
    """Return the four main data sets as matching BDTR and STAR runs."""
    pairs = {}
    for experiment, label in (("mc", "Monte Carlo"), ("attack", "Attack")):
        both = load_main(experiment)
        for scenario in SCENARIOS:
            pairs[f"{label} {scenario}"] = tuple(
                f[f.scenario == scenario].sort_values(KEYS).reset_index(drop=True) for f in both
            )
    return pairs


def official_metrics() -> None:
    """Completion, deadline misses and the paper's Eqs. 5-7 for the main results."""
    metrics = {
        "completionRate": "Completion rate",
        "nDeadlineMiss": "Deadline misses per run",
        "R_task": "R_task (Eq. 5)",
        "R_time": "R_time (Eq. 6)",
        "CRI": "CRI (Eq. 7)",
    }
    pairs = main_pairs()
    table = compare(pairs, metrics)
    above = [
        {"data": data, **{f"{name}_runs_R_task_above_1": int((f.R_task > 1 + TIE).sum())
                          for name, f in zip(("bdtr", "star"), both, strict=True)},
         "runs": len(both[0])}
        for data, both in pairs.items()
    ]
    write(table, V2 / "comparison_tables" / "official_metrics_summary.csv")
    write(pd.DataFrame(above), V2 / "comparison_tables" / "r_task_above_1.csv")


def do_nothing_reference() -> None:
    """Mean throughput after the first failure, as a gain over doing nothing."""
    folder = STUDIES / "do_nothing_reference" / "results"
    pairs = main_pairs()
    for data, both in pairs.items():
        experiment = "mc" if data.startswith("Monte") else "attack"
        none = pd.read_csv(folder / f"runs_none_{experiment}_{data.split()[-1]}.csv")
        none = none.sort_values(KEYS).reset_index(drop=True)
        for frame in both:
            if not frame[KEYS].equals(none[KEYS]):
                raise ValueError("Runs are not paired")
            frame["thetaGain"] = frame.thetaMeanPostFail - none.thetaMeanPostFail
    write(compare(pairs, {"thetaGain": "Throughput gain over do-nothing"}), folder / "summary.csv")


def own_metrics() -> None:
    """This project's own secondary scores."""
    folder = STUDIES / "own_metrics" / "results"
    metrics = {
        "priorityCompletionScore": "Priority-weighted completion",
        "completionTimeScore": "Post-failure completion-time score",
        "completionTimelinessScore": "Completion-timeliness score",
    }
    pairs = {
        f"{label} {scenario}": load_pair(folder, f"{experiment}_", scenario)
        for experiment, label in (("mc", "Monte Carlo"), ("attack", "Attack"))
        for scenario in SCENARIOS
    }
    write(compare(pairs, metrics), folder / "summary.csv")


def trigger_control() -> None:
    """Split the STAR margin into replanning at trigger times and loss recovery."""
    folder = STUDIES / "trigger_control" / "results"
    main_bdtr, main_star = load_main("mc")
    rows, bars = [], {}
    for scenario in SCENARIOS:
        arms = {name: pd.read_csv(folder / f"runs_{name}_{scenario}.csv") for name in ("nofail", "bdtr_null", "star_null")}
        arms["bdtr"] = main_bdtr[main_bdtr.scenario == scenario]
        arms["star"] = main_star[main_star.scenario == scenario]
        rate = {name: 100 * f.sort_values("seed").completionRate.to_numpy() for name, f in arms.items()}
        bars[scenario] = {name: value.mean() for name, value in rate.items()}
        contrasts = {
            "STAR - BDTR, harmless failures": ("star_null", "bdtr_null"),
            "STAR - BDTR, real failures": ("star", "bdtr"),
            "BDTR: real - harmless failures": ("bdtr", "bdtr_null"),
            "STAR: real - harmless failures": ("star", "star_null"),
            "STAR with real failures - mission without failures": ("star", "nofail"),
        }
        for label, (high, low) in contrasts.items():
            rows.append({"scenario": scenario, "contrast": label, "first_pct": rate[high].mean(),
                         "second_pct": rate[low].mean(), **paired_stats(rate[high] - rate[low])})
        extra = (rate["star"] - rate["star_null"]) - (rate["bdtr"] - rate["bdtr_null"])
        rows.append({"scenario": scenario, "contrast": "Difference in failure cost (positive = STAR loses less)",
                     "first_pct": np.nan, "second_pct": np.nan, **paired_stats(extra)})
    table = pd.DataFrame(rows)
    table["p_holm"] = holm(table.p_wilcoxon)
    write(table, folder / "summary.csv")

    names = {"nofail": "No\nfailures", "bdtr_null": "BDTR\nharmless", "star_null": "STAR\nharmless",
             "bdtr": "BDTR\nreal", "star": "STAR\nreal"}
    shades = ["#8c8c8c", "#e3a58f", "#8fb8d6", "#cc5229", "#146bb3"]
    fig, axes = plt.subplots(1, 2, figsize=(10.5, 4.2), sharey=True)
    for ax, scenario in zip(axes, SCENARIOS, strict=True):
        shown = ax.bar(list(names.values()), [bars[scenario][k] for k in names], color=shades)
        ax.bar_label(shown, fmt="%.1f")
        ax.set_title(scenario.capitalize())
        ax.set_ylim(0, 108)
        ax.grid(axis="y", alpha=0.3)
        ax.set_axisbelow(True)
    axes[0].set_ylabel("Completion (%)")
    fig.suptitle("Completion with real and harmless payload failures (300 seeds)")
    fig.tight_layout()
    save(fig, folder.parent / "plots" / "trigger_control.png")


def headline() -> None:
    """Main Monte Carlo, held-out seeds, and the attack average per seed."""
    rows = []
    mc, attack = load_main("mc"), load_main("attack")
    for scenario in SCENARIOS:
        pairs = {
            "Monte Carlo (seeds 1001-1300)": tuple(f[f.scenario == scenario] for f in mc),
            "Attack, 9 cases averaged per seed (seeds 1-30)": tuple(f[f.scenario == scenario] for f in attack),
            "Held-out (seeds 2001-2100)": load_pair(STUDIES / "heldout_seeds" / "results", "", scenario),
        }
        for label, (bdtr, star) in pairs.items():
            before = 100 * by_seed(bdtr, ["completionRate"]).completionRate
            after = 100 * by_seed(star, ["completionRate"]).completionRate
            rows.append({"scenario": scenario, "data": label, "bdtr_pct": before.mean(), "star_pct": after.mean(),
                         **paired_stats((after - before).to_numpy())})
    table = pd.DataFrame(rows)
    table["p_holm"] = holm(table.p_wilcoxon)
    write(table, STUDIES / "heldout_seeds" / "results" / "summary.csv")


def main() -> None:
    """Write every summary and figure."""
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    headline()
    attack_strengths()
    official_metrics()
    do_nothing_reference()
    own_metrics()
    trigger_control()


if __name__ == "__main__":
    main()
