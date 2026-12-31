# Held-out seeds

STAR's components were chosen from ablations on attack seeds 1–30, and Monte Carlo seeds 1001–1300 were seen during development. Seeds 2001–2100 were not used for any design choice. The setting is the Monte Carlo one (Random, 55%).

| Data | Scenario | BDTR % | STAR % | Margin, pp [95% CI] | dz | W/T/L |
|---|---|---:|---:|---:|---:|---:|
| Held-out, 100 seeds | Small | 68.65 | 81.49 | +12.84 [12.00, 13.68] | 3.04 | 100/0/0 |
| Held-out, 100 seeds | Large | 71.13 | 88.63 | +17.51 [16.76, 18.26] | 4.61 | 100/0/0 |
| Monte Carlo, 300 seeds | Small | 68.24 | 81.24 | +13.00 [12.52, 13.47] | 3.09 | 299/0/1 |
| Monte Carlo, 300 seeds | Large | 70.99 | 88.74 | +17.74 [17.28, 18.20] | 4.40 | 300/0/0 |

The margins agree, so there is no sign that the main result depends on the seeds used in development. The held-out seeds come from the same generator, so this does not test other kinds of missions.

`results/summary.csv` also has the attack experiment averaged per seed.

```matlab
cd('V2/studies/heldout_seeds'); run_heldout_study
```

```
python V2/studies/review_stats/analyse.py
```
