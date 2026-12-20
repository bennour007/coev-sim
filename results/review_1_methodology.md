# Review 1: methodology and concepts

Scope: `report.html`, `report.qmd`, the spec, the locked record, the handoff and Frenken & Romagnoli (2026), "F&R" below. I looked up definitions in the engine, observer and extensions where the documents were unclear. I also read some stored targets, without changing them. Numbers marked **[store]** come from there and should be re-derived by the second reviewer. I ran no simulations. The store keeps world and period summaries, not firm-level records. Checks that need firm data are therefore marked "re-run", meaning the same seeds and design with more recorded.

## Overall judgement

The implementation discipline is unusually good, and most individual estimates are reported honestly. The main weakness lies between the estimates and the words used for them. Four constructs (killed-superior, lock-in, renewal, path dependence) do not measure what they are named for. The headline result for noise is attributed to demand shifts when the stored data point to a different cause. The ranking "noise matters, debt and co-option barely matter" compares switches of very different strength.

As it stands, the report supports a narrower claim: *in this model, noisy choice prevents monopoly, and under flat demand this limits the quality a monopolist loses through its own search*. It does not yet answer Q-1, or the path dependence versus path creation question.

## Issues, ordered by threat to the conclusions

### M1. The headline S1 result is not about demand shifts

**Claim at stake.** Summary: "When demand shifts, it also leaves a better leader at the end." Section 4.2: "A better leader when demand shifts."

**Why it is a problem.** Experiment 2 changes three things relative to Experiment 1: shifts, entry and a longer horizon. It always ends in the flat regime, and there is no control with entry but constant demand. The effect at T therefore cannot be assigned to the shifts. The stored period data suggest that it is a flat-regime effect.

Historical regret, S1 (cell 100) minus S0 **[store]**:

| Schedule | End of first phase | End of second phase | End of third phase | T | Length of flat phase |
|:--|:--|:--|:--|:--|:--|
| 15-60-105 | -0.011 (t=14) | +0.003 (t=59) | -0.007 (t=104) | -0.076 | 15 |
| 30-60-90 | -0.059 (t=29) | -0.003 (t=59) | -0.006 (t=89) | -0.090 | 30 |
| 45-60-75 | -0.051 (t=44) | -0.000 (t=59) | -0.012 (t=74) | -0.119 | 45 |

- Two schedules show a gain before any shift has happened.
- After two shifts the gain is close to zero.
- It reappears only in the flat phase, and is larger the longer that phase lasts.
- Experiment 1 under flat demand, with no shift at all, gives a similar gain in leader quality: +0.079, against +0.094 in 30-60-90.

The likely channel is F&R's component rule. A flip is accepted if it improves the target characteristic alone, even if it lowers the others. Under flat tastes the target is a random characteristic each period, so a leader can lower its own average quality. In S0 that leader is a near-monopolist (97% share) and nothing replaces it.
- S0 regret jumps from 0.018 at t=90 to 0.057 at t=91, after one round of search under flat tastes **[store]**.
- In Experiment 1 under flat demand it climbs from 0 to 0.178 while one firm holds 100% of sales **[store]**.
- Table 2 agrees: 169 of 170 such worlds trace to the leader itself.

**What would settle it.**
1. Reproduce the table from `exp2_period`, with intervals.
2. Re-run S0 and split the change in leader quality, period by period, into within-firm change (component step, architecture step) and change of leader.
3. Run Experiment 2 with entry and T = 120 but constant demand, one run per regime.
4. Run S0 and S1 with one diagnostic change: accept a component flip only if it raises the customer-weighted score. If the S1 gain disappears, the channel is confirmed.

**Proposed fix.** Wording and re-analysis of stored data now: show the effect by phase and drop "when demand shifts". New simulation for items 2 to 4. Item 4 departs from the published rule, so label it a diagnostic, not a new baseline.

**Severity: major.**

### M2. Most of the killed-superior rate may be chance, and the rate rises with exposure

**Claim at stake.** Summary: "The original model often eliminates firms that were once among the best"; 41–88% of exiting firms. Section 3: "The process discards firms that were once good." Locked as M-2.

**Why it is a problem.** The report says there is no chance benchmark. That understates the issue, because part of the benchmark can be calculated and it is very high.

- *The niche criterion selects on the outcome.* A firm is ranked among the consumers of **its own strongest** characteristic. Under polarised demand with seven independent firms at t=1, let x be the firm's best score, the maximum of seven uniform draws. The chance of a niche rank of 1 or 2 is the integral of 7x^6 [x^6 + 6x^5(1 - x)] = 21/26 = **0.81**. This holds before any market process, from one of several criteria, in one period. The observed S0 rate is 0.88.
- *Under flat demand* the two rankings coincide and the t=1 benchmark is 2/7 = 0.29. The observed rate is 0.41.
- *"Ever" grows with exposure.* Longer lives, more search tries and more ranking periods all raise the chance of having once been in the top group. This could produce the S2 increase without any worsening of selection.
- *"Beats the leader" compares different contests.* It sets the firm's rank in its own segment against the leader's rank in another segment.
- *The denominator changes with the treatment.* S1 changes who exits, so the rate conditions on an outcome. This goes beyond the zero-exit worlds already disclosed.

**What would settle it.**
1. Confirm in `compute_m1_rankings()` that the segment is the firm's own strongest characteristic, and that the cutoff for seven firms is 2.
2. Re-run S0 and compute the share of **all** firms, survivors included, that meet the criterion at t=1 and at any time.
3. Within each world and period, reassign exits at random among living firms and compute the rate again.
4. Report the at-exit version. The observer already computes `killed_sup_exit_rate`, but the world table does not keep it.

**Proposed fix.** Wording now: remove the claim from the first line of the summary and print the 0.81 and 0.29 benchmarks beside the rates. Then re-run to replace the headline with a selection measure, such as the exit probability of top-ranked firms relative to other firms alive in the same period, matched on age. Replacing the primary measure is a change to a locked decision (M-2); adding one beside it is not.

**Severity: major.**

### M3. Lock-in is never measured, so half of Q-1 is unanswered

**Claim at stake.** Q-1 asks whether the model "locks in inferior designs". Summary: "The surviving leader is on average close to the best living product."

**Why it is a problem.** Lock-in needs (a) a leader that persists and (b) a better alternative that was available. The active gap measures neither. It compares the leader only with living rivals, so it is **zero by construction under monopoly**, the case where lock-in is most complete: all worlds under flat tastes and 63% at 0.5. The report calls this "partly mechanical". The consequence is stronger: the measure gives its most favourable reading exactly where the question matters most.

Historical regret does not fill the gap. It mixes elimination with the leader's own decline (M1). It also looks only at products already realised, not at what the eliminated firms could have become.

There is no null model of selection, so "keeps the best products" has no reference point.

**What would settle it.**
1. Leader persistence, from a re-run with `leader_id` kept: share of worlds with the same leader over the last 10 periods, and the hazard of leader change.
2. A no-exit counterfactual: same seeds, firms never exit. Compare the leader with the best firm that would have existed.
3. Two selection nulls: exit at random at the same rate, and purchase at random among acceptable products.

**Proposed fix.** Wording now: say that lock-in is not tested, and report the active gap only for worlds with at least two survivors, with their number. New simulation for the counterfactual and the nulls. No locked rule changes if these are labelled diagnostics.

**Severity: major.**

### M4. The path-dependence exercise shows contingency only, and does not hold the start fixed

**Claim at stake.** Section 6: "the starting consumers and firms are fixed, and only the later random events vary". Spec section 1: the project stages Vergne & Durand (2010) against Garud et al. (2010).

**Why it is a problem.**
- *The starting conditions are not fully fixed.* Landscape values are drawn only when first visited, on the search stream. The replay setting that fixes even the value behind each firm's other starting design (`m3_freeze_init_1bit`) is off. Each replay therefore gives the same firm different hidden technological prospects. Different winners may reflect different endowments, not different histories. The report discloses this only for the S3 propensities.
- *Contingency is not path dependence.* In Vergne & Durand path dependence requires contingency **and** self-reinforcement, and leads to lock-in without an exogenous shock. A market that drew its winner by lottery would score maximum entropy here. Neither self-reinforcement nor persistence is tested.
- *S1 is labelled "contingency", but S0 is already contingent* through random search. Fresh noise every period mostly weakens winner-take-all, so S1 is closer to a test of self-reinforcement.
- *Demand shifts are exogenous.* Leaving a position because tastes change is neither lock-in "absent shock" nor path creation from inside.
- *S3 has no embedded agency.* The propensity is a fixed random number and the redrawn value does not depend on the reused component. "Endogenous bricolage" and "path creation" claim more than the rule contains.
- *The entropy ceiling is not 1.* With 10 replays and seven equally likely winners, expected normalised entropy is about 0.85 (first-order small-sample correction: 1 - 6/(2 x 10 x ln 7)). Observed values reach 0.78. The scale in the report therefore understates how close some cells are to a lottery.

The report never names Vergne & Durand or Garud et al., and does not state Q-1 or Q-2. The theoretical question disappears between the spec and the conclusions.

**What would settle it.**
1. Check which stream the landscape lookups use and that `m3_freeze_init_1bit` is FALSE in the M-3 grid.
2. Repeat M-3 with the landscape drawn from a generator keyed to firm, characteristic and design, so that only the order of events varies.
3. Test self-reinforcement: fork the same world at period t, give one random firm a few extra sales, and measure its later share. Repeat at several t. An early nudge that lasts and a late one that fades would be real evidence.
4. Compute entropy with a small-sample correction, or use at least 50 replays.

**Proposed fix.** Wording now: retitle the section "Sensitivity of the outcome to chance events", correct the "fixed start" sentence and the entropy scale, and state the research questions and which parts are answered. New simulation for 2 to 4. M-3 is open, so no locked decision is involved. The authors should check the exact definitions in the source, including the role of suboptimality and negative externalities, before relying on the spec's paraphrase.

**Severity: major.**

### M5. "Noise matters most" compares switches of unequal strength

**Claim at stake.** Summary: "Noisy consumer choice has by far the largest effects"; "Search debt barely matters"; Figure 4 caption.

**Why it is a problem.** The three "on" values were not put on a common scale.

- *S1 is strong, and stronger where more firms live.* "Chosen 90% of the time" holds for two products 0.1 apart. With about 25 similar products, buyers in Experiment 2 pick their own best product only 31% of the time **[store: `choice_accuracy` 0.309 in 30-60-90]**. The report gives only the 24-point fall at 0.5. A fixed Δ also means different things by regime, because quality differences between firms are narrower under flat tastes.
- *S2 is weak for firms with customers.* D = 3 is at most three extra tries until repaid. The whole market of 70 consumers funds up to about 70 tries per period. In Experiment 1 total paid tries rise by 9% under flat tastes and change by less than 2% elsewhere **[store]**.
- *S2 is strong for entrants without customers.* In 30-60-90 it raises accepted additions from 50 to 126 per world **[store]**. So the null has two different explanations: a tiny dose for incumbents, and an ineffective one for entrants.
- *S3 is rarely used, and is off when measured.* Accepted co-options are 0.3–1.5 per world in Experiment 1 and 5–8 in Experiment 2 **[store]**. Co-option is impossible under flat tastes, yet every Experiment 2 outcome at T is measured 15–45 periods into the flat phase. The reported quality null for S3 is therefore measured long after the mechanism stopped. My quick look at the earlier phase ends (t = 59 and 89, 30-60-90) also finds no regret effect (-0.005 ± 0.008 and -0.001 ± 0.010), so the null probably survives **[store]**. It should be shown there, where it means something. The third shift also enters the renewal average although S3 cannot act after it.

**What would settle it.** Tabulate for each switch and scenario the share of decisions it changes: purchases, paid tries, accepted innovations. For S3, read the effects at the end of each non-flat phase from `exp2_period` (for example t = 59 and 89) and average renewal over the first two shifts only.

**Proposed fix.** Re-analysis of stored data for the dose table, the phase-end effects and renewal by shift (`renewed_1` to `renewed_3` are stored). Wording: replace the ranking by "at the chosen values". New simulation: debt limits scaled to revenue, for example D = 10 (one period's average sales of an initial firm) and D = 70, as sensitivity runs. The locked baseline D = 3 can stay.

**Severity: major.**

### M6. The modularity results are partly built in (S3) and partly composition (S1)

**Claim at stake.** Summary: "The price is lower modularity" (S1); "Component co-option lowers modularity" (S3). Figure 11 presents a trade-off.

**Why it is a problem.**
- *S3.* An accepted co-option adds a link to an existing component, which lowers the index by definition. The test suite checks exactly this. The sign is an accounting result, not a finding.
- *S1.* Modularity at T is an unweighted mean over living firms. It starts at 0 and rises as a firm adds components. S1 keeps many small firms alive. In 30-60-90 firm numbers go from 8 to 26, the leader's share from 97% to 22%, and mean components from 16.5 to 6.3 **[store]**. The fall can come from who is counted, and from sales being split across more firms, which is F&R's own resource channel. It need not mean that any given product became less modular. In S0 the mean is itself dominated by recent entrants that copy the leader's architecture.

**What would settle it.** A re-run with firm-level architecture: sales-weighted modularity, the leader's modularity, and modularity at equal numbers of components or cumulative tries. For S3, compare the observed fall with the fall implied by applying the accepted co-options to S0 products.

**Proposed fix.** Wording now: call the S3 sign built in and present only its size and the lack of compensating quality gain as results; call the S1 effect "average modularity of living firms". A re-run for the weighted and leader versions.

**Severity: major** for S1 and Figure 11, moderate for S3.

### M7. "Incumbent renewal" measures persistence

**Claim at stake.** M-4; Sections 4.2 and 4.4; the claim that co-option brings no gain in renewal.

**Why it is a problem.** A leader counts as "renewed" if it still leads or ranks in the top two on quality. One that changed nothing counts fully. This is incumbency persistence, which the path-dependence literature would read as possible lock-in, the opposite of renewal in the Garud et al. sense. It also has no baseline for how often any firm of similar rank would pass.

Averaging hides the clearest pattern. In S0, 30-60-90, the pre-shift leader passes in 10.5% of worlds after the first shift, 59.5% after the second and 44% after the third **[store]**. S1 slightly *raises* the first figure (13%) and lowers the other two.

**What would settle it.** Confirm that `renewed` contains no condition on design change. In a re-run, count the accepted component and architecture changes of the pre-shift leader in the window, and cross-tabulate change with survival and leadership. As a baseline, use the pass rate of the firm ranked second on sales before the shift.

**Proposed fix.** Wording now: rename to "incumbent persistence" and show the three shifts separately (re-analysis of stored data). Defining renewal as *changed and still leading* is an addition to locked M-4 and needs the author's approval.

**Severity: moderate** (major for the path-creation part of Q-2).

### M8. The Experiment 2 gap touches the outcome where S1 looks largest

**Claim at stake.** Section 2: firm counts of about 27 and 8 against roughly 20 and 13.5 in F&R's Figure 6, "not resolved". Section 4.2: +17.8 firms.

**Why it is a problem.** The S0 count at T is mostly a waiting queue. Entrants that never sell are counted for two periods: 3 x 2 = 6, plus one monopolist = 7. The stored median is 7 in two schedules and 8 in the third **[store]**. So "8 firms" says little about market structure, and the count depends on bookkeeping.

The two gaps have opposite signs, so one bookkeeping change cannot close both. Two leads:
- *At the end:* counting after entry adds 3, and exit only after a fourth period without sales adds 3 more. This gives about 13.7, close to 13.5, but would widen the first gap.
- *Before the first shift:* entrants copy the parent's landscape. Under fully polarised demand, an entrant whose relevant bits match the parent has exactly the same score. Ties are broken at random for each consumer in each period, so clones share customers and stay alive. I found no tie rule in the published text. A rule favouring the incumbent would lower the early count.

The quality results do not depend directly on the count, and Experiment 1 replicates, so this does not undermine the whole study. It does threaten every firm-count result in Experiment 2. If tie-breaking is the cause, it also threatens the S0–S1 comparison, because noise removes exact ties.

**What would settle it.** In a re-run of S0, 30-60-90: at t = 29, the share of living firms exactly tied with another firm on their best characteristic and the number with positive sales; at T, the number with positive sales in the last three periods. Then one variant with incumbent-favouring ties and one with counting after entry. Asking the authors of the paper is cheaper still.

**Proposed fix.** Wording now: report "firms with sales" or the effective number of firms beside the raw count, and limit Experiment 2 firm-count claims to direction. New simulation for the two variants. Changing a baseline rule would be a change to a locked decision; a robustness variant is not.

**Severity: moderate** (major for firm-count claims).

### M9. One average-quality scale is used where there is no single best product

**Claim at stake.** The title; "Quality is always measured ... averaged over all consumers"; historical regret in Experiment 2.

**Why it is a problem.**
- *Horizontal differentiation.* Under polarised demand seven segments want different things. A specialist that serves its segment perfectly scores poorly on the all-consumer average. The report says the gap "may partly reflect specialisation". The stronger point is that "the best product" is not defined there, so neither the gap (0.048) nor regret (0.095) shows a failure in that regime.
- *Changing yardstick.* Each shift changes the weights used to score products, but the historical maximum is carried across shifts. Regret after a shift can compare today's leader with a maximum scored under other tastes. With unequal segment sizes (70 consumers, seven segments), polarised scores vary more than flat ones, and a maximum over hundreds of firms picks up that variation.

**What would settle it.** Recompute regret with the maximum reset at each shift, or with past products rescored under current weights. Add a consumer-based measure: the true quality each consumer obtains, divided by the best available to them, and the same including exited products.

**Proposed fix.** Wording now: restrict "best product" to flat and moderate demand. A re-run for the rescored regret and the consumer measure. These add to locked M-1 and M-2 without replacing them.

**Severity: moderate.**

### M10. Nulls and additivity are claimed more firmly than the tests allow

**Claim at stake.** Summary: "The mechanisms mostly add up"; "Search debt barely matters".

**Why it is a problem.** The limits section rightly says that no detectable effect is not a zero effect, but the summary reads as if it were. Interactions are estimated less precisely than main effects, so few significant ones is weak evidence of additivity. Eleven were found where about six are expected by chance, which hints at some. The report itself shows a case: co-option raises firm numbers in Experiment 2 only with noise on, so its averaged "main effect" describes neither condition. Additivity also depends on scale, and rates and counts are bounded.

**What would settle it.** State for each main outcome the smallest effect that would matter, and check whether the 95% interval lies inside it. Compare the width of the interaction intervals with the main effects. Report S3 separately for noise off and on.

**Proposed fix.** Re-analysis of stored data and wording ("no clear evidence against additivity at this sample size"). The larger run would help here more than anywhere else.

**Severity: moderate.**

### M11. Experiment 2 supports no general claim about changing demand

**Claim at stake.** Experiment 2 described as "when demand shifts"; three schedules treated like separate confirmations.

**Why it is a problem.** Demand always moves in one direction, polarised to flat, through the same steps. All three schedules shift at t = 60 and end in the same regime, so they share the mechanism in M1 and are not independent support. Entry is a fixed three per period, never affected by profits or crowding, which drives the queue in M8. F = 7 and 70 consumers are never varied, although the top-quartile rule and segment sizes depend on them.

**What would settle it.** The reverse sequence (flat to polarised) and the constant-demand control of M1. One check with more consumers.

**Proposed fix.** Wording now: "when demand moves from polarised to flat". New simulation for the reverse order.

**Severity: moderate.**

### M12. "The same 200 worlds" is accurate only at the start

**Claim at stake.** Summary and Section 1.3: "Each result compares the same 200 simulated worlds with and without a mechanism."

**Why it is a problem.** Cells share consumers and initial firms. Landscape values are drawn in order of use, so after the first divergence even the same firm faces a different landscape. In Experiment 2 the correlation of final outcomes between S0 and the single-switch cells is mostly close to zero (historical regret: -0.11 to 0.07) **[store]**. The intervals remain valid, because they use the spread of the actual differences. But pairing adds almost no precision there, and no firm can be followed across cells, which also affects any later count of firms "rescued by debt".

**What would settle it.** Correlate paired outcomes in `exp_world` by scenario and metric, and compare paired with unpaired standard errors.

**Proposed fix.** Wording: "start from the same consumers and firms". The keyed landscape in M4 would also fix this, as a new simulation that needs its own approval because it alters the core random-number design.

**Severity: minor.**

## Conclusions the data support but the report misses

1. **Within-firm search, not market selection, appears to cause most of the quality loss under flat tastes** (M1). This is probably the most interesting finding, and it concerns F&R's published rule, not an extension. The report has the pieces (Table 2) but does not draw the conclusion.
2. **The first demand shift displaces the incumbent; later ones much less** (M7). This speaks directly to F&R's "structural rigidity".
3. **Debt more than doubles accepted additions in Experiment 2 and changes almost nothing else** (M5). Lack of finance does not appear to be what holds entrants back.
4. **Noise serves more consumers in some settings.** Total sales rise from 1,494 to 1,654 under flat demand and by 65–307 in Experiment 2 **[store]**. This belongs beside the finding that individual choices get worse.
5. **Initial quality predicts the final outcome less as demand polarises.** The mean rank correlation falls from 0.58 under flat to 0.30 under polarised tastes **[store: `m3_summary`]**. It is computed but not reported.

## The most important fixes

1. Re-attribute the S1 result: show effects by phase and add the constant-demand control with entry (M1).
2. Benchmark or demote the killed-superior rate, and take it out of the first line of the summary (M2).
3. Say plainly that lock-in and path dependence are not yet tested. Then add the no-exit counterfactual and the nudge test (M3, M4).
4. Publish a dose table and stop ranking the mechanisms without it. Measure S3 before the flat phase (M5).
5. Rename "renewal" to "persistence", and report leader or sales-weighted modularity (M6, M7).

Wording changes and re-analysis of stored data cover the first step of each, except the weighted modularity, which needs a re-run. They should be done before external reviewers see the report.

## What is sound and should be kept

- Exact nesting of every switch at "off", separate random streams, and an engine verified against a reference version.
- Quality measured without noise, and an observer that cannot affect the simulation.
- The acceptability filter applied before the noise, so noise never creates a purchase below the threshold.
- The full factorial design, differences taken within worlds, and intervals shown throughout.
- The replication of the Experiment 1 patterns, and open disclosure of the Experiment 2 gap.
- Table 2, which already points to the best result in the study.
- The limits section. The task is to carry its caution into the summary.
