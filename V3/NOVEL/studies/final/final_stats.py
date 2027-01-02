"""Final study: equal-compute baselines and ablations on seeds 4001-4300.

Merges results/parts/*.csv into results/runs_<method>_<trigger>_<scenario>.csv and falls back
to the merged files when parts are absent. NOVEL and GREEDY-FLEET mission metrics are taken
from the saved trigger study (studies/triggers/results) after checking that the counting
rerun reproduced them; their work counts come from the counting rerun.

Holm family: one per trigger cell, the 7 comparisons of full NOVEL against MS-GREEDY,
PLAIN-LNS and the five ablations (completion only).

Usage: python NOVEL/studies/final/final_stats.py [--partial]
"""
from pathlib import Path
import sys
import numpy as np
import pandas as pd
from scipy import stats
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = Path(__file__).resolve().parent
OUT = HERE / "results"
PARTS = OUT / "parts"
TRIG = HERE.parent / "triggers" / "results"
CELLS = [("small", "release"), ("large", "p10"), ("small", "p10"), ("large", "release")]
LABEL = {("small", "release"): "Small, each release (primary)", ("large", "p10"): "Large, every 10 s (primary)",
         ("small", "p10"): "Small, every 10 s", ("large", "release"): "Large, each release"}
CONTRASTS = ["ms-greedy", "plain-lns", "drop-only", "lns-only", "regretk1", "no-scarcity", "no-capacity"]
METHODS = ["novel", "greedy-fleet"] + CONTRASTS
N_BOOT = 10000
SEEDS = list(range(4001, 4301))


def holm(p):
    p = np.asarray(p, float); order = np.argsort(p)
    adj = np.empty_like(p)
    adj[order] = np.minimum(1, np.maximum.accumulate(p[order] * np.arange(p.size, 0, -1)))
    return adj


def load(m, sc, trig):
    files = sorted(PARTS.glob(f"{m}_{trig}_{sc}_s*.csv"))
    merged = OUT / f"runs_{m}_{trig}_{sc}.csv"
    if files:
        t = pd.concat([pd.read_csv(f) for f in files]).sort_values("seed").reset_index(drop=True)
    elif merged.exists():
        t = pd.read_csv(merged).sort_values("seed").reset_index(drop=True)
    else:
        return None
    assert t.seed.is_unique, (m, sc, trig)
    if t.seed.tolist() != SEEDS:
        return None
    assert set(t.trigger) == {trig} and set(t.scenario) == {sc}
    if files:
        t.to_csv(merged, index=False)
    return t


def paired(d, rng):
    d = np.where(np.abs(d) < 1e-9, 0.0, d)
    idx = rng.integers(0, d.size, size=(N_BOOT, d.size))
    means = d[idx].mean(axis=1)
    nz = d[d != 0]
    p = float(stats.wilcoxon(nz, method="approx", correction=True).pvalue) if nz.size else 1.0
    sd = d.std(ddof=1)
    return {"diff": d.mean(), "ci_low": np.percentile(means, 2.5), "ci_high": np.percentile(means, 97.5),
            "wins": int((d > 0).sum()), "ties": int((d == 0).sum()), "losses": int((d < 0).sum()),
            "dz": d.mean() / sd if sd > 0 else 0.0, "p": p}


def fp(p):
    if pd.isna(p):
        return "-"
    return f"{p:.2g}" if p < 0.001 else f"{p:.3f}"


def main():
    partial = "--partial" in sys.argv
    rng = np.random.default_rng(20270102)
    rows, grows, split = [], [], []
    done = []
    for sc, trig in CELLS:
        tabs = {m: load(m, sc, trig) for m in METHODS}
        if any(v is None for v in tabs.values()):
            missing = [m for m, v in tabs.items() if v is None]
            print(f"incomplete: {sc} {trig}: {', '.join(missing)}")
            if not partial:
                if (sc, trig) in CELLS[:2]:
                    raise SystemExit("Primary cell incomplete.")
            continue
        done.append((sc, trig))
        saved = {}
        for m in ("novel", "greedy-fleet"):
            o = pd.read_csv(TRIG / f"runs_{m}_{trig}_{sc}.csv").sort_values("seed").reset_index(drop=True)
            assert o.seed.tolist() == SEEDS
            t = tabs[m]
            for c in ("completionRate", "nCompleted", "nDeadlineMiss"):
                assert np.allclose(o[c].to_numpy(), t[c].to_numpy()), (m, sc, trig, c, "rerun differs from saved trigger study")
            saved[m] = o

        def comp(m):
            return 100 * (saved[m] if m in saved else tabs[m]).completionRate.to_numpy()

        cell_rows = []
        for m in METHODS:
            t = tabs[m]
            src = saved.get(m, t)
            calls = t.nPlanCalls.sum()
            r = {"scenario": sc, "trigger": trig, "method": m, "runs": len(t),
                 "completion_pct": comp(m).mean(),
                 "deadline_misses": int(src.nDeadlineMiss.sum()),
                 "plan_ms_median": t.solver_ms_median.median(),
                 "work_per_call": t.work_sum.sum() / calls,
                 "work_per_mission": t.work_sum.mean(),
                 "calls_per_mission": t.nPlanCalls.mean(),
                 "R_time": src.R_time.mean(), "CRI": src.CRI.mean()}
            if m in ("ms-greedy", "plain-lns"):
                r["target_work_per_call"] = (t.target_mean * t.nPlanCalls).sum() / calls
                r["work_over_target"] = t.work_sum.sum() / (t.target_mean * t.nPlanCalls).sum()
            if m == "ms-greedy":
                r["starts_per_call"] = (t.starts_mean * t.nPlanCalls).sum() / calls
            if m != "novel":
                r.update(paired(comp("novel") - comp(m), rng))   # NOVEL minus method
            cell_rows.append(r)
            if m != "greedy-fleet":
                grows.append({"scenario": sc, "trigger": trig, "method": m,
                              **paired(comp(m) - comp("greedy-fleet"), rng)})  # method minus greedy
        ct = {r["method"]: r for r in cell_rows}
        adj = holm([ct[m]["p"] for m in CONTRASTS])
        for m, a in zip(CONTRASTS, adj):
            ct[m]["p_holm"] = a
        rows.extend(cell_rows)
        n = tabs["novel"]; calls = n.nPlanCalls.sum()
        g = (n.novel_greedy_mean * n.nPlanCalls).sum() / calls
        d = (n.novel_drop_mean * n.nPlanCalls).sum() / calls
        l = (n.novel_lns_mean * n.nPlanCalls).sum() / calls
        total = n.work_sum.sum() / calls
        split.append({"scenario": sc, "trigger": trig, "greedy_start": g, 
                      "ejection": d, "lns": l, "total": total,
                      "ejection_share_pct": 100 * d / total})
    s = pd.DataFrame(rows)
    gs = pd.DataFrame(grows)
    ws = pd.DataFrame(split)
    s.to_csv(OUT / "summary_final.csv", index=False)
    gs.to_csv(OUT / "summary_vs_greedy.csv", index=False)
    ws.to_csv(OUT / "summary_novel_work.csv", index=False)

    md = []
    for sc, trig in done:
        c = s[(s.scenario == sc) & (s.trigger == trig)]
        md += [f"### {LABEL[sc, trig]}", "",
               "| Method | Completion % | NOVEL - method, pp [95% CI] | W/T/L | dz | Wilcoxon p | Holm p |",
               "|---|---:|---|---|---:|---:|---:|"]
        for _, r in c.iterrows():
            if r.method == "novel":
                md.append(f"| NOVEL | {r.completion_pct:.2f} | - | - | - | - | - |")
            else:
                h = fp(r.p_holm) if r.method in CONTRASTS else "outside family"
                md.append(f"| {r.method.upper()} | {r.completion_pct:.2f} | {r['diff']:+.2f} [{r.ci_low:.2f}, {r.ci_high:.2f}] | "
                          f"{int(r.wins)}/{int(r.ties)}/{int(r.losses)} | {r.dz:.2f} | {fp(r.p)} | {h} |")
        md += ["", "| Method | Deadline misses | Median plan ms | Mean work per call | Matched NOVEL work | Work / matched | R_time | CRI |",
               "|---|---:|---:|---:|---:|---:|---:|---:|"]
        for _, r in c.iterrows():
            matched = f"{r.target_work_per_call:.0f}" if r.method in ("ms-greedy", "plain-lns") else "-"
            ratio = f"{r.work_over_target:.3f}" if r.method in ("ms-greedy", "plain-lns") else "-"
            md.append(f"| {r.method.upper()} | {int(r.deadline_misses):,} | {r.plan_ms_median:.1f} | {r.work_per_call:,.0f} | "
                      f"{matched} | {ratio} | {r.R_time:.4f} | {r.CRI:.4f} |")
        md.append("")
    md += ["### Each method against whole-fleet greedy (descriptive)", "",
           "| Method | " + " | ".join(LABEL[c] for c in done) + " |",
           "|---|" + "---|" * len(done)]
    for m in [x for x in METHODS if x != "greedy-fleet"]:
        vals = []
        for sc, trig in done:
            r = gs[(gs.scenario == sc) & (gs.trigger == trig) & (gs.method == m)].iloc[0]
            vals.append(f"{r['diff']:+.2f} [{r.ci_low:.2f}, {r.ci_high:.2f}]")
        md.append(f"| {m.upper()} | " + " | ".join(vals) + " |")
    md += ["", "### Breakdown of NOVEL's work per replan", "",
           "| Cell | Greedy start | Start evaluation + ejection step | LNS | Total | Start evaluation + ejection share |",
           "|---|---:|---:|---:|---:|---:|"]
    for _, r in ws.iterrows():
        md.append(f"| {LABEL[r.scenario, r.trigger]} | {r.greedy_start:,.0f} | {r.ejection:,.0f} | "
                  f"{r.lns:,.0f} | {r.total:,.0f} | {r.ejection_share_pct:.1f}% |")
    (OUT / "tables.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    plots(s, gs, done)


def plots(s, gs, done):
    if not done:
        return
    folder = HERE / "plots"
    folder.mkdir(exist_ok=True)

    def layout():
        if len(done) == 1:
            fig, ax = plt.subplots(1, 1, figsize=(7, 4.8))
            return fig, [ax]
        ncol = 2
        nrow = int(np.ceil(len(done) / 2))
        fig, axes = plt.subplots(nrow, ncol, figsize=(13, 4.6 * nrow), squeeze=False)
        axes = list(axes.flat)
        for ax in axes[len(done):]:
            ax.set_visible(False)
        return fig, axes

    fig, axes = layout()
    for ax, (sc, trig) in zip(axes, done):
        c = s[(s.scenario == sc) & (s.trigger == trig)].set_index("method").loc[CONTRASTS[::-1]]
        y = np.arange(len(c))
        ax.errorbar(c["diff"], y, xerr=[c["diff"] - c.ci_low, c.ci_high - c["diff"]], fmt="o", capsize=3, color="#7b3fa0")
        ax.axvline(0, color="0.3", lw=1)
        ax.set_yticks(y, [m.upper() for m in c.index])
        ax.set_title(LABEL[sc, trig])
        ax.set_xlabel("NOVEL minus method, completion (pp)")
        ax.grid(alpha=0.3)
    fig.suptitle("NOVEL against equal-compute baselines and ablations (paired bootstrap 95% CI)")
    fig.tight_layout()
    fig.savefig(folder / "novel_vs_baselines_ablations.png", dpi=150)
    plt.close(fig)

    fig, axes = layout()
    for ax, (sc, trig) in zip(axes, done):
        c = gs[(gs.scenario == sc) & (gs.trigger == trig)].set_index("method")
        order = [m for m in ["novel"] + CONTRASTS][::-1]
        c = c.loc[order]
        colors = ["#7b3fa0" if m == "novel" else "#5a9e6f" if m == "ms-greedy" else "#146bb3" if m == "plain-lns" else "#9aa5b1"
                  for m in order]
        xerr = [c["diff"] - c.ci_low, c.ci_high - c["diff"]]
        ax.barh([m.upper() for m in order], c["diff"], color=colors, xerr=xerr, capsize=3)
        ax.axvline(0, color="0.3", lw=1)
        ax.set_title(LABEL[sc, trig])
        ax.set_xlabel("Completion minus whole-fleet greedy (pp)")
        ax.grid(axis="x", alpha=0.3)
        ax.set_axisbelow(True)
    fig.suptitle("Equal-compute baselines and NOVEL ablations against whole-fleet greedy")
    fig.tight_layout()
    fig.savefig(folder / "methods_vs_greedy.png", dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    main()
