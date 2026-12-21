# Swarm Handover Document: Post-Gate G0 (`T-1` Complete → Start at Stage 2)

**Date:** 2026-12-20  
**Completed Stage:** Stage 1 — Task `T-1` (Core `S0` Refactor + `D-1` 5th Regime + 5 Isolated CRN RNG Streams + Pillar 0 Observer + Gate G0 Suite)  
**Gate G0 Status:** **PASSED** (Independent `PASS` from both `Rev-Math` and `Rev-QA` after 1 review-and-fix cycle; `Rscript tests/test_g0.R` exits `0` with **875 assertions, 0 failures**)  
**Next Action for Incoming Swarm:** Launch **Stage 2 (`T-2`, `T-3`, `T-4`) immediately in parallel**, followed by **Stage 3 (`T-5`)** and **Stage 4 (`T-6`)**.

---

## 1. Authoritative Inputs & Non-Negotiable Governance Rules

Every incoming coordinator, builder, and reviewer **must** read both authoritative files in full before editing or reviewing code:
1. `docs/model_and_experiment_spec.md` — exact mathematical specification, verification gates, factorial design, and reporting blueprint.
2. `khawarzm/locked_record.md` — protocol state (`D-1`..`D-6`, `D-8`, `M-1`, `M-2`, `M-4` are **LOCKED**; `D-7`, `M-3`, `P-1`..`P-4` are **OPEN**).

### Governance & Model Policy
- **Respect locked signs:** Never simplify, alter thresholds, or reorder period steps.
- **Keep open signs configurable:** `D-7` (`inherit_propensity = FALSE` / `entrant_propensity_mode = "redraw"` default, `"inherit"` optional) and `M-3` (`run_m3_replays()` Fixed-$I$ Leader Entropy + Survivor-Set Jaccard + rank correlation) must remain configurable switches for the human author.
- **Never edit `khawarzm/` directly:** Record all test verdicts, runtime metrics, and candidate `R-` rows in `results/agent_handoff.md` (`T-6`).
- **Strict Builder / Reviewer separation & Hard Gate Policy:** No builder reviews its own work. Both `Rev-Math` (line-by-line spec & math audit) and `Rev-QA` (independent test execution & invariant checks) must issue `PASS` before any downstream `after` stage starts.
- **User Model Policy for the Next Swarm:**
  - **Primary builders & coordinator:** `Gemini Neon (High)` (`gemini-4-neon-high`).
  - **Reviews & revisions (`rev-math`, `rev-qa`, and revision passes):** `Claude Opus 5.5 (High)` (`claude-opus-5-5-high`) — *note: if the 5-hour third-party usage cap returns `RESOURCE_EXHAUSTED (429)`, fall back cleanly to `gemini-4-neon-high` and notify the user*.
  - **Smaller tasks & helpers:** `monitor` runs on `Gemini Helium (High)` (`gemini-helium-high`). Each primary builder is authorized to call `swarm{action:"add"}` within its owned file scope using `gemini-4-neon-high` for big sub-tasks or `gemini-helium-high` for smaller sub-tasks.

---

## 2. What Was Completed & Verified in Stage 1 (`T-1` / Gate G0)

### 2.1 Delivered Files (Approved Base — Do Not Modify in Stage 2)
All `R/core_*.R` files are pure base-R library modules with **zero top-level side effects** when sourced in order:

```r
source("R/core_rng.R")
source("R/core_landscape.R")
source("R/core_observer.R")
source("R/core_engine.R")
```

1. **`R/core_rng.R`**:
   - 5 isolated L'Ecuyer-CMRG CRN streams (`"init"`, `"choice_noise"`, `"search_add"`, `"search_coopt"`, `"entry"`) via `create_rng_streams(world_seed, replay_seed = NULL)`.
   - `with_rng_stream(rng, stream_name, expr)` saves/restores `.Random.seed` and `RNGkind()` via `on.exit()`, supporting arbitrary $k$-level nested cross-stream switches (`A -> B -> A`, `A -> B -> C -> A`, and `tryCatch` unwinds) without stream rewind or cross-contamination (patched and regression-tested after `Rev-Math` review `#8`).
   - Diagnostics: `snapshot_rng_streams(rng)`, `is_stream_untouched(rng, name)`, `with_zero_rng_guard(rng, expr)`.
2. **`R/core_landscape.R`**:
   - Lazy memoized generalized NK hash tables (`new.env(hash = TRUE, parent = emptyenv())`) per characteristic $f = 1 \dots F$, keyed by `make_polygeny_key()` (safely handles empty polygeny sets via `"_empty_"`).
   - Copy-on-write table reset `reset_char_table_cow(firm, f, w_val)` on accepted architectural changes modifying row $f$.
   - Frenken (2006) modularity `calc_modularity(A, F_chars)`, `init_firm()`, `imitate_firm()`, 5-regime consumer preference matrix `build_beta_matrix()` (`D-1`: $\beta_i^{\text{mode}} \sim U(1/F, 1)$), and `make_exp2_schedule()`.
3. **`R/core_observer.R`**:
   - Non-invasive Pillar 0 Observer (`observer_init()`, `compute_m1_rankings()`, `observer_step()`, `observer_finalize()`) operating strictly on noiseless $W_j^i(t)$ with **zero RNG consumption** (verified `identical()` across all outputs and RNG stream states for `observer = TRUE` vs `observer = FALSE`).
   - Implements `M-1` (generalist $\bar{W}_j(t)$, Borda rank $\bar{r}_j(t)$, niche segment rank $r_j^{\text{seg}}(t)$, initial/peak/exit ranks), `M-2` (Killed-Superior Rate, Best-Ever Killed Rate, 3-period trailing market-share leader $j_{\text{leader}}(t)$, Active Gap $\Delta W_{\text{active}}(t)$, Historical Regret $\Delta W_{\text{hist}}(t)$), `M-4` (Exp 2 Incumbent Renewal Rate within 10 periods post-shift & Strategy Survival $\bar{p}_c(t)$), and `M-3` (`run_m3_replays()` configurable Fixed-$I$ replay helper computing Leader Entropy, Survivor-Set Jaccard, and initial-vs-final rank correlation).
4. **`R/core_engine.R`**:
   - `make_sim_config(...)`, `make_hooks(...)`, `merge_hooks(...)`, `core_market_choice_s0(...)`, `core_can_attempt_arch_s0(...)`, `core_attempt_addition(...)`, `innovate_firm_step(...)`, and `run_world(world_seed, config, hooks = make_hooks(), replay_seed = NULL)`.
   - Exact tie-breaking (`1e-12` tolerance on `"choice_noise"` rather than R's `max.col()` `1e-5` relative tolerance), strict `>` on 1-bit component search ($w_{f^*}$) and architectural addition ($\sum_f \bar{\beta}_{j,f} w_f$), stop-on-first-accepted architectural change per period, uniform $1/F$ fallback for never-sold firms, and permanent exit at $z_j \ge 3$.
5. **`tests/test_g0.R`**:
   - 9-section Gate G0 verification suite (`Rscript tests/test_g0.R` → **875 assertions, 0 failures, ~133s**).

### 2.2 Gate G0 Verified Baseline Numbers (Save for `T-6` Report & `results/agent_handoff.md`)
- **Experiment 1 ($t = 30$, 400 CRN worlds/regime in `tests/test_g0.R`, independently confirmed on disjoint seeds by `Rev-QA`):**
  - `1/F (Diffuse)`: `n_firms = 1.000 (SE 0.000)`, `mod_t30 = 0.374 (SE 0.004)`, `killed_sup = 0.353`, `best_killed = 0.492`, `active_gap = 0.0000`, `hist_regret = 0.1674`
  - `0.5 (Moderate)`: `n_firms = 1.408 (SE 0.028)`, `mod_t30 = 0.384 (SE 0.003)` **[Inverted-U Peak]**, `killed_sup = 0.768`, `best_killed = 0.963`, `active_gap = 0.0020`, `hist_regret = 0.0826`
  - `0.7 (High)`: `n_firms = 2.292 (SE 0.038)`, `mod_t30 = 0.347 (SE 0.003)`, `killed_sup = 0.851`, `best_killed = 0.960`, `active_gap = 0.0046`, `hist_regret = 0.0260`
  - `1.0 (Polarized)`: `n_firms = 4.737 (SE 0.041)`, `mod_t30 = 0.241 (SE 0.002)`, `killed_sup = 0.872`, `best_killed = 0.555`, `active_gap = 0.0605`, `hist_regret = 0.1092`
  - `U(1/F,1) (D-1 Mixed)`: `n_firms = 3.337 (SE 0.045)`, `mod_t30 = 0.302 (SE 0.003)`, `killed_sup = 0.711`, `best_killed = 0.767`, `active_gap = 0.0028`, `hist_regret = 0.0205`
- **Experiment 2 ($T = 120$, 120 CRN worlds/schedule, zero `NA`/`NaN`):**
  - `Baseline (30-60-90)`: shakeout `27.27 (t=29) -> 18.62 (t=32) -> 7.92 (t=120)`, leader share `17.2% -> 37.6% -> 95.5%`, `mod_t60 = 0.311`, `mod_t120 = 0.427`, `renewal_rate = 37.5%`
  - `Early (15-60-105)`: shakeout `22.01 (t=14) -> 16.98 (t=17) -> 7.60 (t=120)`, `mod_t60 = 0.332`, `mod_t120 = 0.440`, `renewal_rate = 40.3%`
  - `Late (45-60-75)`: shakeout `28.88 (t=44) -> 19.77 (t=47) -> 7.74 (t=120)`, `mod_t60 = 0.286`, `mod_t120 = 0.416`, `renewal_rate = 35.6%`
  -*(Note: Quantitative Exp 2 firm-count gap vs F&R Fig. 6A under literal ODD entry rules is documented in `tests/test_g0.R:694-702`.)*

---

## 3. Stage 2 Pluggable Hook Contract (`make_hooks` / `merge_hooks`)

Stage 2 builders (`Builder-S1`, `Builder-S2`, `Builder-S3`) **must not edit `R/core_*.R`**. Each extension file exports a hook constructor returning a `co_evo_hooks` object (e.g., `make_s1_hooks()`, `make_s2_hooks()`, `make_s3_hooks()`), which Stage 3 composes for any of the 8 factorial cells (`000`..`111`) via `merge_hooks(...)`:

| Hook Slot | Owner | Exact Signature & Contract |
|---|---|---|
| `market_choice` | `Builder-S1` (`R/ext_noise.R`) | `function(W_mat, W_thresh, rng, config) -> integer(I_cons)`. Returns `0L` when $\mathcal{A}_i(t) = \{j : W_j^i \ge W^i\} = \emptyset$, else chosen column `1..J_alive`. **Critical:** Filter $\mathcal{A}_i(t)$ on noiseless `W_mat >= W_thresh` *first*; when `config$mu <= 0` (or `config$delta <= 0`), delegate directly to `core_market_choice_s0(W_mat, W_thresh, rng)` so $\mu = 0$ is bit-for-bit identical to `S0`. When `config$mu > 0`, draw $\varepsilon_j^i \sim \text{Gumbel}(0,1)$ (`-log(-log(runif(...)))`) **strictly inside `with_rng_stream(rng, "choice_noise", ...)`** for acceptable pairs and pick $\arg\max_{j \in \mathcal{A}_i}(W_j^i + \mu \varepsilon_j^i)$. |
| `can_attempt_arch` | `Builder-S2` (`R/ext_debt.R`) | `function(firm, config) -> logical(1)`. Returns `firm$resources > -as.integer(config$debt_limit)`. At `debt_limit = 0L`, this reduces identically to `firm$resources > 0L` (`S0`). |
| `post_firm_innovate` | `Builder-S2` / `Builder-S3` (chainable) | `function(firm, inno_res, resources_before, t, config) -> firm`. Zero-RNG invariant assertions / firm-level diagnostics after Step 4 (e.g., `firm$resources >= -config$debt_limit` and `inno_res$paid_tries <= resources_before + config$debt_limit`). |
| `init_firm_propensity` | `Builder-S3` (`R/ext_coopt.R`) | `function(firm, firm_id, rng, config) -> numeric(1)`. Draws $p_{c,j} \sim U(0,1)$ **strictly on `"search_coopt"`** (or returns `0.0` with **zero RNG draws** if fixed `p_c = 0` mode is configured), keeping `"init"` 100% untouched. |
| `entrant_firm_propensity` | `Builder-S3` (`R/ext_coopt.R`) | `function(entrant, incumbent, rng, config) -> numeric(1)`. Implements open switch `D-7`: when `isTRUE(config$inherit_propensity)` (`"inherit"`), returns `incumbent$p_c` with zero RNG; when `FALSE` (`"redraw"`, default), draws $p_{c,j} \sim U(0,1)$ **strictly on `"search_coopt"`** (or `0.0` when fixed `p_c = 0`), keeping `"entry"` 100% untouched. |
| `attempt_arch_step` | `Builder-S3` (`R/ext_coopt.R`) | `function(firm, f_star, beta_bar, rng, config, fallback_addition_fn) -> list(firm, accepted, action_type, new_pleio)`. `firm$resources` has already been decremented by `1L`. Compute $\mathcal{C}_j = \{g \in 1..N_j : A_j(f^*, g) = 0 \text{ and } \max_{f : A_j(f,g)=1} \bar{\beta}_{j,f} < \theta\}$ (`config$theta`). If $\mathcal{C}_j = \emptyset$ **or** `firm$p_c <= 0`, call `fallback_addition_fn(firm, f_star, beta_bar, rng)` immediately (**zero `"search_coopt"` draws when $p_c = 0$ or $\mathcal{C}_j = \emptyset$**, guaranteeing bit-for-bit nesting with `S0` both at $p_c = 0$ and under flat tastes $\beta^{\text{mode}} = 1/F$ where $\bar{\beta}_{j,f} = 1/F \not< 1/F$!). When $\mathcal{C}_j \ne \emptyset$ and `firm$p_c > 0`, draw `u < firm$p_c` on `"search_coopt"`; if `FALSE`, call `fallback_addition_fn(firm, f_star, beta_bar, rng)`; if `TRUE`, pick $g \in \mathcal{C}_j$ uniformly and draw $w_{\text{new}} \sim U(0,1)$ on `"search_coopt"`. Accept strictly (`w_new > firm$w[f_star]`): on accept, set `firm$A[f_star, g] <- 1L`, `firm$w[f_star] <- w_new`, call `firm <- reset_char_table_cow(firm, f_star, w_new)`, and return `list(firm = firm, accepted = TRUE, action_type = "coopt", new_pleio = sum(firm$A[, g]))`; on reject, leave `firm` unchanged and return `list(firm = firm, accepted = FALSE, action_type = "coopt", new_pleio = NA_integer_)`. |

---

## 4. Remaining DAG & Ready-to-Dispatch Task Specifications

### Stage 2 — Parallel Extensions (`T-2`, `T-3`, `T-4`) — **READY TO START IMMEDIATELY**

Dispatch `builder-s1`, `builder-s2`, and `builder-s3` **in parallel** in shared/inherited workspace (non-overlapping file ownership prevents any collision):

1. **Task `T-2` (`builder-s1` → `rev-math` + `rev-qa`):**
   - **Owned files:** `R/ext_noise.R` and `tests/test_s1.R` ONLY.
   - **Scope:** Post-threshold Gumbel(0,1) logit choice (`D-2`, `D-3`), $\mu = \Delta / \ln 9$, baseline $\Delta = 0.1$, sensitivity grid $\Delta \in \{0.05, 0.1, 0.2\}$, drawing exclusively on `"choice_noise"`.
   - **Mandatory QA Gate Checks:**
     1. *Nesting:* $\mu = 0$ ($\Delta = 0$) with `S1` hooks loaded is bit-for-bit `identical()` to `S0` across identical `world_seed`s (Exp 1 & Exp 2).
     2. *Threshold invariance:* Products with $W_j^i < W^i$ are **never** purchased even at extreme $\mu$ (e.g., $\mu = 10$), and total market sales $\sum_j q_j(t)$ at $t=1$ match `S0` identically on the same seed.
     3. *Logit calibration:* $10^5$ draws on two acceptable products separated by $\Delta = 0.1$ choose the better product $90.0\% \pm 0.5\%$; multi-firm empirical choice shares match exact analytical multinomial logit probabilities $\exp(W_j/\mu)/\sum_{k \in \mathcal{A}} \exp(W_k/\mu)$ within binomial CIs.
     4. *Stream hygiene:* `"init"`, `"search_add"` (at $t=1$ pre-search), `"search_coopt"`, and `"entry"` streams have zero cross-contamination.

2. **Task `T-3` (`builder-s2` → `rev-math` + `rev-qa`):**
   - **Owned files:** `R/ext_debt.R` and `tests/test_s2.R` ONLY.
   - **Scope:** Search debt credit line (`D-4`): paid architectural tries continue while $R_j > -D$, baseline $D = 3$, sensitivity $D \in \{1, 3, 5\}$, automatic repayment via $R_j \leftarrow R_j + q_j(t)$, exit rule $z_j \ge 3$ unchanged (exiting firms leave debt unpaid), plus helper diagnostics tracking debt usage / rescued firms (firms dipping to $R_j < 0$ that subsequently survive/recover).
   - **Mandatory QA Gate Checks:**
     1. *Nesting:* $D = 0$ with `S2` hooks loaded is bit-for-bit `identical()` to `S0` across identical `world_seed`s.
     2. *Period invariants (every firm & period):* $R_j \ge -D$ always (`min_resources >= -D`), and paid tries in period $t \le R_j(t_{\text{start}}) + D$.
     3. *Unit tests:* Indebted firm with 3 consecutive zero-sales periods ($z_j = 3$) exits permanently; firm starting period at $R_j = -D$ that sells 1 unit ($q_j = 1 \implies R_j = -D + 1$) executes at most 1 paid architectural try.

3. **Task `T-4` (`builder-s3` → `rev-math` + `rev-qa`):**
   - **Owned files:** `R/ext_coopt.R` and `tests/test_s3.R` ONLY.
   - **Scope:** Component co-option / bricolage (`D-5`, `D-6`) + configurable Exp 2 entrant rule (`D-7`: `inherit_propensity = FALSE` / `"redraw"` default vs `TRUE` / `"inherit"`). Baseline $\theta = 1/F$, sensitivity $\theta = 1/(2F)$, firm-level $p_{c,j} \sim U(0,1)$, drawing exclusively on `"search_coopt"`.
   - **Mandatory QA Gate Checks:**
     1. *Dual Nesting:* (a) Fixed $p_{c,j} = 0$ with `S3` hooks loaded is bit-for-bit `identical()` to `S0`; AND (b) full `S3` enabled ($p_{c,j} \sim U(0,1)$, $\theta = 1/F$) under flat tastes ($\beta^{\text{mode}} = 1/F$) is **bit-for-bit `identical()` to `S0`** (both `period_metrics`, `consumers`, `firms_summary` trajectories excluding `p_c` column, and `"init"` / `"choice_noise"` / `"search_add"` / `"entry"` stream snapshots, with `coopt_tries == 0` always!).
     2. *Unit tests:* Hand-built $A_j$ and $\bar{\beta}_j$ identify exact redundant set $\mathcal{C}_j$; accepted co-option increases $P_g$ by 1, changes **only** $w_{f^*}$, resets row $f^*$'s lazy table copy-on-write, and lowers $M_j$; rejected co-option leaves $(A_j, x_j, w_j, \text{tables})$ unchanged while costing 1 resource.
     3. *Calibration:* Empirical co-option acceptance rate across $10^4+$ draws matches $1 - w_{f^*}^{\text{old}}$ across binned $w_{f^*}^{\text{old}} \in (0, 1)$.
     4. *Crowding-out diagnostic:* Co-option share of paid tries (`coopt_tries / paid_tries`) is `0%` under $1/F$, spikes after Exp 2 demand transitions, and tracks total architectural additions (`add_accepted`) vs `S0`.

---

### Stage 3 — Task `T-5`: `targets` Pipeline Integration & Factorial Execution
*(Pre-condition: `T-2`, `T-3`, and `T-4` all have independent `Rev-Math` + `Rev-QA` `PASS`.)*

- **Builder (`builder-pipe` → `rev-math` + `rev-qa`):**
  - **Owned files:** `_targets.R` and new pipeline helper files `R/pipe_*.R` (replace legacy investor `_targets.R` cleanly; **CRITICAL:** never call `tar_source("R")` blindly — always list `R/core_*.R`, `R/ext_*.R`, and `R/pipe_*.R` explicitly!).
  - **Required Pipeline Targets (`crew` parallel workers):**
    1. Automated verification gate target (`tar_tests`) running G0 + S1 + S2 + S3 checks.
    2. Full $2 \times 2 \times 2$ factorial (`D-8`, 8 cells `000`, `100`, `010`, `001`, `110`, `101`, `011`, `111` via `merge_hooks(...)`) sharing identical `world_seed` vectors across all 8 cells:
       - **Exp 1:** 8 cells $\times$ 5 demand regimes (`1/F`, `0.5`, `0.7`, `1.0`, `D-1` `U(1/F,1)`), $T = 30$.
       - **Exp 2:** 8 cells $\times$ 3 transition schedules (`30-60-90`, `15-60-105`, `45-60-75`), $T = 120$, logging `M-4` Incumbent Renewal & Strategy Survival $\bar{p}_c(t)$, with configurable `D-7` (`inherit_propensity` / `entrant_propensity_mode`, plus an optional comparison target comparing `"redraw"` vs `"inherit"` to help the author lock `D-7`!).
    3. One-at-a-time sensitivity grids paired against `S0` on identical `world_seed`s: $\Delta \in \{0.05, 0.1, 0.2\}$, $D \in \{1, 3, 5\}$, $\theta \in \{1/F, 1/(2F)\}$.
    4. Modular non-blocking branch for `M-3` Fixed-$I$ replays (`run_m3_replays()`).
    5. **Strict Paired-Difference & Contrast Aggregation:** Match `(cell - S0)` **strictly by `(world_seed, regime/schedule, t)`** before computing means, SEs, and 95% CIs (`mean(diff) +/- qt(0.975, df = N-1) * sd(diff)/sqrt(N)`), plus factorial main effects and 2-way / 3-way interaction contrasts computed per `world_seed` first.
    6. Clean `RUN_MODE` switch (e.g. `Sys.getenv("CO_EVO_RUN_MODE", "dev")`: `"dev"` with `N_REPS = 200` for fast end-to-end verification; `"prod"` with `N_REPS = 2000+` for publication runs).
  - **Mandatory Gate Checks:** `Rev-Math` verifies world-paired contrast formulas & zero cross-stream contamination across all 8 cells; `Rev-QA` executes `targets::tar_make()` in `"dev"` mode, verifies `targets::tar_outdated()` returns `character(0)`, confirms zero unexpected `NA`/`NaN` anomalies, and benchmarks `"prod"` runtime/memory scaling.

---

### Stage 4 — Task `T-6`: Quarto Report & Author Handoff
*(Pre-condition: `T-5` has independent `Rev-Math` + `Rev-QA` `PASS`.)*

- **Builder (`builder-report` → `rev-math` + `rev-qa`):**
  - **Owned files:** `report.qmd` (and rendered `report.html`) + `results/agent_handoff.md`.
  - **Rule:** Pull 100% of simulation outputs via `targets::tar_read(...)` — zero ad-hoc simulations inside `.qmd` chunks!
  - **Required Sections in `report.qmd`:**
    1. *Verification Summary Table:* Gate G0, CRN stream isolation, dual nesting, and `S1`/`S2`/`S3` calibration metrics.
    2. *Baseline 5-Regime Results & Selection-Efficiency Audit (`M-1`, `M-2`):* F&R Fig. 3–5 curves + `D-1` 5th curve; Killed-Superior Rate, Best-Ever Killed Rate, Active Gap, and Historical Regret.
    3. *Individual Extension Diagnostics:* `S1` survival vs selection accuracy & $\Delta$ sensitivity; `S2` rescued-firms survival & $D$ dose–response; `S3` "Price of Bricolage" (Exp 2 incumbent renewal vs modularity drop, surviving $\bar{p}_c(t)$, crowding-out diagnostic, and `D-7` `"redraw"` vs `"inherit"` comparison).
    4. *Master $2 \times 2 \times 2$ Factorial Synthesis:* 8-cell paired-difference summary table (with 95% CIs), main-effect & 2-way/3-way interaction forest plot, **2D Efficiency–Modularity Frontier Map** (`000`..`111`), and `M-3` Fixed-$I$ exploratory path-dependence diagnostic summary.
  - **Author Handoff (`results/agent_handoff.md`):** Candidate `R-` rows (with exact sample sizes, paired differences, and 95% CIs), runtime numbers (`dev` vs projected/actual `prod`), any edge cases/anomalies, and empirical recommendations for locking `D-7` and `M-3` in `khawarzm/locked_record.md`.
  - **Mandatory Gate Checks:** `Rev-QA` runs `quarto render report.qmd` with zero errors/warnings and verifies every figure/table reads from `_targets`; `Rev-Math` cross-checks prose claims, signs, and axis labels against raw `tar_read(...)` tables.

---

## 5. Quick-Start Prompt for the Next `/swarm` Session

Copy-paste to start the next swarm cleanly:

> `/swarm Read docs/swarm_handover_post_g0.md, docs/model_and_experiment_spec.md, and khawarzm/locked_record.md first. Gate G0 (T-1) is already complete and verified in R/core_*.R and tests/test_g0.R. Resume at Stage 2 by launching builder-s1 (T-2), builder-s2 (T-3), and builder-s3 (T-4) in parallel, then proceed through T-5 (_targets.R) and T-6 (report.qmd + results/agent_handoff.md) under the same strict Rev-Math + Rev-QA Hard Gate Policy and model assignments documented in docs/swarm_handover_post_g0.md.`
