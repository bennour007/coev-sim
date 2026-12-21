# Methodological & Conceptual Note: Co-Evolution of Market Structure, Product Architecture, and Selection Efficiency

**Target Audience:** Coding & Pipeline Agent (`agy`) refactoring the R `targets` pipeline and `.qmd` reporting suite.  
**Status:** Core model (`S0`), 5th demand regime (`D-1`), extensions (`S1`, `S2`, `S3`), dual-ranking diagnostics (`M-1`, `M-2`, `M-4`), and $2 \times 2 \times 2$ factorial design (`D-8`) are **locked**. Two items (`D-7` entrant propensity in Exp 2; `M-3` Fixed-$I$ steady-state path-dependence metric) remain **open** and should be implemented as clean configurable switches.

---

## 1. Conceptual & Theoretical Framing

This project extends **Frenken & Romagnoli (2026)** (*Industrial and Corporate Change*, `doi:10.1093/icc/dtag047`) by staging the classic **Path Dependence vs. Path Creation** debate (**Vergne & Durand, 2010**, *JMS* 47:4; **Garud, Kumaraswamy & Karnøe, 2010**, *JMS* 47:4) inside a co-evolutionary generalized NK market model.

1. **Base (`S-1`, Frenken & Romagnoli 2026):** Models market shakeouts and endogenous product modularity under heterogeneous consumer preferences ($\beta^{\text{mode}} \in \{1/F, 0.5, 0.7, 1\}$). Firms conduct free local 1-bit component search and self-financed architectural component *addition* ($R_j > 0$); consumers choose deterministically (`argmax`) above a threshold $W^i$. The paper invokes "path dependence" and "structural rigidity" after demand shifts, but never tests whether its double-selection engine kills superior products or locks in inferior designs, and explicitly leaves non-additive architectural change (and declining modularity) to future work.
2. **Lens (`S-2`, Vergne & Durand 2010):** Defines strict path dependence as a non-ergodic stochastic process combining **(i) contingency** and **(ii) self-reinforcement with negative externalities**, causing **lock-in** absent exogenous shock ($\forall(O,I),\; \Pr(O \mid I) < 1$). They explicitly prescribe controlled computer simulations with fixed initial conditions, explicit random seeds, and ex-ante horizons to test path dependence and suboptimality rigorously.
3. **Contrast (`S-3`, Garud et al. 2010):** Argues that lock-in is only provisional stabilization. Embedded actors exercise **path creation** by mobilizing past elements through **bricolage** and **pre-amplifying investments** to escape lock-in from inside ("those who have most to lose proactively making their own creations obsolete to survive").

### Core Research Questions
* **`Q-1` (Selection Efficiency):** Does Frenken & Romagnoli's double-selection mechanism kill high-quality products and lock in inferior designs under baseline (`S0`) and extended rules?
* **`Q-2` (Mechanisms & Trade-offs):** How do **consumer choice noise** (`S1`: contingency), **search debt** (`S2`: weakening self-reinforcement / pre-amplifying runway), and **component co-option** (`S3`: endogenous bricolage) jointly shape survival, selection efficiency, incumbent renewal, and product modularity?

---

## 2. Exact Model Specification

### 2.1 Core Baseline (`S0`) + 5th Demand Regime (`D-1`)

* **Entities & Scales:** $F = 7$ product characteristics, $I = 10F = 70$ consumers, $J_0 = F = 7$ initial firms. Horizon: $T = 30$ (Experiment 1, no entry) and $T = 120$ (Experiment 2, 3 entrants/period).
* **Generalized NK Products:** Firm $j$ holds bit-string $x_j \in \{0, 1\}^{N_j}$ and binary architecture matrix $A_j \in \{0, 1\}^{F \times N_j}$. Starts fully integrated ($N_j = 1$, $P_1 = F$). Use **lazy memoized hash tables** per characteristic $f$ (keyed by the bits in $f$'s polygeny set) so $2^N$ arrays are never allocated; entrants in Exp 2 share incumbent tables copy-on-write (fresh environment allocated whenever an accepted architectural change modifies row $f$).
* **Modularity Index (Frenken 2006):**
  $$M_j = 1 - \frac{1}{N_j} \sum_{n=1}^{N_j} \log_F(P_n), \qquad P_n = \sum_{f=1}^F A_{j, fn}.$$
* **Consumers & 5 Demand Regimes (`D-1`):**
  * Each consumer $i$ draws fixed $W^i \sim \text{Uniform}(0,1)$ and fixed modal characteristic $f_i \sim \text{Uniform}\{1, \dots, F\}$ at $t=0$.
  * **Regimes 1–4 (Paper):** Common $\beta^{\text{mode}} \in \{1/F,\; 0.5,\; 0.7,\; 1.0\}$.
  * **Regime 5 (`D-1`, Mixed/Uniform):** Consumer-level $\beta_i^{\text{mode}} \sim \text{Uniform}(1/F, 1)$ drawn once per consumer at $t=0$.
  * Weights: $\beta_{f_i}^i = \beta_i^{\text{mode}}$ and $\beta_f^i = (1 - \beta_i^{\text{mode}})/(F - 1)$ for $f \ne f_i$. True perceived quality: $W_j^i = \sum_{f=1}^F \beta_f^i w_{j,f}$.
* **Period-$t$ Sequence:**
  1. *Regime Update (Exp 2 only):* Update $\beta^{\text{mode}}$ at transition periods ($t \in \{30,60,90\}$, $\{15,60,105\}$, or $\{45,60,75\}$).
  2. *Market Selection:* Form acceptable set $\mathcal{A}_i(t) = \{j : W_j^i(t) \ge W^i\}$. If $\mathcal{A}_i = \emptyset$, no purchase. Under `S0`, buy 1 unit from $\arg\max_{j \in \mathcal{A}_i} W_j^i$ (uniform random tie-break).
  3. *Accounting & Exit:* $R_j \leftarrow R_j + q_j(t)$. If $q_j > 0$, reset $z_j \leftarrow 0$ and update $\bar{\beta}_j = \frac{1}{q_j}\sum_{i \in I_j} \beta^i$. If $q_j = 0$, $z_j \leftarrow z_j + 1$ (retain last $\bar{\beta}_j$, or uniform $1/F$ if never sold). Firms with $z_j \ge 3$ exit permanently.
  4. *Innovation Search (each surviving firm, at most 1 accepted innovation/period):*
     * Target $f^* = \arg\max_f \bar{\beta}_{j,f}$ (random tie-break).
     * *Component innovation (free):* Greedy 1-bit search over $f^*$'s polygeny set ($A_{j, f^* n} = 1$). Adopt highest neighbor strictly improving $w_{j, f^*}$ (updating all $w_{j, f'}$ affected by the flipped bit) and end search for period $t$.
     * *Architectural innovation (paid, if stuck):* Loop while $R_j > 0$ (or $R_j > -D$ under `S2`), spending 1 resource per attempt, stopping on the first accepted change. Standard addition draws $a_{\text{new}}$ with $a_{\text{new}, f^*} = 1$ and $a_{\text{new}, f} \sim \text{Bernoulli}(0.5)$ for $f \ne f^*$, redraws $w_{j,f}^{\text{new}} \sim U(0,1)$ for affected $f$, and accepts iff $\sum_f \bar{\beta}_{j,f} w_{j,f}^{\text{new}} > \sum_f \bar{\beta}_{j,f} w_{j,f}^{\text{old}}$.
  5. *Entry (Exp 2 only):* 3 entrants/period pick an incumbent proportional to current sales $q_j(t)$, copy its landscape $(A_j, \text{tables})$, and draw a random bit-string $x \in \{0,1\}^{N_j}$ with $R=0, z=0$.

---

### 2.2 The Three Extension Switches (Exact Nesting at "Off")

| Switch | Parameter | Off (`S0`) | Baseline On | Sensitivity Grid |
|---|---|---|---|---|
| **S1: Choice Noise** (`D-2`, `D-3`) | $\mu = \Delta / \ln 9$ | $\mu = 0$ | $\Delta = 0.1$ ($\mu \approx 0.0455$) | $\Delta \in \{0.05, 0.1, 0.2\}$ |
| **S2: Search Debt** (`D-4`) | Ceiling $D$ | $D = 0$ | $D = 3$ | $D \in \{1, 3, 5\}$ |
| **S3: Co-option** (`D-5`, `D-6`) | $p_{c,j} \sim U(0,1)$, $\theta$ | $p_{c,j} = 0$ | $p_{c,j} \sim U(0,1)$, $\theta = 1/F$ | $\theta \in \{1/F,\; 1/(2F)\}$ |

* **S1 (Noise — `D-2`, `D-3`):** Filter $\mathcal{A}_i(t) = \{j : W_j^i \ge W^i\}$ *first* (preserving total market size). For $i$ with $\mathcal{A}_i \ne \emptyset$, draw $U_j^i(t) = W_j^i(t) + \mu \varepsilon_j^i(t)$ with $\varepsilon_j^i \overset{\text{iid}}{\sim} \text{Gumbel}(0,1)$ redrawn each period from `choice_noise` stream, and pick $\arg\max_{j \in \mathcal{A}_i} U_j^i(t)$.
* **S2 (Debt — `D-4`):** Paid architectural tries continue while $R_j > -D$. Sales repay automatically via $R_j$. Exit rule ($z_j \ge 3$) is unchanged; exiting firms leave debt unpaid.
* **S3 (Co-option / Bricolage — `D-5`, `D-6`, `D-7`):**
  * Redundant component set for firm $j$:
    $$\mathcal{C}_j = \Big\{g \in \{1,\dots,N_j\} : A_j(f^*, g) = 0 \;\text{ and }\; \max_{f : A_j(f, g) = 1} \bar{\beta}_{j,f} < \theta\Big\}.$$
  * Each initial firm draws a fixed bricolage propensity $p_{c,j} \sim \text{Uniform}(0,1)$ once at $t=0$.
  * On each paid try: if $\mathcal{C}_j \ne \emptyset$, attempt **co-option** with probability $p_{c,j}$ (drawn from `search_coopt` stream), else standard **addition**. If $\mathcal{C}_j = \emptyset$, always attempt addition.
  * *Co-option action:* Pick $g \in \mathcal{C}_j$ uniformly, set $A_j(f^*, g) = 1$, redraw *only* $w_{j, f^*}^{\text{new}} \sim U(0,1)$, and accept iff $w_{j, f^*}^{\text{new}} > w_{j, f^*}^{\text{old}}$. Accepted co-option raises $P_g$ by 1 (lowering $M_j$) and resets row $f^*$'s lazy table.
  * *Open switch (`D-7` for Exp 2 entrants):* Default to redrawing $p_{c,j} \sim U(0,1)$ fresh per entrant (matching F&R's technological-only imitation), with a boolean config flag `inherit_propensity = FALSE` to allow toggling inheritance later.

---

## 3. Pillar 0: Non-Invasive Quality & Selection-Efficiency Observer (`M-1`, `M-2`, `M-4`)

Compute every period $t$ using **noiseless** true scores $W_j^i(t)$ (even when `S1` is on), with zero RNG consumption:

1. **Dual Firm Quality & Ranking (`M-1`):**
   * *Generalist quality & Borda rank:* $\bar{W}_j(t) = \frac{1}{I}\sum_i W_j^i(t)$ and mean ordinal rank $\bar{r}_j(t) = \frac{1}{I}\sum_i \text{rank}_i(j, t)$ (1 = best).
   * *Niche segment rank:* $r_j^{\text{seg}}(t)$ = firm $j$'s rank among consumers whose modal feature is firm $j$'s strongest feature $\arg\max_f w_{j,f}(t)$.
   * Track each firm's initial rank ($t=1$), peak rank, and rank at exit.
2. **Selection Failure Indicators (`M-2`):**
   * *Premature Exit ("Killing Good Products"):* (a) **Killed-Superior Rate** — fraction of exiting firms ($z_j=3$) whose generalist or niche rank at exit (or peak life rank) beat the 3-period smoothed market leader or sat in the top quartile; (b) **Best-Ever Killed Rate** — fraction of runs where a firm holding the #1 generalist or niche rank exited before $T$.
   * *Inferior Lock-in Gap:* Let $j_{\text{leader}}(t)$ be the 3-period trailing market-share leader. Track **Active Gap** $\Delta W_{\text{active}}(t) = \max_{k \in \text{alive}} \bar{W}_k(t) - \bar{W}_{j_{\text{leader}}}(t)$ and **Historical Regret** $\Delta W_{\text{hist}}(t) = \max_{\tau \le t,\, k} \bar{W}_k(\tau) - \bar{W}_{j_{\text{leader}}}(t)$.
3. **Exp 2 Renewal & Strategy Survival (`M-4`):**
   * *Incumbent Renewal Rate:* % of pre-shift leaders ($t \in \{29, 59, 89\}$) retaining leadership or Top-2 quality rank within 10 periods post-shift.
   * *Strategy Survival:* Mean surviving bricolage propensity $\bar{p}_c(t)$ over time.
4. **System Steady-State Path Dependence (`M-3`, `open` / configurable):**
   * Implement a lightweight replay helper that freezes `init` stream state (fixed initial landscapes & consumers $I$) and replays $R$ stochastic seeds, logging initial-vs-final rank correlation and surviving-firm set overlap (Jaccard) so the author can inspect and lock `M-3` once results are visible.

---

## 4. Verification & Testing Gate (Must Pass Before Full Factorial)

Implement automated `testthat` (or `targets` check targets) in this strict order:

1. **Common Random Numbers (CRN):** Strictly isolate 5 RNG streams per world (`init`, `choice_noise`, `search_add`, `search_coopt`, `entry`).
2. **Gate G0 (Core Replication):** `S0` reproduces Frenken & Romagnoli (2026) Exp 1 at $t=30$ within Monte Carlo error (monotonic survival; inverted-U modularity peaking at $0.5$); Exp 2 baseline gap documented; Observer causes zero behavioral change.
3. **Nesting Tests:** `S1` ($\mu=0$), `S2` ($D=0$), `S3` ($p_c=0$), and `S3` under flat tastes ($\beta^{\text{mode}}=1/F$) are **bit-for-bit identical** to `S0` on identical seeds.
4. **Unit & Invariant Tests:**
   * *S1:* $10^5$-draw calibration matches logit formula; two-product $\Delta = 0.1$ chooses better product $90.0\% \pm 0.5\%$; products below $W^i$ are never bought even at high $\mu$.
   * *S2:* $R_j \ge -D$ always; tries/period $\le R_j(t_{\text{start}}) + D$; zero-sales firm still exits at $z_j = 3$; firm at $-D$ selling 1 unit makes at most 1 try.
   * *S3:* $\mathcal{C}_j$ matches hand-built matrices; accepted co-option increases $P_g$ by 1, changes only $w_{f^*}$, lowers $M$; rejected co-option only costs 1 resource; empirical acceptance rate matches $1 - w_{f^*}^{\text{old}}$.
5. **S3 Crowding-Out Diagnostic:** Verify co-option share is 0% at $1/F$, spikes after Exp 2 shifts, and does not collapse architectural additions.

---

## 5. Experimental Design & `targets` / `.qmd` Reporting Blueprint

### 5.1 Experimental Grid (`D-8`)
* **Full $2 \times 2 \times 2$ Factorial (8 cells: `000` through `111`):**
  * **Exp 1:** 8 cells $\times$ 5 demand regimes ($1/F, 0.5, 0.7, 1.0, U(1/F,1)$) $\times$ $T = 30$.
  * **Exp 2:** 8 cells $\times$ 3 transition schedules (`30-60-90`, `15-60-105`, `45-60-75`) $\times$ $T = 120$.
* **Sensitivity Grids (1-at-a-time against `S0`):** $\Delta \in \{0.05, 0.1, 0.2\}$; $D \in \{1, 3, 5\}$; $\theta \in \{1/F, 1/(2F)\}$.
* **Reporting Convention:** Always compute **paired differences** `(cell − S0)` on identical world seeds, averaged across worlds with 95% confidence intervals.

### 5.2 `targets` Pipeline & `.qmd` Report Structure for Agy
Refactor the pipeline into clean modular stages:
1. `R/core_engine.R` — Pure `S0` + `S1`/`S2`/`S3` switches + isolated CRN streams.
2. `R/observer.R` — Pillar 0 dual-ranking, premature exit, lock-in gap, and renewal metrics.
3. `R/tests.R` — Automated Gate G0, nesting, unit, invariant, calibration, and crowding-out checks.
4. `_targets.R` — Parallelized (`crew` or `future`) branches: `tar_tests` $\rightarrow$ `tar_exp1_factorial` $\rightarrow$ `tar_exp2_factorial` $\rightarrow$ `tar_sensitivity` $\rightarrow$ `tar_report` (renders `report.qmd`).
5. `report.qmd` — Self-contained HTML report presenting:
   * **Section 1:** Verification & Gate G0 pass/fail summary table.
   * **Section 2 (Result 1 & 2):** 5-regime `S0` baseline (Fig. 3 + 5th curve) and `S0` Selection-Efficiency Audit (Killed-Superior Rate, Active Gap, Historical Regret).
   * **Section 3 (Result 4–6):** Individual switch effects (`S1`, `S2`, `S3`) with paired-difference time series, sensitivity curves, S2 rescued-firm survival, and S3 "Price of Bricolage" (Exp 2 renewal vs. modularity drop + surviving $\bar{p}_c(t)$).
   * **Section 4 (Result 7):** Master 8-Cell Factorial Table, Main-Effect & Pairwise-Interaction Forest Plot, and the **2D Efficiency–Modularity Frontier Map** (`000`..`111`).