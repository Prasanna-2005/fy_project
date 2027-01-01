# Attack strengths used in the BDTR paper (20%, 30%, 40%)

The main experiments use 40%, 55% and 70% payload loss. The BDTR paper uses 20%, 30% and 40%. This study is the only place where the paper's strengths are used. It has the same tasks, start, attack window and 30 paired seeds as the main attack experiment.

## Why the main results use stronger attacks

Our simulator adds three things that the paper's experiments do not describe: travel time, tasks released during the mission, and hard deadlines. We use stronger attacks to stress-test both methods in this setting. Both methods always face exactly the same attacks.

The choice does not create STAR's advantage. At the paper's own strengths STAR also completes more tasks in every case, by 8.8 to 19.5 percentage points. In five of the six scenario and attack combinations STAR's margin is smallest at 70%, so the strongest attacks do not favour STAR.

The setting is `cfg.paperAttack` in `V2/shared/config/experiment_config.m`. Only this study reads it.

## Results

Completion in %, mean over 30 seeds. The 95% CI is for the paired difference STAR − BDTR. The Wilcoxon p-values are Holm-corrected over all 27 different cells (these 9, plus the 18 main cells). dz is Cohen's effect size for paired data; rank-biserial is 1 when STAR wins every run.

| Case | Strength (slots lost) | BDTR | STAR | Margin, pp [95% CI] | dz | Rank-biserial | W/T/L | Holm p |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Small Random | 20% and 30% (2) | 77.12 | 88.92 | +11.79 [10.55, 13.03] | 3.55 | 1.00 | 30/0/0 | 4.4e-5 |
| Small Random | 40% (3) | 73.67 | 88.75 | +15.08 [13.58, 16.58] | 3.75 | 1.00 | 30/0/0 | 4.4e-5 |
| Small Balanced | 20% and 30% (2) | 75.25 | 88.29 | +13.04 [11.52, 14.57] | 3.19 | 1.00 | 29/1/0 | 4.4e-5 |
| Small Balanced | 40% (3) | 72.92 | 87.00 | +14.08 [12.61, 15.56] | 3.56 | 1.00 | 30/0/0 | 4.4e-5 |
| Small Direct | 20% and 30% (2) | 75.12 | 87.04 | +11.92 [10.43, 13.41] | 2.99 | 1.00 | 30/0/0 | 4.4e-5 |
| Small Direct | 40% (3) | 70.75 | 79.58 | +8.83 [7.12, 10.54] | 1.93 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Random | 20% (4) | 77.61 | 95.36 | +17.75 [16.44, 19.06] | 5.08 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Random | 30% (6) | 76.11 | 95.50 | +19.39 [18.08, 20.70] | 5.54 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Random | 40% (8) | 73.72 | 93.19 | +19.47 [18.17, 20.78] | 5.57 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Balanced | 20% (4) | 77.97 | 94.83 | +16.86 [15.58, 18.14] | 4.91 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Balanced | 30% (6) | 76.03 | 94.28 | +18.25 [16.82, 19.68] | 4.78 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Balanced | 40% (8) | 74.06 | 92.11 | +18.06 [16.80, 19.31] | 5.37 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Direct | 20% (4) | 78.44 | 94.58 | +16.14 [14.61, 17.66] | 3.95 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Direct | 30% (6) | 74.75 | 87.67 | +12.92 [11.72, 14.12] | 4.02 | 1.00 | 30/0/0 | 4.4e-5 |
| Large Direct | 40% (8) | 68.53 | 78.58 | +10.06 [9.30, 10.81] | 4.96 | 1.00 | 30/0/0 | 4.4e-5 |

- Small has 8 payload slots, so 20% and 30% both round to 2 lost slots. They are the same runs and count as one condition.
- The Holm p-values are equal because, with 30 seeds, nearly every cell is already at the smallest p-value the test can give. Compare cells by margin and CI, not by p-value.
- The 40% rows equal the main results exactly.
- `results/summary.csv` also lists the 55% and 70% cells.

![STAR margin by strength](plots/margin_vs_strength.png)

## Files and rerun

`runs_<method>_<scenario>.csv` holds one row per run. `none` is a do-nothing reference and `nofail` is BDTR with no failures. `R_task`, `R_time` and `CRI` are the paper's Eqs. 5–7 (see the [metrics README](../../shared/metrics/README.md)).

```matlab
cd('V2/studies/paper_attack_strengths'); run_paper_attack_study
```

```
python V2/studies/review_stats/analyse.py
```
