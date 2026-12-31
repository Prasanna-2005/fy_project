# Is STAR's gain recovery, or replanning?

STAR replans the whole fleet each time a payload fails. Each failure therefore does two things: it removes a payload, and it gives STAR a chance to improve a schedule that ignored deadlines from the start. This study separates the two.

**Harmless failures:** at each real failure time, the same UAV instead loses a dummy payload that no task needs. Both methods are triggered at the usual moments, but nothing is lost. No algorithm code is changed. The cases are the 300 Monte Carlo seeds.

## Results (completion, %)

| Case | Small | Large |
|---|---:|---:|
| No failures, so no replanning | 80.04 | 81.71 |
| BDTR, harmless failures | 79.97 | 81.62 |
| STAR, harmless failures | 95.41 | 98.49 |
| BDTR, real failures | 68.24 | 70.99 |
| STAR, real failures | 81.24 | 88.74 |

| Comparison | Small, pp [95% CI] | Large, pp [95% CI] |
|---|---:|---:|
| STAR − BDTR, harmless failures | +15.44 [15.04, 15.84] | +16.87 [16.52, 17.22] |
| STAR − BDTR, real failures | +13.00 [12.52, 13.47] | +17.74 [17.28, 18.20] |
| Cost of real failures to BDTR | −11.72 [−12.36, −11.09] | −10.62 [−11.07, −10.18] |
| Cost of real failures to STAR | −14.17 [−14.99, −13.35] | −9.75 [−10.33, −9.17] |

All comparisons have a Holm-corrected Wilcoxon p below 0.001. The full table is `results/summary.csv`.

![Completion with real and harmless failures](plots/trigger_control.png)

## What it means

- STAR's margin is about as large when no capability is lost. Most of its advantage over BDTR comes from deadline-aware replanning at the failure times, not from handling the lost payload.
- STAR does not lose clearly less than BDTR when payloads really fail: it loses more in Small and slightly less in Large. STAR starts near 100% in the harmless case, so it also has more to lose.
- The completion results do not change. The explanation does: describe STAR as deadline-aware replanning triggered by failures.
- The next test was a baseline that also replans with deadlines. It confirms this reading: a simple whole-fleet greedy rule matches and slightly beats STAR ([greedy README](../../GREEDY/README.md)).

## Rerun

```matlab
cd('V2/studies/trigger_control'); run_trigger_control_study
```

```
python V2/studies/review_stats/analyse.py
```
