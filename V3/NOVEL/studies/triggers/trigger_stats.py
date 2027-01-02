"""Fresh-seed trigger study: NOVEL vs whole-fleet greedy under matched triggers.

Merges NOVEL/studies/triggers/results/parts/*.csv into results/runs_<method>_<trigger>_<scenario>.csv
and writes results/summary_triggers.csv.
Family for Holm: the 10 NOVEL - GREEDY-FLEET completion comparisons (5 triggers x Small/Large).
"""
from pathlib import Path
import numpy as np
import pandas as pd
from scipy import stats

HERE = Path(__file__).resolve().parent
PARTS = HERE / "results" / "parts"
OUT = HERE / "results"
TRIGGERS = ["fail", "release", "p60", "p30", "p10"]
LABEL = {"fail": "failures only", "release": "failures + each release", "p60": "failures + every 60 s",
         "p30": "failures + every 30 s", "p10": "failures + every 10 s"}
N_BOOT = 10000


def holm(p):
    p = np.asarray(p, float); order = np.argsort(p)
    adj = np.empty_like(p); adj[order] = np.minimum(1, np.maximum.accumulate(p[order] * np.arange(p.size, 0, -1)))
    return adj


def load(method, trig, sc):
    files = sorted(PARTS.glob(f"{method.lower()}_{trig}_{sc}_s*.csv"))
    if not files:
        return None
    t = pd.concat([pd.read_csv(f) for f in files]).sort_values("seed").reset_index(drop=True)
    assert t.seed.is_unique, (method, trig, sc)
    assert t.seed.tolist() == list(range(4001, 4301)), (method, trig, sc, "incomplete seeds")
    assert set(t.trigger) == {trig} and set(t.scenario) == {sc}
    return t


def paired(d, rng):
    d = np.where(np.abs(d) < 1e-9, 0.0, d)
    idx = rng.integers(0, d.size, size=(N_BOOT, d.size))
    means = d[idx].mean(axis=1)
    nz = d[d != 0]
    p = float(stats.wilcoxon(nz, method="approx", correction=True).pvalue) if nz.size else 1.0
    return {"diff": d.mean(), "ci_low": np.percentile(means, 2.5), "ci_high": np.percentile(means, 97.5),
            "wins": int((d > 0).sum()), "ties": int((d == 0).sum()), "losses": int((d < 0).sum()), "p": p}


def main():
    rng = np.random.default_rng(20270102)
    rows = []
    methods = sorted({f.name.split("_")[0] for f in PARTS.glob("*.csv")})
    for sc in ("small", "large"):
        for trig in TRIGGERS:
            tabs = {}
            for m in methods:
                t = load(m, trig, sc)
                if t is not None:
                    t.to_csv(OUT / f"runs_{m}_{trig}_{sc}.csv", index=False)
                    tabs[m] = t
            if "greedy-fleet" not in tabs:
                continue
            g = tabs["greedy-fleet"]
            for m, t in tabs.items():
                if m == "greedy-fleet":
                    continue
                assert (t.seed.to_numpy() == g.seed.to_numpy()).all(), (m, trig, sc)
                rows.append({"scenario": sc, "trigger": LABEL[trig], "method": m, "runs": len(t),
                             "method_pct": 100 * t.completionRate.mean(), "greedy_pct": 100 * g.completionRate.mean(),
                             **paired(100 * (t.completionRate - g.completionRate).to_numpy(), rng),
                             "method_plan_ms_median": t.solver_ms_median.median(),
                             "method_plan_ms_p95_median": t.solver_ms_p95.median(),
                             "greedy_plan_ms_median": g.solver_ms_median.median(),
                             "greedy_plan_ms_p95_median": g.solver_ms_p95.median(),
                             "method_deadline_misses": int(t.nDeadlineMiss.sum()),
                             "greedy_deadline_misses": int(g.nDeadlineMiss.sum()),
                             "method_R_time": t.R_time.mean(), "greedy_R_time": g.R_time.mean(),
            "method_CRI": t.CRI.mean(), "greedy_CRI": g.CRI.mean()})
    # dz: paired Cohen's dz of the completion difference (mean / SD of the per-seed differences)
    s = pd.DataFrame(rows)
    main_mask = s.method == "novel"
    assert main_mask.sum() == 10
    dzs = []
    for _, row in s.iterrows():
        trig = {v: k for k, v in LABEL.items()}[row.trigger]
        t = pd.read_csv(OUT / f"runs_{row.method}_{trig}_{row.scenario}.csv").sort_values("seed")
        g = pd.read_csv(OUT / f"runs_greedy-fleet_{trig}_{row.scenario}.csv").sort_values("seed")
        d = 100 * (t.completionRate.to_numpy() - g.completionRate.to_numpy())
        dzs.append(d.mean() / d.std(ddof=1))
    s["dz"] = dzs
    s["p_holm"] = np.nan
    s.loc[main_mask, "p_holm"] = holm(s.loc[main_mask, "p"].to_numpy())
    s.to_csv(OUT / "summary_triggers.csv", index=False)
    pd.set_option("display.width", 250); pd.set_option("display.max_rows", 200)
    print(s.round(3).to_string(index=False))

    # Best trigger per scenario, NOVEL: paired comparison of the two best triggers.
    # These two tests are descriptive and are NOT part of the Holm family above.
    best = []
    for sc, a, b in (("small", "release", "p10"), ("large", "p10", "release")):
        x = pd.read_csv(OUT / f"runs_novel_{a}_{sc}.csv").sort_values("seed")
        y = pd.read_csv(OUT / f"runs_novel_{b}_{sc}.csv").sort_values("seed")
        assert (x.seed.to_numpy() == y.seed.to_numpy()).all()
        d = 100 * (x.completionRate.to_numpy() - y.completionRate.to_numpy())
        r = paired(d, np.random.default_rng(20270102))
        best.append({"scenario": sc, "comparison": f"NOVEL {LABEL[a]} - NOVEL {LABEL[b]}",
                     "pct_a": 100 * x.completionRate.mean(), "pct_b": 100 * y.completionRate.mean(), **r,
                     "dz": d.mean() / d.std(ddof=1)})
    bt = pd.DataFrame(best)
    bt.to_csv(OUT / "best_trigger_tests.csv", index=False)
    print(bt.round(4).to_string(index=False))

    # Median plan-time ratio NOVEL / greedy
    s["plan_ms_ratio"] = s.method_plan_ms_median / s.greedy_plan_ms_median
    print(s[["scenario", "trigger", "plan_ms_ratio", "dz"]].round(3).to_string(index=False))


if __name__ == "__main__":
    main()
