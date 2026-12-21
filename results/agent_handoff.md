# Agent handoff: Stage 2 to Stage 4

Tables are generated from the pipeline store. Run mode dev, 200 worlds per cell, 40 worlds x 10 replays for M-3. Intervals are 95% and not corrected for multiple comparisons.

## Test verdicts

| Suite | Verdict | Assertions | Seconds |
|:--|:--|:--|:--|
| test_g0.R | PASS |    875 | 180 |
| test_s1.R | PASS |    437 | 107 |
| test_s2.R | PASS |   2048 |  93 |
| test_s3.R | PASS | 206106 | 213 |
| test_fast.R | PASS |    353 |  75 |

## Runtime

- Dev pipeline on the C++ engine, 12 workers: 2 min 53 s, with the R test suites already cached.
- R core, same design: 33 min before it stopped at aggregation.
- Prod (2,000 worlds): not run. Rough projection 10-15 min; run it with `CO_EVO_RUN_MODE=prod`.
- The C++ engine returned identical() world summaries for all 12,800 factorial worlds first simulated in R.

## Candidate R- rows (for the author to accept or reject)

Main effects, each averaged over the other two switches, paired by world.

| Metric | Scenario | S1 | S2 | S3 |
|:--|:--|:--|:--|:--|
| n_firms_T | 1/F | 0.748 [0.671, 0.824] | 0.022 [-0.053, 0.098] | 0.000 [0.000, 0.000] |
| modularity_T | 1/F | 0.012 [0.002, 0.023] | 0.006 [-0.004, 0.017] | 0.000 [0.000, 0.000] |
| killed_superior_rate | 1/F | 0.089 [0.063, 0.115] | 0.047 [0.019, 0.074] | 0.000 [0.000, 0.000] |
| final_hist_regret | 1/F | -0.044 [-0.063, -0.026] | -0.003 [-0.021, 0.015] | 0.000 [0.000, 0.000] |
| n_firms_T | 0.5 | 1.671 [1.579, 1.764] | 0.081 [-0.003, 0.165] | -0.066 [-0.139, 0.006] |
| modularity_T | 0.5 | -0.048 [-0.055, -0.040] | -0.007 [-0.013, 0.000] | -0.017 [-0.021, -0.012] |
| killed_superior_rate | 0.5 | -0.060 [-0.086, -0.034] | 0.067 [0.045, 0.088] | 0.003 [-0.004, 0.010] |
| final_hist_regret | 0.5 | -0.043 [-0.053, -0.033] | 0.004 [-0.007, 0.015] | -0.003 [-0.010, 0.005] |
| n_firms_T | 0.7 | 2.559 [2.446, 2.672] | 0.181 [0.072, 0.290] | -0.006 [-0.064, 0.051] |
| modularity_T | 0.7 | -0.042 [-0.049, -0.035] | -0.005 [-0.011, 0.001] | -0.008 [-0.011, -0.005] |
| killed_superior_rate | 0.7 | -0.162 [-0.196, -0.129] | 0.060 [0.029, 0.091] | 0.006 [-0.012, 0.023] |
| final_hist_regret | 0.7 | -0.007 [-0.013, -0.001] | -0.004 [-0.008, 0.001] | -0.002 [-0.005, 0.002] |
| n_firms_T | 1.0 | 1.617 [1.510, 1.725] | 0.255 [0.162, 0.348] | 0.005 [-0.009, 0.019] |
| modularity_T | 1.0 | 0.007 [0.002, 0.012] | 0.001 [-0.004, 0.005] | -0.002 [-0.003, -0.001] |
| killed_superior_rate | 1.0 | -0.600 [-0.649, -0.551] | -0.010 [-0.054, 0.034] | -0.001 [-0.010, 0.009] |
| final_hist_regret | 1.0 | -0.011 [-0.023, 0.000] | 0.004 [-0.007, 0.015] | -0.001 [-0.006, 0.003] |
| n_firms_T | mixed | 1.495 [1.379, 1.611] | 0.200 [0.094, 0.306] | 0.055 [-0.000, 0.110] |
| modularity_T | mixed | -0.005 [-0.011, 0.001] | 0.003 [-0.003, 0.008] | -0.011 [-0.015, -0.008] |
| killed_superior_rate | mixed | -0.128 [-0.165, -0.091] | 0.092 [0.059, 0.126] | -0.018 [-0.035, -0.001] |
| final_hist_regret | mixed | 0.000 [-0.006, 0.006] | -0.002 [-0.008, 0.003] | 0.001 [-0.003, 0.006] |
| n_firms_T | 30-60-90 | 18.226 [17.360, 19.093] | -0.454 [-1.187, 0.280] | 0.971 [0.410, 1.532] |
| modularity_T | 30-60-90 | -0.091 [-0.098, -0.083] | -0.001 [-0.007, 0.005] | -0.030 [-0.036, -0.024] |
| killed_superior_rate | 30-60-90 | -0.082 [-0.090, -0.075] | 0.003 [-0.004, 0.009] | 0.008 [0.002, 0.014] |
| final_hist_regret | 30-60-90 | -0.094 [-0.103, -0.086] | 0.000 [-0.008, 0.009] | 0.001 [-0.007, 0.008] |
| renewal_rate | 30-60-90 | -0.060 [-0.086, -0.033] | -0.011 [-0.037, 0.014] | -0.015 [-0.041, 0.010] |
| n_firms_T | 15-60-105 | 19.686 [18.860, 20.512] | -0.004 [-0.737, 0.730] | 0.664 [0.092, 1.236] |
| modularity_T | 15-60-105 | -0.101 [-0.108, -0.093] | 0.005 [-0.002, 0.011] | -0.049 [-0.056, -0.042] |
| killed_superior_rate | 15-60-105 | -0.065 [-0.075, -0.056] | 0.007 [-0.001, 0.016] | 0.013 [0.005, 0.021] |
| final_hist_regret | 15-60-105 | -0.082 [-0.091, -0.074] | 0.001 [-0.008, 0.009] | -0.001 [-0.010, 0.008] |
| renewal_rate | 15-60-105 | -0.069 [-0.094, -0.043] | -0.016 [-0.043, 0.010] | -0.026 [-0.054, 0.001] |
| n_firms_T | 45-60-75 | 17.157 [16.256, 18.059] | -0.182 [-0.924, 0.559] | 0.713 [0.083, 1.342] |
| modularity_T | 45-60-75 | -0.054 [-0.062, -0.047] | 0.003 [-0.004, 0.010] | -0.014 [-0.020, -0.007] |
| killed_superior_rate | 45-60-75 | -0.089 [-0.095, -0.084] | 0.007 [0.002, 0.012] | 0.006 [0.001, 0.010] |
| final_hist_regret | 45-60-75 | -0.116 [-0.124, -0.108] | 0.003 [-0.006, 0.011] | -0.003 [-0.011, 0.005] |
| renewal_rate | 45-60-75 | -0.049 [-0.075, -0.023] | -0.026 [-0.051, -0.001] | -0.013 [-0.036, 0.010] |

1. Candidate: S1 raises the number of firms at T in all eight scenarios and lowers historical regret at T in all three Exp 2 schedules.
2. Candidate: S1 lowers modularity at 0.5, 0.7 and in Exp 2, and lowers incumbent renewal in Exp 2. Modularity rises slightly at 1/F and 1.0. Part of the renewal fall may be mechanical (top two among more firms).
3. Candidate: S2 has no detectable main effect on modularity or historical regret at T. It raises the killed-superior rate at 1/F, 0.5, 0.7, mixed and 45-60-75, and lowers renewal in 45-60-75.
4. Candidate: S3 lowers modularity in all seven scenarios where it can operate, with no detectable gain in historical regret or renewal. In Exp 2 it slightly raises the number of firms and the killed-superior rate.

## D-7 (open): inherit minus redraw, cell 001

| Metric | 30-60-90 | 15-60-105 | 45-60-75 |
|:--|:--|:--|:--|
| n_firms_T | 0.020 [-0.185, 0.225] | -0.110 [-0.333, 0.113] | -0.095 [-0.291, 0.101] |
| modularity_T | -0.003 [-0.017, 0.011] | 0.012 [-0.002, 0.026] | 0.002 [-0.011, 0.015] |
| final_hist_regret | 0.015 [-0.007, 0.037] | -0.007 [-0.030, 0.017] | 0.002 [-0.018, 0.022] |
| renewal_rate | -0.007 [-0.060, 0.046] | 0.010 [-0.039, 0.059] | -0.022 [-0.071, 0.027] |

Recommendation: keep `redraw` as the default, since outcomes do not differ detectably. Use `inherit` whenever strategy survival is the question, because redraw resets the mean propensity each period.

## M-3 (open): fixed-I replays

| Metric | Cell | 1/F | 0.5 | 0.7 | 1.0 | mixed |
|:--|:--|:--|:--|:--|:--|:--|
| leader_entropy_norm | 000 | 0.48 [0.41, 0.55] | 0.62 [0.57, 0.67] | 0.70 [0.65, 0.74] | 0.66 [0.61, 0.71] | 0.65 [0.60, 0.69] |
| mean_survivor_jaccard | 000 | 0.46 [0.38, 0.54] | 0.30 [0.26, 0.34] | 0.32 [0.30, 0.35] | 0.66 [0.63, 0.68] | 0.46 [0.44, 0.48] |
| leader_entropy_norm | 001 | 0.48 [0.41, 0.55] | 0.62 [0.58, 0.67] | 0.71 [0.67, 0.75] | 0.66 [0.61, 0.71] | 0.64 [0.59, 0.69] |
| mean_survivor_jaccard | 001 | 0.46 [0.38, 0.54] | 0.30 [0.26, 0.34] | 0.33 [0.30, 0.35] | 0.66 [0.63, 0.69] | 0.47 [0.45, 0.49] |
| leader_entropy_norm | 010 | 0.55 [0.48, 0.61] | 0.73 [0.68, 0.77] | 0.71 [0.66, 0.76] | 0.69 [0.64, 0.74] | 0.64 [0.60, 0.68] |
| mean_survivor_jaccard | 010 | 0.38 [0.31, 0.45] | 0.24 [0.20, 0.27] | 0.30 [0.28, 0.33] | 0.63 [0.61, 0.65] | 0.44 [0.42, 0.46] |
| leader_entropy_norm | 100 | 0.72 [0.68, 0.77] | 0.71 [0.67, 0.75] | 0.78 [0.75, 0.81] | 0.70 [0.65, 0.75] | 0.72 [0.67, 0.76] |
| mean_survivor_jaccard | 100 | 0.25 [0.22, 0.28] | 0.39 [0.36, 0.41] | 0.61 [0.59, 0.63] | 0.86 [0.84, 0.88] | 0.63 [0.61, 0.65] |

Recommendation: make leader entropy the primary measure and report Jaccard overlap beside it. Overlap rises mechanically with the number of survivors. In cell 001 the initial propensities are redrawn in each replay.

## Anomalies and open points

- The co-option share rises after the first demand shift but falls after the second. Handover section 4 expected a spike after the shifts.
- "Rescued by debt" is parked. The report shows "borrowed and alive at T" for Exp 1 only; in Exp 2 that count is mostly new entrants.
- The best-ever killed rate is 1 in every Exp 2 world, so it carries no information there.
- The killed-superior rate has no chance benchmark; with 7 firms the top quartile is the top 2.
- The observer sets the killed-superior rate to 0 in worlds with no exits. At 1.0 with S1 on, 45-67% of worlds have none. Among worlds with exits in both cells, the S1 effect there is -0.271 [-0.362, -0.181] (n = 110), not -0.545. Consider whether M-2 should treat these worlds as missing.
- Historical regret is not evidence of elimination in Exp 1: the best-ever quality almost always belonged to a firm still alive, often the leader itself (target `best_ever_holder`). In Exp 2 it usually belonged to an exited firm.
- The Exp 2 firm-count gap to the published Figure 6 remains (see `tests/test_g0.R`).
- S1 is off if either `mu` or `delta` is 0. Loading the S3 hooks switches S3 on unless `extra = list(fixed_p_c = 0)`.

## Changes on 2026-12-21 (author's request)

- **D-4 search debt rule revised by the author.** A firm with R > 0 pays for tries as in S0. A firm with R <= 0 may make at most one try on credit per period, and never below -D (D = 3). A firm at -D cannot search until sales repay part of the debt. The previous rule let a firm keep trying within one period down to -D. Implemented in `R/ext_debt.R` (gate plus a per-period try mark set by the post-innovation hook, no core edit) and in `src/coev_engine.cpp`. `tests/test_s2.R` and `tests/test_fast.R` pass: the C++ engine is identical() to the R core under the new rule, and D = 0 is still identical() to S0. **The locked record (khawarzm/) and docs/model_and_experiment_spec.md still describe the old rule; the author should update them.**
- **Prod mode is now 10,000 worlds per cell**, as in the paper (dev stays 200). Review checks (`chk_*`, `bench_*`) use 2,000 worlds in prod because they run slow R-level code; M-3 uses 200 worlds.
- **Pipeline restructured for 10,000 worlds.** One branch now runs all 8 factorial cells on one batch of worlds (250 in prod, 25 in dev). Period data are kept as per-batch sums (n, sum, sum of squares), and world-paired period differences are formed inside the branch; raw period rows would need about 4 GB for Experiment 2 alone. `stats_to_ci()` reproduces `mean_ci()` exactly (checked on a test batch).
- **New comparison with the published figures** (`R/paper_compare.R`, report section "Our baseline against the published model"): values read by eye from Figures 3 to 7, a point-by-point scorecard, our figures in the paper's layout, the distribution of surviving firms, and two other readings of the Exp 2 measures (count after entry; leader share of all consumers).
- **Figure 5A reading.** The paper's caption says the data are for "firms that successfully innovate in every period"; for such firms attempts since the last success equal attempts within the period. Our within-period count matches the published values (dev: 3 of 4 regimes); the across-period count does not (67 to 203 against 10 to 38). Both are now recorded (`attempts_within`, `attempts`).

## Prod run, 2026-12-21 (10,000 worlds per cell)

- Full prod run from a dev store: 1 h 09 min wall time on 12 workers, 2,418 targets, no errors. The world audit passed all 10 checks.
- Worker time: exp1_sim 1 h 42 min, exp2_sim 2 h 23 min, sens_sim 1 h 37 min, d7_sim 14 min, m3_sim 5 min, m3_frozen_sim (R core) 46 min, best_ever_holder 14 min.
- After the switch to the extended engine (`src/coev_engine_ext.diff`), the benchmark and frozen replays reran in 3 min (397 targets). The results are identical to the slow versions (`tests/test_fast_ext.R`, 568 assertions).
- Replication: 12 of 69 published points lie within our 95% CI plus the reading error (27 of 69 at 200 worlds; the intervals narrowed and the means did not move). Under flat tastes all 10,000 worlds end with one firm (published mean 1.2). In Exp 2 the final count is 7.6 against 13.6 published. Fig 5A (attempts within the period) matches in all 4 regimes.
- The report prose still describes the 200-world run and the old D-4 rule; its tables and figures are 10,000-world.
