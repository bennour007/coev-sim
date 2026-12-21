# Test run: results, what they mean, and how to tighten the design

Date: 2026-12-21. Run from an empty store (`tar_destroy()`), with `CO_EVO_RUN_MODE=test`:

| Part | Worlds |
|:--|:--|
| Each of the 8 cells | 2,000 |
| Review checks | 1,000 |
| M-3 path-dependence worlds, 10 replays each | 100 |

- **Run:** 1,485 targets in **11 min 38 s** wall time (2 h 49 min of worker time), no errors.
- **Checks:** all 6 test suites passed, and the world audit passed all 10 checks.

Effects are paired by world, so S1, for example, means "S1 on minus S1 off", averaged over the other two switches. Brackets are 95% CIs.

## 1. What we found

### Baseline (S0) against the paper
- 15 of 69 published points match. The order across demand regimes is right, but the levels are not.
- **Flat demand (1/F):** all 2,000 worlds end with one firm. The paper shows about 1.2 firms throughout.
- **Exp 2:** we end with 7.6 firms, against 13.6 published.
- **Fig 5A** (search attempts) matches in 4 of 4 regimes.
- **So our S0 is not yet the paper's S0.** Every extension effect below is measured against our baseline.

### Does the market kill good products?
Among firms old enough to exit, we compare how often those that actually exited were "superior" with the rate under a random exit from the same pool:

| | 1/F | 0.5 | 0.7 | 1.0 | mixed | 30-60-90 | 15-60-105 | 45-60-75 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| observed | 0.39 | 0.76 | 0.85 | 0.87 | 0.69 | 0.61 | 0.53 | 0.67 |
| random | 0.52 | 0.89 | 0.94 | 0.96 | 0.89 | 0.81 | 0.80 | 0.82 |
| gap | −0.14 | −0.13 | −0.10 | −0.10 | −0.21 | −0.20 | −0.27 | −0.14 |

- **Selection beats chance everywhere:** exiting firms are less often superior than a random draw would be.
- **But the "superior" label is too loose:** 80–96% of firms that could exit count as superior at some point, so the measure has little room to vary.

### Choice noise (S1): the only large effect

| | Exp 1 | Exp 2 |
|:--|:--|:--|
| surviving firms at T | +0.75 to +2.50 | +17.6 to +20.5 |
| historical regret at T | −0.001 to −0.043 | −0.08 to −0.12 |
| leader's true quality at T | up to +0.07 | +0.08 to +0.13 |
| share of choices that are the best product | −0.16 to −0.29 | **−0.69 to −0.73** |

**Mechanism, from the check that switches exit off.** In Exp 1, the noise effect with exit switched off is:

| β | Effect with exit off | Reading |
|:--|:--|:--|
| 0.7 | about 0 | all of the noise gain comes from keeping firms alive |
| 1/F | about half the full effect | half comes through survival |
| 1.0 | none of it comes through survival | |

**Dose.** The same δ = 0.1 is a much stronger treatment in Exp 2: 70% of choices there are not the best product, against 16–29% in Exp 1. Close quality gaps among about 30 firms make the noise decisive.

**Tie rule.** Under flat demand our code draws the firms' search target at random each period; the paper does not say how ties are broken. With the nearly-flat probe:
- the Exp 2 regret effect falls from −0.112 to −0.062;
- with entry, it falls from −0.144 to −0.080;
- Exp 1 holds (−0.033 → −0.038).

**Measurement artefact.** At β = 1.0, 41.5% of S1 worlds have no exits, and the observer scores those as a killed-superior rate of 0. The headline −0.55 effect is therefore mostly that default; the effect on runs with exits is −0.22.

### Search debt (S2): small
- **Survival:** in Exp 1, +0.10 to +0.24 surviving firms.
- **Selection:** the killed-superior rate rises by +0.04 to +0.05 except at 1.0. Against random exit, debt makes exit slightly *less* selective (+0.015 to +0.037).
- **No effect** on regret or leader quality.
- **Exp 2:** effects are about zero.

### Co-option (S3): changes architecture, not selection
- **Modularity:** lower everywhere it can operate, by −0.002 to −0.053; the largest drop is at 15-60-105.
- **Renewal:** −0.023 in Exp 2.
- **No effect** on regret or quality.
- Part of the modularity drop is built in: co-option reuses a component for several characteristics.

### Interactions
20 of 128 interaction terms are significant, all small:
- S1×S2 on the number of firms;
- S1×S3 on modularity.

The factorial adds little beyond the main effects.

### Path dependence (M-3)
- **Contingency is high.** Replaying the same world 10 times gives a leader entropy of 0.48–0.74, close to a pure lottery among 7 firms (0.82).
- **The hidden start matters.** Freezing the starting design that the firms don't observe lowers the entropy by 0.06–0.20. Part of what looks like contingency is that hidden initial state.
- **Noise raises contingency further.**

## 2. What it means, in one paragraph

The market selects better than chance, and its main failure is losing variety early: too few firms survive. Choice noise "helps" mainly by keeping firms alive, which mechanically raises the chance that a good design is still around later. Its size depends on a dose that isn't comparable across experiments, and in Exp 2 on a tie rule the paper does not state. Debt and co-option barely touch selection; co-option shifts architecture. None of this can yet be read as a statement about the paper's model, because our baseline does not reproduce it.

## 3. Identification problems in the current design

1. **The baseline is not identified.** Several open rules (tie rule, exit timing, the pleiotropy draw O5, entry details) each plausibly explain the level gap, and none is pinned down.
2. **The treatments have unequal, scenario-dependent doses.** One δ, one D and one θ cannot be compared with each other, or across experiments.
3. **The outcomes are not clean.**
   - The killed-superior rate is saturated, scores worlds with no exits as 0, and rises with exposure.
   - Renewal measures persistence.
   - Regret mixes selection with innovation.
4. **Mediation is mixed into the effects.** Most S1 effects run through the number of firms (composition). The current contrasts report total effects only.
5. **Exp 2 is one path.** It has one direction of change and three schedules. It cannot separate "a demand shift" from "this sequence of β values".
6. **Lock-in (half of Q-1) has no estimand.**

## 4. A tighter, more principled framing

**One question:**

> Does market selection raise the quality of what is offered, and through which channel?

Answer it with one estimand, three clean designs and one calibration step.

### 4.1 One estimand: the Price decomposition
Split the change in mean (sales-weighted) true quality between t and t+1 into two parts:

**Δ mean quality = selection + innovation**

- **Selection term:** Cov(fitness, quality) / mean fitness, where fitness = share growth, exit counting as 0.
- **Innovation term:** the quality change within firms that stay.

"Does the market keep the best products?" then becomes "is the selection term positive, and how large is it?" Both terms are computed per period from data the observer already has. This replaces the killed-superior rate, regret and renewal with one decomposition that adds up exactly.

### 4.2 Design A: firm-level selection gradient (Exp 1)
In Exp 1 the 7 initial firms are identical across cells at t = 0, because of common random numbers.

- **Estimate:** regress survival to T (or the final share) on each firm's initial true quality, with world fixed effects. The slope is the selection gradient.
- **Compare** the slope across cells. Each firm is its own control, so the effect of noise or debt on *which* firms survive is identified at the firm level, not only on averages.

### 4.3 Design B: mediation by exit (2×2)
Cross noise on/off with exit on/off. We already have this: it is the "kept" check.

- noise with exit on = **total effect**;
- noise with exit off = **effect not through survival**;
- the difference = **the survival channel**.

Report this as the main S1 result. Do the same for debt. With exit off, debt's effect is the effect of extra search on credit alone, separated from its "runway" effect on survival.

### 4.4 Design C: dose-response on a common first stage
Sweep each mechanism over 4–5 doses: δ, D, and the co-option rate. For each dose, measure its direct ("first-stage") effect:

| Mechanism | First stage |
|:--|:--|
| S1 | share of choices that are not the best |
| S2 | tries made on credit |
| S3 | co-options accepted |

Plot the outcome (the selection term from 4.1) against the first stage. Mechanisms are then compared per unit of first stage, a Wald-type ratio, instead of at arbitrary doses.

Express noise relative to the quality spread among firms (noise SD / SD of W), so the same dose means the same thing in Exp 1 and Exp 2.

### 4.5 Design D: demand shift as an event study
Replace the three schedules with a single shift from β_a to β_b at a fixed t₀, for every ordered pair of the four β levels (both directions). Plot the outcome against t − t₀. This separates the effect of a shift from its direction and size, which Exp 2 cannot do.

### 4.6 Lock-in, defined
**Lock-in at T:** the leader at T has lower true quality than a design that was available earlier (the best ever).

Path dependence is then a variance split of an outcome across replays of the same world:
- share explained by the world (start fixed);
- share due to the replay.

Run it with the hidden start frozen and redrawn. This turns M-3 into one number per mechanism.

### 4.7 Baseline first
Before any extension claim:
- treat the open rules (tie rule, exit timing, pleiotropy draw, entry) as a small calibration factorial;
- pick the combination closest to the 69 published points, by minimum distance;
- or report every extension effect across all plausible baselines and keep only the effects that survive them all.

Ask the authors for their code in parallel.

### What to drop or demote
- **Demote to the appendix:** the full 2×2×2 factorial (interactions are small); renewal; best-ever-killed (it is 1 in every Exp 2 world).
- **Report only next to the random-exit benchmark:** the raw killed-superior rate.

## 5. Pipeline notes
- The slowest target is now `chk_sim`, the review checks that still run R-level code: 40 worker-minutes for 1,000 worlds. Moving these checks to the C++ engine (speed proposal, point 5) is the next speed step.
- Worker times in this run are not a clean before/after speed comparison, because 12 workers shared the machine. Use the 100-world timing check in `revision/speed_proposal.md` for that.
- `results/report.html` and `revision/next_steps.html` were re-rendered from this store. Their text still describes older runs.
