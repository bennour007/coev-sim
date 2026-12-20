# Review 2: the methodology issues checked against code and data

This review tests M1–M12 of `results/review_1_methodology.md` against what the code does. I re-derived the [store] figures I rely on and ran new simulations on the stored seeds. No repository file was changed except this one.

## Overall judgement

The engine does what the spec says, and the stored numbers are correct. The problems are in what the numbers are taken to mean. Reviewer 1 is right on most points, and on two the evidence is stronger than they claimed:

- **The noise result is a flat-demand result, not a demand-shift result.** With entry and constant demand there is no gain at β = 0.5, 0.7 or mixed, and the largest gain is under constant flat demand. Letting firms survive ten periods without sales, with no noise at all, gives 59–88% of the same gain.
- **The killed-superior rate is below chance in all eight scenarios.** Firms that were once superior exit *less* often than random exit would imply. The first line of the report's summary suggests the opposite.

One problem is new: **Experiment 1 does not match the published levels either**. The report calls the Experiment 2 firm count the "one known gap". It is not the only one (C1).

Reviewer 1 overstates three things: nothing replaces the leader in the flat phase (it is usually replaced), the S1 modularity effect is mainly a composition effect (in Experiment 2 it is not), and 0.81 is the benchmark for the killed-superior rate (the arithmetic is right, the benchmark is not).

## Summary table

| Issue | Reviewer 1 | My verdict | My severity |
|:--|:--|:--|:--|
| M1 S1 gain is not about demand shifts | major | **Confirmed**; mechanism partly confirmed | major |
| M2 Killed-superior rate and chance | major | **Confirmed, and stronger**: below chance everywhere | major |
| M3 Lock-in not measured | major | **Confirmed**; partly answerable with existing code | major |
| M4 Replays do not fix the start | major | **Confirmed** | major for section 6 |
| M5 Unequal doses, S3 off when measured | major | **Confirmed**; the nulls mostly survive | moderate |
| M6 Modularity effects built in or composition | major / moderate | **Partly confirmed**: S3 yes; S1 mostly no in Exp 2 | moderate |
| M7 "Renewal" is persistence | moderate | **Confirmed** by definition; less empty than claimed | moderate |
| M8 Exp 2 firm-count gap | moderate | Gap confirmed; cause **cannot be settled** | major for firm counts |
| M9 One average-quality scale | moderate | **Partly confirmed**: rescaling changes nothing at T; the polarised case stands | moderate |
| M10 Nulls and additivity too firm | moderate | **Confirmed** for additivity; S2 and S3 nulls on regret are fairly tight | moderate |
| M11 Exp 2 not general | moderate | **Confirmed**: reversing the order changes the S3 result | moderate |
| M12 "Same worlds" | minor | **Confirmed** | minor |
| C1 Exp 1 levels differ from the paper | – | new | major |
| C2 Flat-demand target rule is not in the paper | – | new | major for S1 |
| C3 What S1 does for consumers is not reported | – | new | moderate |
| C4 S3 needs a change of target to operate | – | new | moderate |
| C5 Debt sends entrants' search in an uninformed direction | – | new | moderate |

## How the numbers were produced

- **Seeds and engine.** Seeds 20001–20200 (N = 200 worlds) unless stated, with the compiled engine `_cpp_build/coev_engine_ea8db41fd31f_R4.6.2.so`. Its hash matches the current `src/coev_engine.cpp`. Configurations follow `row_config()`.
- **Intervals.** 95% t-intervals across worlds, with differences taken within a seed.
- **Firm-by-period panel.** The store has no firm records. The engine is deterministic, so I ran each world with `T_periods` = 1, 2, …, T and read the firm table at each horizon. Every truncated run was checked against the full run on firm count and modularity. Regret in the 30-60-90 S0 panel equals the stored `exp2_period` exactly (maximum difference 0).
- **Variants.** All use existing `make_sim_config()` arguments (`regime`, `beta_schedule`, `allow_entry`, `exit_threshold`, `debt_limit`, `delta`, `extra$fixed_p_c`, `I_cons`). No model rule was changed.
- **Ties and consumer quality.** These use a read-only recorder on the R core's `market_choice` hook. It calls the locked choice function and returns its answer unchanged. Each run was checked against the C++ engine.
- Scripts are in `/tmp/rev2` and are temporary.

---

## M1. The S1 gain belongs to flat demand, not to demand shifts

**Verdict: confirmed. Severity: major.**

**Evidence 1: by phase.** S1 (100) minus S0, historical regret, from `exp2_period`, N = 200:

| Schedule | End of phase 1 (β = 1) | End of phase 2 (0.7) | End of phase 3 (0.5) | T = 120 (1/F) |
|:--|:--|:--|:--|:--|
| 15-60-105 | -0.011 [-0.031, 0.010] | 0.003 [-0.004, 0.009] | -0.007 [-0.016, 0.002] | -0.076 [-0.094, -0.058] |
| 30-60-90 | -0.059 [-0.080, -0.038] | -0.003 [-0.010, 0.004] | -0.006 [-0.016, 0.004] | -0.090 [-0.107, -0.073] |
| 45-60-75 | -0.051 [-0.071, -0.030] | -0.000 [-0.008, 0.008] | -0.012 [-0.021, -0.004] | -0.119 [-0.135, -0.103] |

Reviewer 1's table is correct. After two shifts the gain is near zero. It returns only once demand is flat.

**Evidence 2: the missing control.** Entry, T = 120, constant demand, value at T:

| Constant demand | S1 effect on regret | S1 effect on leader quality |
|:--|:--|:--|
| 1/F | -0.151 [-0.167, -0.136] | +0.170 [0.154, 0.186] |
| 0.5 | +0.003 [-0.002, 0.007] | -0.009 [-0.014, -0.004] |
| 0.7 | +0.003 [-0.001, 0.008] | -0.006 [-0.012, 0.000] |
| 1.0 | -0.085 [-0.104, -0.066] | +0.130 [0.111, 0.149] |
| mixed | +0.006 [0.003, 0.010] | -0.007 [-0.012, -0.003] |

With no shift at all, the gain under flat demand is larger than in any schedule. At 0.5, 0.7 and mixed, noise gives no gain. The polarised gain is on a scale that means little there (M9).

**Evidence 3: the mechanism.** The code matches the published rule. A component flip is accepted if it raises the target characteristic alone (`R/core_engine.R:407`); the other characteristics then move freely. An added component must raise the customer-weighted score (`R/core_engine.R:350`). Change in leader quality from t = 90 to 120 in 30-60-90, split by source:

| | S0 | S1 |
|:--|:--|:--|
| Component flips | -0.950 [-1.035, -0.865] | -0.781 [-0.874, -0.688] |
| Added components | +0.177 [0.160, 0.193] | +0.022 [0.018, 0.027] |
| Change of leader | +0.694 [0.621, 0.767] | +0.771 [0.679, 0.863] |
| **Total** | **-0.079 [-0.095, -0.064]** | **+0.012 [0.004, 0.021]** |

- Reviewer 1 is right that the leader's own flips destroy quality. In S0, 9.2 of 13.0 leader flips per world lower its average quality.
- They are wrong that "nothing replaces it". In Experiment 2 the same firm leads throughout this phase in only 8% of S0 worlds. The statement fits Experiment 1 under flat tastes better: one firm survives, and the leader never changes in the last 10 periods.
- Noise does not stop the damage. The leader is damaged in both cells, but with noise there are more living rivals to take over.

**Evidence 4: keeping firms alive does most of the work.** S0 with exit after 10 periods without sales instead of 3, and no noise. Gain in leader quality at T:

| Scenario | S1 | S0, exit after 10 | Share of the S1 gain |
|:--|:--|:--|:--|
| 30-60-90 | +0.094 [0.076, 0.112] | +0.064 [0.044, 0.084] | 68% |
| 15-60-105 | +0.070 [0.052, 0.089] | +0.062 [0.042, 0.082] | 88% |
| 45-60-75 | +0.136 [0.119, 0.153] | +0.080 [0.057, 0.103] | 59% |
| Entry, constant 1/F | +0.170 [0.154, 0.186] | +0.148 [0.129, 0.168] | 87% |

In Experiment 1 under flat tastes, even purely random purchase among acceptable products (`delta = 1e6`) gives a better leader than S0: +0.120 [0.094, 0.146]. The gain does not come from noisy consumers choosing well.

**Fix.** Wording now. Add the phase table, the constant-demand control and the longer-grace run. The flip-rule diagnostic that reviewer 1 proposes needs new model code, so I did not run it.

## M2. The killed-superior rate is below chance

**Verdict: confirmed, and stronger than stated. Severity: major.**

**Code.** As reviewer 1 describes. The niche segment is the firm's own strongest characteristic (`compute_m1_rankings()`), the cutoff for seven firms is 2 (`observer_top_quartile_cutoff()`), and "ever" accumulates over the firm's life (`R/core_observer.R:413`).

**Reviewer 1's benchmark.** 21/26 = 0.81 is correct, and the simulated share at t = 1 is 0.807 [0.791, 0.823]. But it describes one period and one criterion. It ignores time spent in the market, so it is not the right benchmark for an "ever" rate.

**The right benchmark.** At each exit, keep the timing, the number of exits and every firm's history. Replace the exiting firm by a random draw from the firms that could have exited then, meaning those on the market for at least three periods. This holds exposure fixed and changes only who exits. The share of *all* firms ever superior is not suitable, because it mixes in later periods and survivors. Drawing from all living firms is too lenient in Experiment 2, because it includes newborn entrants that cannot exit yet.

| Scenario (S0) | Observed | Random exit | Observed minus random |
|:--|:--|:--|:--|
| 1/F | 0.412 | 0.545 | -0.133 [-0.141, -0.125] |
| 0.5 | 0.768 | 0.896 | -0.128 [-0.141, -0.116] |
| 0.7 | 0.850 | 0.946 | -0.096 [-0.111, -0.081] |
| 1.0 | 0.878 | 0.963 | -0.084 [-0.108, -0.061] |
| mixed | 0.677 | 0.884 | -0.207 [-0.230, -0.184] |
| 30-60-90 | 0.609 | 0.810 | -0.200 [-0.209, -0.192] |
| 15-60-105 | 0.530 | 0.800 | -0.270 [-0.283, -0.258] |
| 45-60-75 | 0.673 | 0.818 | -0.144 [-0.149, -0.140] |

**Do not turn this into "selection works well".** Among firms that could exit but stay, 96–100% were once superior. In S0 a firm sells only if it is some consumer's best product, so surviving and ranking high are nearly the same event. The measure cannot separate good selection from bad.

**A more direct number.** Share of exiting firms whose average quality is above the leader's at the moment of exit (S0): 1/F 6.8%, 0.5 0.6%, 0.7 1.1%, 1.0 11.4%, mixed 0.3%; 30-60-90 8.8%, 15-60-105 3.8%, 45-60-75 14.2%. On average the exiting firm is 0.16 to 0.30 *below* the leader.

**Effects of the switches after the benchmark** (change in observed minus random):

- **S1 under flat tastes: the sign reverses.** The report says noise *raises* the rate (+0.059 [0.022, 0.096]). The random-exit rate rises by 0.178, so relative to chance noise *lowers* it by 0.118 [0.101, 0.136]. The "one exception" disappears.
- **S1 elsewhere:** still lower, by 0.095 to 0.248 in the other Experiment 1 regimes (worlds with exits in both cells) and by 0.116 to 0.154 in Experiment 2.
- **S2:** exposure explains about a third to a half of the increase. What remains is +0.020 [0.006, 0.034] at 0.5, +0.034 at 0.7, +0.045 at 1.0 and +0.052 [0.024, 0.080] at mixed. Nothing remains at 1/F.

**Fix.** Replace the first summary sentence and print the random-exit rate beside every killed-superior rate. Add "exiting firm better than the leader at exit". Adding measures does not touch locked M-2; replacing the primary measure does.

## M3. Lock-in is not tested, but part of it can be read from existing output

**Verdict: confirmed. Severity: major.**

**How often the active gap is trivially zero at T (S0).**

| | 1/F | 0.5 | 0.7 | 1.0 | mixed | Exp 2 |
|:--|:--|:--|:--|:--|:--|:--|
| One firm alive | 100% | 63% | 9% | 0% | 1% | 0% |
| One firm with sales | 100% | 69% | 10% | 0% | 1% | 88–95% |
| Gap exactly zero | 100% | 94.5% | 83% | 47.5% | 95% | 82–87% |

In Experiment 2 the rivals at T are mostly entrants without customers, so a small gap says little there too. Among worlds with at least two survivors the gap is 0.012 at 0.5 (n = 74), 0.007 at 0.7 (n = 182) and 0.048 at 1.0 (n = 200).

**Persistence.** `period_df$leader_id` already exists. Share of S0 worlds with the same leader in the last 10 periods: 77–100% in Experiment 1, 15–38% in Experiment 2. With S1: 52–67% and 6–7%.

**Cost of elimination.** The config can switch exit off (`exit_threshold = 1000`, Experiment 1). Change in leader quality at T:

| 1/F | 0.5 | 0.7 | 1.0 | mixed |
|:--|:--|:--|:--|:--|
| +0.086 [0.058, 0.113] | +0.030 [0.011, 0.049] | +0.005 [-0.007, 0.016] | -0.017 [-0.030, -0.003] | -0.001 [-0.011, 0.008] |

In the no-exit runs under flat tastes, the final leader had once gone at least three periods without sales in 83% of worlds (24% at 0.5; 3–6% elsewhere). **This is the best available answer to Q-1:** the exit rule costs quality under flat and moderate demand, and not elsewhere.

**What can be said.** Under flat tastes one firm keeps the market while its quality falls, and eliminated firms would often have overtaken it. **What cannot be said:** that this is path-dependent lock-in. That needs a test of self-reinforcement (M4).

**Fix.** Wording now. Add persistence and the no-exit run. No locked rule changes.

## M4. What the replays hold fixed

**Verdict: confirmed. Severity: major for section 6.**

- **Fixed** (`init` stream): consumers' thresholds, favourites and mixed weights; each initial firm's starting design and its seven scores.
- **Redrawn in each replay:** the scores of each firm's *other* starting design, drawn at first visit on `search_add` (`R/core_landscape.R:53`, called inside `R/core_engine.R:396`); target ties; every added component; choice noise and choice ties; co-option propensities.
- An initial product has one component, so it has only two designs. The second is the whole hidden part of the starting landscape. `m3_freeze_init_1bit` fixes exactly this and is FALSE in the pipeline. The C++ engine does not support it.

**Size of the problem.** I repeated the S0 replays with the second design frozen (R core, same 40 worlds and 10 replay seeds). Change in leader entropy:

| 1/F | 0.5 | 0.7 | 1.0 | mixed |
|:--|:--|:--|:--|:--|
| 0.48 → 0.27; -0.215 [-0.288, -0.142] | -0.103 [-0.170, -0.036] | -0.030 [-0.087, 0.027] | -0.052 [-0.110, 0.007] | -0.071 [-0.125, -0.017] |

Under flat tastes, almost half of the reported "contingency" is firms receiving a different hidden landscape in each replay.

**The scale.** With 10 replays, a pure lottery among seven firms gives mean entropy 0.815 (simulated; reviewer 1's approximation was 0.85). The value 1 cannot be reached with 10 replays. With 50 replays the lottery gives 0.968, S0 0.59–0.81 and S1 0.85–0.89. Ten replays also inflate the share won by the most frequent leader: the report's S0 range of 42–66% becomes 38–65%, while a lottery gives 32% at 10 replays and 22% at 50.

**A positive result to report.** The firm with the best average quality at t = 1 wins 65% of S0 replays under flat tastes, 43% at 0.5 and 27% at 1.0 (chance: 14%).

**Fix.** Correct the "fixed start" sentence and retitle the section. Re-run with the freeze on and 50 replays. The nudge test of self-reinforcement needs new code. M-3 is open, so the definition is the author's choice.

## M5. Doses, and when S3 can operate

**Verdict: confirmed. Severity: moderate, because the nulls mostly survive.**

Reviewer 1's stored figures are correct. With S1, buyers pick their own best product 31% of the time in 30-60-90. S2 raises paid tries by 9% at 1/F and by under 2% in the other Experiment 1 regimes. Accepted co-options are 0.3–1.5 per world in Experiment 1 and 5–8 in Experiment 2.

**S2 at larger limits** (change in regret from S0):

| | D = 3 | D = 10 | D = 70 |
|:--|:--|:--|:--|
| 0.5 | +0.014 [-0.009, 0.036] | -0.022 [-0.040, -0.003] | -0.005 [-0.026, 0.016] |
| 0.7 | -0.006 [-0.015, 0.003] | -0.006 [-0.016, 0.004] | -0.014 [-0.023, -0.005] |
| 30-60-90, T | +0.004 [-0.018, 0.026] | +0.008 [-0.011, 0.028] | +0.031 [0.010, 0.052] |

Larger credit gives small effects of mixed sign. It also reduces firm numbers before the first shift in 30-60-90 (-4.2 [-5.3, -3.2] at D = 70). "Search debt barely matters" holds at D = 3, not in general.

**S3 before the flat phase.** Change in regret at the ends of phases 2 and 3 in 30-60-90: -0.005 [-0.013, 0.003] and -0.001 [-0.011, 0.009]. With every firm always co-opting when possible (`fixed_p_c = 1`): -0.003 [-0.011, 0.004] and -0.000 [-0.009, 0.009]. The null is real for this schedule. It does not hold when the order of demand is reversed (M11). See C4 for why S3 is so rarely used.

**Fix.** Add a dose table, say "at the chosen values", and show S3 at phase ends.

## M6. Modularity

**Verdict: partly confirmed. Severity: moderate.**

**S3: built in.** An accepted co-option raises one component's reach and leaves the number of components unchanged, so the index must fall. Only the size is a finding.

**S1: composition explains only part.** Modularity at T, S1 minus S0:

| | Mean of living firms (reported) | Weighted by sales | Leader only |
|:--|:--|:--|:--|
| 0.5 | -0.041 [-0.052, -0.030] | -0.020 [-0.032, -0.008] | -0.011 [-0.025, 0.003] |
| 0.7 | -0.042 [-0.051, -0.032] | -0.029 [-0.040, -0.017] | -0.022 [-0.038, -0.006] |
| 30-60-90 | -0.086 [-0.100, -0.072] | -0.078 [-0.092, -0.064] | -0.055 [-0.069, -0.040] |
| 15-60-105 | -0.098 [-0.112, -0.084] | -0.090 [-0.103, -0.076] | -0.072 [-0.087, -0.056] |
| 45-60-75 | -0.049 [-0.062, -0.036] | -0.041 [-0.054, -0.029] | -0.019 [-0.033, -0.005] |

- **Experiment 2:** the leader's own product is less modular. This is not only averaging.
- **Experiment 1 at 0.5:** the leader effect is not distinguishable from zero, so there it is mostly composition.
- **Main channel: fewer components per product.** The 30-60-90 leader has 7.1 components instead of 16.8. Comparing firms with the same number of components, the S1 difference shrinks to -0.027 (SE 0.005) at 0.5, -0.027 (SE 0.022) in 30-60-90 and -0.042 (SE 0.011) in 15-60-105. This fits F&R's resource channel: sales are split among more firms. Component count is itself affected by S1, so this is descriptive, not causal.

**Fix.** Report the leader and sales-weighted versions. Call the S3 sign built in.

## M7. "Incumbent renewal"

**Verdict: confirmed by definition, less empty than claimed. Severity: moderate.**

**Code.** `renewed` = still leader, or top two on either ranking, at one date: `t_pre + 10`, nine periods after the shift (`R/core_observer.R:512`). It contains no condition on change.

**Data, 30-60-90.** Pass rates by shift. The panel columns use the average-quality ranking only, so they differ slightly from the stored rate.

| Shift | S0, stored | S1, stored | Runner-up firm, S0 (panel) | Leader passed and added a component, S0 → S1 (panel) |
|:--|:--|:--|:--|:--|
| 1 | 10.5% | 13.0% | 12.5% | 8.5% → 6.0% |
| 2 | 59.5% | 52.5% | 37.0% | 31.5% → 10.5% |
| 3 | 44.0% | 37.0% | 13.5% | 34.5% → 10.5% |

- At the first shift the leader does no better than the runner-up, so incumbency is worth nothing there. Later it is worth a lot.
- S0 leaders that pass have often changed their architecture. With noise, "changed and still on top" falls by about two thirds at shifts 2 and 3. The reported effect (-0.060) understates this.
- The S1 rise at shift 1 that reviewer 1 mentions is not distinguishable from zero (+0.025 [-0.038, 0.088]).

**Fix.** Rename to "incumbent persistence", show the three shifts separately and add the runner-up baseline. A "changed and still leading" measure is an addition to locked M-4 and needs the author.

## M8. The Experiment 2 firm-count gap

**Verdict: gap confirmed; the cause cannot be settled with existing code. Severity: major for firm-count claims.** Published values are read by eye from Figures 6 and 7 (about ±0.2).

**Counting time.** The code counts after exit and before entry (`R/core_engine.R:794`). The published curve shows 7 at t = 0 and 13 at t = 2. Ours shows 10 at t = 2, and counting after entry gives 13. The published count therefore looks like a count after entry. The paper does not say so.

**This makes the early gap worse.** I compared twelve combinations with the published 30-60-90 curve: exit after 2, 3 or 4 periods, count before or after entry, time axis as is or shifted by one (seeds 20001–20400):

| Exit after | Count | RMSE (firms) | t = 29 | t = 120 |
|:--|:--|:--|:--|:--|
| 2 | after entry | 3.19 | 23.0 | 7.3 |
| 3 | before entry (current) | 4.01 | 27.3 | 7.6 |
| 3 | after entry | 5.02 | 30.3 | 10.6 |
| *Published* | | | *20.3* | *13.65* |

None reproduces the figure. The published drop completes at t = 32, which fits the stated three-period rule.

**Ties.** Ties are broken at random per consumer (`R/core_engine.R:309`); the paper states no rule. At t = 29 in S0, 62% of purchases are decided by a tie and 18.3 firms sell. If the oldest tied firm took every tied sale in that period, 6.8 would sell. The tie rule could therefore move the early count a lot.

**But the figure argues against an incumbent-favouring rule.** Under flat demand all consumers rank products identically, so with the stated "highest quality" rule only one firm can sell unless products tie exactly. The published leader share in that phase is about 90%, not 100%, so the published model seems to share tied sales. This follows from the stated choice rule; it is not proof of the published code.

**The flat phase also differs in direction.** Published firm counts rise from about 12 to 13.7 and the leader share falls from 94% to 90%. Ours falls from 8.1 to 7.6 firms and the share rises from 91% to 97%. This is the phase that produces the S1 headline.

**What "8 firms" contains.** At T in S0, 1.2 firms have sales and 85% of living firms sell nothing. With S1, 15.5 have sales (effective number 10.6 against 1.2).

**Fix.** Report firms with sales. Ask the paper's authors for their tie, counting and target rules. Do not state a cause in the report.

## M9. One quality scale

**Verdict: partly confirmed. Severity: moderate.**

- **Changing yardstick: no effect at T.** Rescoring every past product with the tastes at T leaves S0 regret and the S1 effect unchanged to three decimals in all three schedules. Restarting the maximum at the last shift gives 0.105 instead of 0.109 in 30-60-90, and an S1 effect of -0.087 instead of -0.090. At T the weights are equal, so this does not cover regret read in earlier phases.
- **Polarised demand: reviewer 1 is right.** In 30-60-90 at t = 29, S0 average regret is 0.201, yet each consumer obtains 0.994 of a possible 1 on their own scale. The leader is a specialist, not a bad product. In Experiment 1 at β = 1 the figure is 0.976. The gap of 0.048 and the regret of 0.095 there are not failures.

**Fix.** Wording, plus a consumer-based quality measure (C3).

## M10. Nulls and additivity

**Verdict: confirmed for additivity; the S2 and S3 nulls on regret are reasonably tight. Severity: moderate.**

- Interaction intervals on regret are 1.8 times as wide as main effects (mean half-width 0.015 against 0.009). Eleven of 128 exclude zero, with 6.4 expected by chance. A simple binomial count gives p = 0.06, and the tests are not independent.
- For S2 (D = 3) and S3, every main-effect interval on regret at T lies within ±0.021, and within ±0.016 outside flat tastes. S1 effects there are -0.04 to -0.12 in the scenarios where it matters. An effect of S1's size is ruled out; a small one is not.
- The "main effect" of S3 on firm numbers describes neither condition. In 30-60-90 it is 0.06 [-0.12, 0.24] without noise and 1.89 [0.77, 3.00] with noise.

**Fix.** "No clear evidence against additivity at this sample size." Report S3 separately by noise.

## M11. One direction of change

**Verdict: confirmed. Severity: moderate.** Reversed order (1/F → 0.5 → 0.7 → 1.0, shifts at 31, 61 and 91):

- **S1** still lowers final regret (-0.156 [-0.177, -0.134]), but the run now ends under polarised demand, where that scale is unreliable.
- **S3 is no longer null.** Regret changes by -0.058 [-0.084, -0.033] at T. Before that, S3 slightly *lowers* leader quality, by 0.015 at t = 59 and 0.011 at t = 89. Modularity falls by 0.061. Its share of paid tries rises from 8% to 26%.

So "no detectable gain in quality" from co-option is specific to the polarised-to-flat order.

**More consumers.** With 280 instead of 70 (seeds 20001–20100), the S1 gains in leader quality are similar or larger: +0.101 at 1/F, +0.097 at 0.5, +0.139 in 30-60-90.

## M12. "The same 200 worlds"

**Verdict: confirmed. Severity: minor.** In Experiment 2 the correlation of final regret with S0 is -0.11 to 0.07, and paired standard errors are 0.97–1.05 times the unpaired ones. Pairing helps mainly S3 in Experiment 1 (ratio 0.32–0.72 on regret). Intervals are valid. Say "start from the same consumers and firms".

---

## Issues found only in the code

### C1. Experiment 1 does not match the published levels

The gate checks only the order of the regimes (`tests/test_g0.R:626-636`). Spec section 4 asks for agreement "within Monte Carlo error". Values at t = 30, seeds 20001–21000 (N = 1,000); published values read by eye from Figures 3 and 4:

| | 1/F | 0.5 | 0.7 | 1.0 |
|:--|:--|:--|:--|:--|
| Surviving firms, ours (SE ≤ 0.03) | 1.00 | 1.41 | 2.35 | 4.71 |
| Surviving firms, published | ~1.2 | ~2.2 | ~2.7 | ~4.4 |
| Modularity, ours (SE 0.002–0.003) | 0.370 | 0.385 | 0.339 | 0.243 |
| Modularity, published | ~0.325 | ~0.333 | ~0.315 | ~0.234 |
| Components, ours | 11.9 | 11.3 | 7.4 | 4.4 |
| Components, published | ~10.7 | ~9.9 | ~7.1 | ~4.6 |

The published number of firms has already dropped at t = 1, which a three-period exit rule cannot produce. Exit after 1 or 2 periods does not reproduce the levels either. The patterns replicate; the levels do not. The published model keeps more firms alive under flat and moderate demand, exactly where S1's effect is "noise prevents monopoly".

**Fix.** Correct the "one known gap" sentence now. Ask the paper's authors for their code or rules before external review. **Severity: major.**

### C2. Part of the headline depends on a rule the paper does not state

Under flat tastes all characteristics tie as search target. The code draws one at random each period (`R/core_engine.R:385-389`), as the spec says; the paper gives no tie rule. I tested the dependence with nearly flat demand: 1/F plus 0.000001 on each consumer's favourite. The target then follows the customers' most common favourite instead of a fresh draw. S1 effect on regret:

| | Exactly flat | Nearly flat |
|:--|:--|:--|
| Experiment 1 | -0.047 [-0.072, -0.022] | -0.016 [-0.044, 0.011] |
| 30-60-90 (last phase) | -0.090 [-0.107, -0.073] | -0.066 [-0.083, -0.050] |
| Entry, constant demand | -0.151 [-0.167, -0.136] | -0.083 [-0.099, -0.067] |

The result survives with entry but shrinks by 27–45%. In Experiment 1 the regret effect is no longer distinguishable from zero, although leader quality still rises (+0.048 [0.019, 0.078]). **Severity: major for S1.** Fix: report this sensitivity. The rule itself is a baseline choice for the author.

### C3. Noise helps consumers only under flat and moderate demand

The report says noise "hurts each choice while often improving what the market ends up with". I measured the true quality each consumer obtains (0 if no purchase), S1 minus S0:

| Scenario | At T | Whole run |
|:--|:--|:--|
| 1/F | +0.119 [0.080, 0.159] | +0.102 [0.085, 0.119] |
| 0.5 | +0.061 [0.037, 0.085] | +0.022 [0.011, 0.034] |
| 0.7 | 0.000 [-0.011, 0.012] | -0.005 [-0.011, 0.001] |
| 1.0 | -0.004 [-0.007, -0.001] | -0.007 [-0.010, -0.003] |
| mixed | -0.011 [-0.022, -0.000] | -0.010 [-0.016, -0.003] |
| 30-60-90 | +0.136 [0.115, 0.156] | +0.008 [0.003, 0.014] |

In 30-60-90 noise makes consumers *worse* off at the end of each of the first three phases (-0.019, -0.022, -0.021) and better off only in the flat phase. This is the clearest way to state what S1 does. **Severity: moderate.**

### C4. S3 can operate only after a firm's target has changed

Every added component affects the target characteristic at the time (`R/core_engine.R:339`), and the initial component affects all seven. Co-option needs a component that does *not* affect the current target (`R/ext_coopt.R:70`). So a firm can co-opt only after its target has changed, or if it inherited an architecture built for another target. With propensity 1, co-option is possible on 1–9% of paid tries in Experiment 1, 11–15% in Experiment 2 and 51% in the reversed order.

Low use is therefore a consequence of the rule, not a finding about firms. It also explains why the share of co-option rises after the first shift. **Severity: moderate.** Fix: state it in the model section. Changing the rule would touch locked D-5 and D-6.

### C5. Debt pays for uninformed search by entrants

A firm that has never sold uses equal weights on all characteristics (`R/core_landscape.R:158`), as the spec says. Under polarised or moderate demand, its debt-financed search then aims at a random characteristic. In 30-60-90 with S2, 58% [57, 59] of accepted additions are made by firms that never sell in their lifetime. So debt more than doubles additions (50 to 126 per world) with little effect on outcomes. The S2 null for entrants may reflect the direction of search as much as the size of the credit line. **Severity: moderate.** Fix: say so. Letting entrants inherit the parent's customer weights would be a new sensitivity rule for the author to decide.

---

## Report claims

**Wrong as written**

1. "When demand shifts, it also leaves a better leader at the end" (summary 2) and "A better leader when demand shifts" (4.2). The gain appears without any shift and is absent after two shifts (M1).
2. "The original model often eliminates firms that were once among the best" and "The process discards firms that were once good", as findings about selection. The rate is below the random-exit rate everywhere (M2).
3. "One known gap to the published model." Experiment 1 levels differ too (C1).
4. "The starting consumers and firms are fixed, and only the later random events vary." Half of each firm's starting landscape is redrawn (M4).
5. The killed-superior "exception" under flat tastes. Relative to chance, S1 lowers the rate there as well (M2).

**Need softening**

- "Noisy choice has by far the largest effects": add "at the chosen values".
- "Search debt barely matters": true at D = 3; small mixed effects at D = 10 and 70.
- "No detectable gain in quality" from co-option: true for the polarised-to-flat order only.
- "The mechanisms mostly add up": no clear evidence against it at this sample size.
- "Lower modularity is the price of noise": real for leaders in Experiment 2, mostly composition at 0.5 in Experiment 1.
- "The leader is close to the best living product": usually there is no real rival.
- "Incumbent renewal": persistence.
- Leader entropy "is 1 when all seven win equally often": with 10 replays a lottery gives 0.815.
- "Each result compares the same 200 worlds": the same starting consumers and firms.

**Stand**

- More firms survive with noise, in every scenario and on every count, including firms with sales.
- Regret does not show that the best product was eliminated, and Table 2.
- The order of the regimes in survival and modularity.
- S2 at D = 3 and S3 have no effect on final regret close to S1's size, in the demand sequences used.
- Co-option lowers modularity. The sign is built in; the size is informative.
- Verification, exact nesting and the C++ engine.

## Prioritised fixes

Sizes are rough. "Locked" means the author must decide.

### (a) Wording in the report

| # | Fix | Files | Size | Conclusions affected |
|:--|:--|:--|:--|:--|
| a1 | Re-attribute the S1 result to flat demand | `report.qmd` summary 2, 4.2, Fig. 11 text | ~10 lines | The headline |
| a2 | Replace summary 1; remove "discards firms that were once good" | `report.qmd` summary 1, section 3 | ~10 lines | Answer to Q-1 |
| a3 | Disclose the Experiment 1 level gaps | `report.qmd` section 2 | one paragraph or small table | Trust in the baseline |
| a4 | Correct the "fixed start" sentence, the entropy scale and the section title | `report.qmd` section 6 | ~8 lines | Path-dependence claims |
| a5 | Apply the softenings above; state that lock-in and self-reinforcement are not tested; explain C4 and C5 | `report.qmd` | ~25 lines | Summary 3–5 |

### (b) Re-analysis of stored data or cheap replays

| # | Fix | Files | Size | Conclusions affected |
|:--|:--|:--|:--|:--|
| b1 | Random-exit benchmark, and "exiting firm better than the leader at exit" | new function in `R/pipe_aggregate.R` or a new `R/pipe_panel.R`, `_targets.R`, `report.qmd` | ~80 lines | Reverses summary 1 and the S1 flat exception |
| b2 | S1, S2 and S3 effects at each phase end | `_targets.R`, `report.qmd` (data in `exp2_period`) | ~30 lines | S1 headline, S3 null |
| b3 | Firms with sales, leader persistence, leader and sales-weighted modularity | `R/pipe_simulate.R`, `report.qmd` | ~40 lines; re-runs the dev grid | Firm counts, modularity, lock-in |
| b4 | Persistence by shift with the runner-up baseline | `R/pipe_aggregate.R`, `report.qmd` | ~30 lines | Renewal |
| b5 | Dose table; S3 effects with and without noise | `report.qmd`, `R/pipe_aggregate.R` | ~30 lines | Ranking of mechanisms |
| b6 | M-3 with 50 replays and the second design frozen | `R/pipe_design.R`, `R/pipe_simulate.R`; freeze support in `src/coev_engine.cpp` plus a test, or use the R core | ~20 lines, ~40 with C++ | Section 6 |

### (c) New simulation cells (existing config options)

| # | Cells | Files | Size | Conclusions affected |
|:--|:--|:--|:--|:--|
| c1 | Entry with constant demand, five regimes, cells 000/100/010/001 | `R/pipe_design.R`, `_targets.R` | ~25 lines, 4,000 worlds | Confirms a1 |
| c2 | S0 with exit after 10 periods, and no exit in Experiment 1 | same | ~15 lines, 1,800 worlds | Mechanism of S1; Q-1 |
| c3 | Reversed demand order | same | ~10 lines, 800 worlds | S3 null; generality |
| c4 | D = 10 and 70; `fixed_p_c` = 1; nearly flat demand | same | ~20 lines | S2 and S3 nulls; C2 |
| c5 | Consumer-obtained quality | recorder in `src/coev_engine.cpp`, `R/pipe_simulate.R`, `tests/test_fast.R` | ~30 lines | What noise does for consumers |

I ran c1–c4 for this review, and the numbers are above. They need to enter the pipeline to be citable.

### (d) Decisions for the author

| # | Decision | Status |
|:--|:--|:--|
| d1 | Ask Frenken and Romagnoli for code or their rules on ties, counting, exit and target choice. Then decide whether the baseline changes | Baseline locked; everything downstream could move |
| d2 | Make a benchmarked measure primary instead of the raw killed-superior rate; treat worlds without exits as missing | Locked M-2 |
| d3 | Rename renewal; define renewal as "changed and still leading" | Locked M-4 |
| d4 | What M-3 should measure, and whether to add a self-reinforcement test (nudge) | Open M-3; needs new code |
| d5 | Flip-rule diagnostic: accept a component flip only if it raises the customer-weighted score | Departs from the published rule; diagnostic only; needs new code |
| d6 | Entrants inherit the parent's customer weights, as a sensitivity | New rule; touches S2 and the baseline |

**Suggested order:** d1 (only a message), then a1–a5, b1, b2, c1 and c2. The large run should wait until d1 is answered.

## What I could not check

- The cause of the Experiment 1 and 2 gaps. The paper does not state the rules that would settle it, and its code is not available here.
- The full effect of an incumbent-favouring tie rule, the flip-rule diagnostic and the nudge test. All need new model code.
- Vergne & Durand (2010) and Garud et al. (2010) at the source.
- Published values are read from figures, so small differences should not be over-read.
- The new cells use 200 worlds (some 100, 400 or 1,000), and many comparisons are reported without correction. Single intervals that barely exclude zero, such as D = 10 at 0.5, are weak evidence.
