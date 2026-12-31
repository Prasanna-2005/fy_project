# Corrections for the BDTR and STAR documents

Each item says where to paste the text. The headline completion numbers do not change. Of 240 table values checked against the result CSVs, 238 match; the other two are rounding (item 9).

## BDTR document

### 1. Section 4: starting rule

Replace "This guarantees that any performance difference between BDTR and STAR comes strictly from how they recover after payload failures." with:

> Both methods therefore differ only in what they do when a payload failure triggers replanning.

Replace "This is the published BDTR rule and the default for all main experiments." with:

> This is the default for all main experiments. The BDTR paper does not state how tasks are first assigned, so this order is our choice.

### 2. Section 6: our reading of the algorithm

Add at the end of Section 6.2:

> The paper leaves some details open. We sort invalidated tasks by priority, take the first compatible waiting task as the "optimal" task, and never pull back a task that is already being executed. The last rule is our addition.

### 3. Section 9.2: resilience metrics

The project now uses the paper's own equations as its official resilience metrics. In Table 5, keep the names R_task, R_time and CRI and the "[1]" citations, but replace the definitions:

| Metric | Definition | CSV column |
|---|---|---|
| Task Resilience (R_task) | Eq. 5 of [1]: (completed tasks + 0.5 × salvaged tasks) / number of tasks | `R_task` |
| Time Resilience (R_time) | Eq. 6 of [1]: 1 − recovery time / (680 s − first failure time) | `R_time` |
| Composite Resilience Index (CRI) | Eq. 7 of [1]: average of R_task and R_time | `CRI` |

Remove "Post-Failure Completion-Time Resilience" and any text saying that R_task uses task priorities. Replace every R_task, R_time and CRI value in the result tables and figures with the values in item 5; the old values came from our own scores.

Add:

> Completion rate and deadline misses are the headline metrics. R_task, R_time and CRI follow Eqs. 5–7 of the BDTR paper.

If you want to mention our own scores (priority-weighted completion, completion-time score and completion-timeliness score), put them in an appendix as secondary scores. Their values are in `V2/studies/own_metrics/README.md`.

### 4. New section: Differences from the BDTR paper's setup

> | Item | BDTR paper | This project | Reason |
> |---|---|---|---|
> | Travel | Left out of the experiments | 5 m/s straight-line flight | Travel decides whether a moved task can still be finished |
> | Deadlines | In the model (constraint C3), but none described in the experiments | Every task has a hard deadline | Late recovery should count as failure |
> | Mission length | Not stated | 680 s | Longer than the latest possible deadline, so no task is cut off by the end |
> | Task release | No staggered release described | 40% at the start, the rest over 0–225 s | Tasks arrive during the mission |
> | Failure times | About 15, 25, 35 and 45 s | Random within 67.5–270 s | Failures happen while tasks are active |
> | Attack strength | 20%, 30%, 40% | 40%, 55%, 70% in the main results; 20%, 30%, 40% in a separate study | Our simulator adds travel, staggered releases and hard deadlines; stronger attacks stress-test both methods. STAR also wins at the paper's strengths (item 12) |
> | Metrics | Eqs. 5–7 | Completion and deadline misses first; Eqs. 5–7 for resilience | Eqs. 5–7 do not include deadlines or travel |
> | Baselines | RRAM and SROM | BDTR and a deadline-aware greedy rule | RRAM and SROM are not implemented here |
>
> Because of these differences, our BDTR results should not be compared directly with the numbers in the paper.

### 5. New subsection: resilience results (Eqs. 5–7)

> Eqs. 5–7 were computed as printed. The paper does not define the maximum task rate, the time window or when throughput is "steady". We use the number of tasks, the time from the first failure to 680 s, and 10 s without change.
>
> | Data | R_task (BDTR / STAR) | R_time (BDTR / STAR) | CRI (BDTR / STAR) |
> |---|---:|---:|---:|
> | Monte Carlo Small | 0.728 / 0.893 | 0.869 / 0.873 | 0.798 / 0.883 |
> | Monte Carlo Large | 0.757 / 0.974 | 0.801 / 0.786 | 0.779 / 0.880 |
> | Attack Small | 0.689 / 0.827 | 0.869 / 0.868 | 0.779 / 0.847 |
> | Attack Large | 0.707 / 0.889 | 0.794 / 0.778 | 0.751 / 0.834 |
>
> STAR is better on R_task and CRI everywhere. On R_time it is slightly but significantly worse in Large, about equal in Attack Small and only just better in Monte Carlo Small.
>
> R_task is not limited to 1. A salvaged task counts 1.5, so a run that completes nearly all tasks and salvages many can pass 1. This happens for STAR in 24 of 300 Monte Carlo runs in Small and 99 of 300 in Large, and never for BDTR. We report the value as the equation gives it, without a cap. The equations have no term for deadlines or travel, and throughput also falls when tasks expire or a drone finishes early. Completion and deadline misses are therefore the headline metrics.

### 6. Section 2.4: deadline rule

> In each 1 s tick, the deadline check runs before drones move and complete work. A task must therefore finish on a tick strictly before its deadline. Allowing a finish on the deadline tick itself changes Monte Carlo completion by at most 0.06 percentage points for either method.

## STAR document

### 7. Section 9: ablation statistics

Replace the p-value columns of Table 10 with this table. The completion changes are the same as before.

> | Removed component | Small, pp [95% CI] | Holm p | Large, pp [95% CI] | Holm p |
> |---|---:|---:|---:|---:|
> | A7: fleet-wide screening | −2.99 [−3.69, −2.28] | 1.7e-5 | −2.47 [−2.85, −2.10] | 1.4e-5 |
> | A5: Phase C refinement | −0.67 [−1.14, −0.21] | 0.027 | −1.29 [−1.55, −1.03] | 2.3e-5 |
> | A3: relocation chains | −0.17 [−0.69, +0.36] | 0.91 (n.s.) | −1.00 [−1.29, −0.71] | 4.4e-5 |
> | A4: priority displacement | +0.08 [−0.24, +0.39] | 0.94 (n.s.) | −0.04 [−0.19, +0.10] | 0.91 (n.s.) |
>
> Tests are paired Wilcoxon signed-rank tests. The six cases that share a seed also share the same tasks, so they are averaged first, giving 30 values per test. P-values are Holm-corrected over all eight tests.

Replace takeaways 1 to 3 with:

> 1. Fleet-wide screening (A7) is the largest contributor: removing it costs 2.99 pp in Small and 2.47 pp in Large (Holm-corrected p below 0.0001 in both).
> 2. Phase C refinement (A5) gives a small significant gain in both scenarios. Relocation chains (A3) help in Large (+1.00 pp) but have no significant effect in Small.
> 3. Priority displacement (A4) has no significant effect on completion in either scenario. It is kept as a design choice, not because the results show a benefit.

### 8. Section 10: conclusion

Replace "This confirms that STAR's advantage comes from its deadline- and slack-aware recovery, not from the starting rule." with:

> STAR's advantage does not depend on which of these two starting orders is used.
>
> A further test replaced each payload failure with a harmless one, so both methods were triggered at the usual times but lost nothing. STAR still led by 15.44 pp (Small) and 16.87 pp (Large), compared with 13.00 pp and 17.74 pp under real failures. Most of STAR's advantage therefore comes from deadline-aware replanning at the failure times, not from recovering the lost payload itself.

In Section 1, replace "solves this recovery problem directly while keeping" with "replans the whole fleet's queues with deadlines in mind whenever a payload fails, while keeping".

In Section 11, change "isolating recovery performance" to "so the two methods differ only in replanning".

### 9. Small corrections

- Table 7: Balanced 0.40 is +18.06 (not +18.05), and Direct 0.40 is +10.06 (not +10.05).
- Table 5: delete the `star_helpers.m` row. The file has been removed.
- Cover page and Section 1 (both documents): the branch is no longer `demo-ui`.
- Sections 8 and 9: use the metric definitions from item 3 and the values from item 5.

### 10. Section 3.6: Phase C overload term (no change needed)

Eq. 9 is correct. The receiving drone's overload grows by 1 if it is already at or above the limit, and the giving drone's overload falls by 1 if it is above the limit. This is exactly how L2 in Eq. 11 changes when one task moves. If you want to make it clearer, add:

> The two indicators in Eq. 9 give the exact change in L2 for a one-task move.

### 11. Section 12: new limitations

> 5. Design seeds: components A1, A2 and A6 were removed after ablations on attack seeds 1–30, so the attack results are partly in-sample. On 100 seeds not used in development (2001–2100), the margins were +12.84 pp (Small) and +17.51 pp (Large), close to the main results.
> 6. Parameters: we have no record of how μ, τ̄ and λ_m were chosen, and no sensitivity study.
> 7. Baselines: a simple whole-fleet greedy rule completes slightly more tasks than STAR (item 13), so STAR's extra steps are not shown to be needed in this setup.

### 12. New results: the paper's attack strengths

> The main experiments use 40%, 55% and 70% payload loss, while the BDTR paper uses 20%, 30% and 40%. Our simulator adds travel time, staggered task releases and hard deadlines, and we use stronger attacks to stress-test both methods in this setting. The table shows that STAR also wins at the paper's own strengths.

> | Case | 20% (BDTR / STAR) | 30% (BDTR / STAR) | 40% (BDTR / STAR) |
> |---|---:|---:|---:|
> | Small Random | 77.12 / 88.92 | same runs as 20% | 73.67 / 88.75 |
> | Small Balanced | 75.25 / 88.29 | same runs as 20% | 72.92 / 87.00 |
> | Small Direct | 75.12 / 87.04 | same runs as 20% | 70.75 / 79.58 |
> | Large Random | 77.61 / 95.36 | 76.11 / 95.50 | 73.72 / 93.19 |
> | Large Balanced | 77.97 / 94.83 | 76.03 / 94.28 | 74.06 / 92.11 |
> | Large Direct | 78.44 / 94.58 | 74.75 / 87.67 | 68.53 / 78.58 |
>
> Completion in %, 30 paired seeds. All differences are significant (Wilcoxon, Holm-corrected over 27 cells, p = 4.4e-5). In Small, 20% and 30% both mean two lost payload slots, so they are one condition.

### 13. New results: deadline-aware greedy baseline (changes the main claim)

Add this section to the results:

> We added a baseline that uses deadlines in the simplest way. After a failure, it takes tasks by earliest deadline and inserts each one where it adds the least time without making an on-time task late. One version re-inserts only the affected tasks; the other re-inserts every waiting task in the fleet, the same scope as STAR.
>
> | Completion, % | BDTR | Greedy (affected) | Greedy (whole fleet) | STAR | STAR − Greedy (whole fleet), pp [95% CI] |
> |---|---:|---:|---:|---:|---:|
> | Monte Carlo Small | 68.24 | 72.67 | 82.62 | 81.24 | −1.38 [−1.73, −1.03] |
> | Monte Carlo Large | 70.99 | 77.73 | 89.82 | 88.74 | −1.09 [−1.35, −0.83] |
> | Attack Small | 65.02 | 68.56 | 77.29 | 75.94 | −1.36 [−1.80, −0.91] |
> | Attack Large | 67.36 | 72.36 | 83.10 | 82.40 | −0.70 [−0.99, −0.41] |
>
> STAR clearly beats BDTR and the affected-only greedy rule. The whole-fleet greedy rule completes slightly more tasks than STAR (all four differences are significant after Holm correction) and plans faster.

Change the main claim in the abstract, Section 1 and Section 10 of the STAR document. Remove any statement that STAR's insertion cost, relocation chains or refinement cause the improvement over BDTR. Use:

> After a payload failure, replanning the whole fleet's queues with deadlines completes 11 to 19 percentage points more tasks than BDTR, which reassigns tasks without using deadlines. Repairing only the affected tasks gives about a third of this gain. A simple earliest-deadline greedy rule is enough to reach it; STAR's extra steps did not improve on it in our tests.

The ablation results (item 7) are still correct, but they compare STAR with reduced versions of itself. They do not show that those parts are needed compared with a simpler method.
