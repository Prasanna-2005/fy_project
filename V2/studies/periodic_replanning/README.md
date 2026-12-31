# Periodic replanning

In the main results, methods replan only when a payload fails. Here STAR and the whole-fleet greedy also replan every 60, 30 or 10 s. It uses the 300 Monte Carlo missions. The option is `cfg.replanEverySec` in `V2/GREEDY/matlab/greedy_sim.m`; it is off by default.

Completion, %:

| Replanning | Small: STAR | Small: Greedy | Large: STAR | Large: Greedy |
|---|---:|---:|---:|---:|
| Failures only | 81.24 | 82.62 | 88.74 | 89.82 |
| + every 60 s | 84.62 | 86.35 | 90.74 | 91.60 |
| + every 30 s | 86.00 | 87.42 | 92.30 | 93.26 |
| + every 10 s | 86.50 | 87.73 | 93.29 | 93.96 |

STAR minus greedy with the same timer, pp [95% CI]:

| Timer | Small | Large |
|---|---:|---:|
| 60 s | −1.73 [−2.05, −1.41] | −0.86 [−1.10, −0.61] |
| 30 s | −1.42 [−1.76, −1.07] | −0.95 [−1.22, −0.68] |
| 10 s | −1.23 [−1.57, −0.88] | −0.67 [−0.92, −0.42] |

All differences are significant (Wilcoxon, Holm-corrected over 18 tests, p below 1e-6).

![Completion with periodic replanning](plots/periodic_replanning.png)

- A timer helps both methods: about 5 pp in Small and 4 to 5 pp in Large at 10 s. Most of the gain is there at 30 s.
- STAR stays slightly behind the greedy rule at every setting.
- A likely reason a timer helps is that new tasks arrive by BDTR's rule, which ignores deadlines, and the next replan corrects this.
- The simulator has no cost for replanning or for sending new plans to UAVs, so very frequent replanning looks better here than it would in practice.

```matlab
cd('V2/studies/periodic_replanning'); run_periodic_study
```

```
python V2/studies/review_stats/compare_methods.py
```
