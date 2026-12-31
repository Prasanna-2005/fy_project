# Do-nothing reference

The main cases with no reallocation after a failure. Tasks whose UAV loses the needed payload are dropped and never reassigned; UAVs continue with the tasks they can still do.

It shows how much fleet throughput (the paper's Eq. 4) each method regains, which is the idea behind the BDTR paper's Fig. 6b.

Mean throughput after the first failure, as a gain over doing nothing. Attack runs are averaged per seed. Wilcoxon p-values are Holm-corrected over the 4 tests.

| Data | BDTR | STAR | STAR − BDTR [95% CI] | dz | Holm p |
|---|---:|---:|---:|---:|---:|
| Monte Carlo Small | 0.044 | 0.079 | +0.035 [0.032, 0.038] | 1.39 | 2.4e-48 |
| Monte Carlo Large | 0.100 | 0.124 | +0.025 [0.021, 0.029] | 0.69 | 3.5e-24 |
| Attack Small | 0.038 | 0.066 | +0.028 [0.025, 0.031] | 3.20 | 3.7e-6 |
| Attack Large | 0.074 | 0.080 | +0.006 [0.001, 0.012] | 0.42 | 0.022 |

Throughput here depends on which UAVs have tasks queued. It also falls when tasks expire or a UAV finishes early, so completion remains the headline metric.

```matlab
cd('V2/studies/do_nothing_reference'); run_do_nothing_reference
```

```
python V2/studies/review_stats/analyse.py
```
