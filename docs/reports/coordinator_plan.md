# Coordinator Master Plan: Experiment 1 Continuous Tastes & Investor Extension

> **STRICT GLOBAL RULE FOR ALL AGENTS:**
> **DO NOT RUN OR EXECUTE ANY CODE.** Do NOT invoke `R`, `Rscript`, `targets::tar_make()`, `Rcpp::sourceCpp()`, `g++`, `clang++`, `make`, or any shell command that compiles, runs, or tests code. All implementation, verification, and review must be performed strictly via static file reading, writing, editing, and mathematical/code-level auditing.

---

## 1. Objective & Scope

We are extending the existing `{targets}` + `{crew}` + `{Rcpp}` replication pipeline (documented in [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md)) to implement the **Experiment 1 extension** specified in [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md): *"Who shapes the product: customers or investors?"*

### What Stays vs. What Changes
1. **Keep ONLY Experiment 1 (extended); drop Experiment 2 from the active pipeline:**
   - Remove Experiment 2 targets (`exp2_schedules`, `exp2_grid`, `exp2_raw`, `exp2_sum`, `fig6`, `fig7`) and Experiment 2 helpers (`make_schedule`, `build_exp2_schedules`, `build_exp2_grid`, `run_exp2_chunk`, `summarize_exp2`, `plot_fig6`, `plot_fig7`, and entry/imitation `imitate_firm`).
   - There are fixed $J = F = 7$ initial firms and **no firm entry**.
2. **Preserve Pipeline Architecture & Safety Conventions (from `docs/targets_rcpp_pipeline.md`):**
   - Never touch [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/co_evolution_replication.R), [dtag047.pdf](file:///home/bmh/Research/co_evolution/dtag047.pdf), [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md), or [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md).
   - Never call `tar_source("R")` in [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R); keep explicit `tar_source(c("R/tar_sim_engine.R", "R/tar_simulation.R", "R/tar_plotting.R"))`.
   - Preserve the two-stage race-free `{Rcpp}` compile-once-on-`main` / memoized-read-only-load-on-worker pattern in [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R) (`compile_sim_engine()` -> `_targets/user/rcpp_cache`, `load_sim_engine()`).
   - Preserve strict R RNG hygiene inside [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp): invoke **exclusively** R's single-threaded C RNG API (`R::unif_rand()`, `R::rbinom()`), never `<random>` (`std::mt19937`), `rand()`, or OpenMP.

---

## 2. File Ownership Boundaries (Zero Collisions)

| Agent | Model | Owned Files (Read/Write) | Must NOT Edit |
|---|---|---|---|
| **Coordinator** | Carbon (Medium) | `docs/reports/coordinator_plan.md` | All `.cpp`, `.R`, and agent reports |
| **`rcpp-author`** | Neon (Medium) | `src/sim_engine.cpp`, `docs/reports/rcpp_author_report.md` | `_targets.R`, `R/*.R`, other reports |
| **`rcpp-reviewer`** | Neon (Medium) | `docs/reports/rcpp_review_report.md` | `src/sim_engine.cpp`, `_targets.R`, `R/*.R` |
| **`r-author`** | Neon (Medium) | `_targets.R`, `R/tar_sim_engine.R`, `R/tar_simulation.R`, `R/tar_plotting.R`, `docs/reports/r_author_report.md` | `src/sim_engine.cpp`, `co_evolution_replication.R`, other reports |
| **`r-reviewer`** | Neon (Medium) | `docs/reports/r_review_report.md` | `_targets.R`, `R/*.R`, `src/sim_engine.cpp` |
| **`scribe`** | Neon (Medium) | `docs/exp1_extension_pipeline.md` | All `.cpp`, `.R`, and `docs/targets_rcpp_pipeline.md` |

---

## 3. Exact Mathematical Specification (from `docs/extension.md`)

### 3.1 Dual-Block Product Architecture (`2 * F_chars = 14` Features)
- Let `F_chars = 7` (`F_total = 2 * F_chars = 14`).
  - **Customer block:** rows `0 .. F_chars - 1` (`0..6`), feature performances $w_{j,f} \in [0, 1]$.
  - **Investor block:** rows `F_chars .. 2 * F_chars - 1` (`7..13`), feature performances $v_{j,g} \in [0, 1]$.
  - Combined performance vector `u` of length `14` (`u[0..6] = w`, `u[7..13] = v`).
- Each firm $j \in \{0, \dots, F_{\text{chars}} - 1\}$ ($J = 7$ firms) maintains:
  - `N`: integer component count (starts at `1`).
  - `x`: binary bitstring `std::vector<uint8_t>` of length `N` (initial bit drawn from `{0, 1}`).
  - `poly_idx`: `std::vector<std::vector<int>>` of size `14` (starts with `{0}` for all `14` rows, i.e., component 0 touches all 14 features).
  - `pleio_cust`: `std::vector<int>` of length `N` (starts at `{7}`; counts rows in `0..6` touched by component `n`).
  - `pleio_inv`: `std::vector<int>` of length `N` (starts at `{7}`; counts rows in `7..13` touched by component `n`).
  - `tables`: `14` independent NK hash maps (`std::unordered_map<std::string, double>`), seeded at $t = 0$ with the world's initial `u0` values for the initial 1-bit key.
  - `cash`: `double` (starts at `0.0`; **must be `double`, not `int`**, because $p \sim U(0, 2)$ is continuous).
  - `no_income_streak`: `int` (starts at `0`; increments when period income $Y_j \le 10^{-12}$, resets to `0` when $Y_j > 10^{-12}$; firm exits `alive = false` when `no_income_streak >= 3`).
  - `last_omega`: `std::vector<double>` of length `14` (revenue-weighted target preference vector $\omega_j$).
  - `attempts_cur`: `int` (cumulative Gear 2 attempts since last Gear 2 success; persists across periods and across Gear 1 successes; resets to `0` only on Gear 2 success).
  - Early-fate tracking:
    - `is_early_loser`: `bool` (set at $t = 1$: `true` iff period-1 customer unit sales $S_{j,1} == 0$).
    - `recent_cust_sales[3]`: rolling 3-period customer sales history (`S_{j, t-2}, S_{j, t-1}, S_{j, t}`) so at any snapshot $t \ge 3$ a surviving firm is classified as *alive without customers* iff `recent_cust_sales[0] + recent_cust_sales[1] + recent_cust_sales[2] == 0`, else *alive with customers*.

### 3.2 Agents & World Parameters (`[NEW 1]` & `[NEW 2]`)
Per world $w$:
- **Continuous taste focus & investor payment:**
  - $\beta_w \sim U(1/F_{\text{chars}}, 1)$
  - $\alpha_w \sim U(1/F_{\text{chars}}, 1)$
  - $p_w \sim U(0, 2)$
- **Customers ($I = 70$):**
  - Reservation thresholds $\underline{W}^i \sim U(0, 1)$.
  - Random favourite customer feature $f_i \in \{0, \dots, F_{\text{chars}} - 1\}$ drawn uniformly at random (or cyclic `i % F_chars` if `random_favourites == false` for diagnostic comparison).
  - Preference weights: $B_{i, f_i} = \beta_w$, and $B_{i, f \ne f_i} = (1 - \beta_w) / (F_{\text{chars}} - 1)$.
  - Score for firm $j$: $W_j^i = \sum_{f=0}^{6} B_{i,f} \, u_{j,f}$.
- **Investors ($K = 70$):**
  - Reservation thresholds $\underline{V}^k \sim U(0, 1)$.
  - Random favourite investor feature $g_k \in \{0, \dots, F_{\text{chars}} - 1\}$ drawn uniformly at random (or cyclic `k % F_chars` if `random_favourites == false`).
  - Preference weights: $A_{k, g_k} = \alpha_w$, and $A_{k, g \ne g_k} = (1 - \alpha_w) / (F_{\text{chars}} - 1)$.
  - Score for firm $j$: $V_j^k = \sum_{g=0}^{6} A_{k,g} \, u_{j, 7 + g}$.
  - Staggered entry cohort `inv_entry_period[k]` $\in \{1, 2, 3\}$ (used when `commitment_periods == 3`).

### 3.3 The Four Batches & Payment Rules
| Batch | `batch_mode` | Customer pays (`cust_pay`) | Active Investors? (`has_investors`) | Investor pays (`inv_pay`) | Commitment (`commitment_periods`) | Worlds |
|---|---|---|---|---|---|---|
| **A. Original** `[NEW 1]` | `"A"` | `1.0` | `false` | `0.0` | none | `10,000` (`world_id` 1..10,000) |
| **B. Self-funded** | `"B"` | `1.0 + p` | `false` | `0.0` | none | `10,000` (`world_id` 1..10,000) |
| **C. Investors** `[NEW 2]` | `"C"` | `1.0` | `true` | `p` | `3` periods (staggered 1, 2, 3) | `30,000` (`world_id` 1..30,000) |
| **D. Impatient investors** | `"D"` | `1.0` | `true` | `p` | `1` period (all active at $t=1$) | `10,000` (`world_id` 1..10,000) |

- **Common Random Numbers (Shared Starting Worlds):** Worlds `1..10,000` are generated **once** in `world_init_chunks` (chunks `1..10` of 1,000 worlds each) and shared identically across Batches A, B, C, and D. Chunks `11..30` (`world_id` `10,001..30,000`) are generated by the same function and used by Batch C.

### 3.4 Period-by-Period Sequence ($t = 1, \dots, 120$)
At the start of period $t$, collect currently `alive` firms. (If none are alive, skip market/innovation steps and record extinction state at any remaining `record_periods`: `n_firms = 0.0`, `total_sales = 0`, `total_backers = 0`, `loser_dead = n_early_losers`, `winner_dead = n_early_winners`, and per-survivor / Gear-2 averages = `NA_REAL`.)

1. **Step 1 — Investors choose (only when `has_investors == true`, i.e., Batches C and D):**
   - Activation period for investor $k$: `act_t = (commitment_periods >= 3) ? inv_entry_period[k] : 1`.
   - If `t < act_t`: investor $k$ is not active yet.
   - Else if `lock_remaining[k] > 0` and (`!reset_lock_on_exit` or `firms[backed_firm[k]].alive`):
     - Investor $k$ stays committed to `j = backed_firm[k]`; decrement `lock_remaining[k] -= 1`.
     - If `firms[j].alive`, tally `backers[j] += 1` and accumulate `alpha_sum[j, 0..6] += A[k, 0..6]`.
   - Else (uncommitted, or lock expired, or backed firm exited when `reset_lock_on_exit == true`):
     - Evaluate $V_j^k$ across all `alive` firms; choose best firm $j^*$ using `1e-5` relative-tolerance reservoir-sampling random tie-breaking (matching base R `max.col(..., ties.method = "random")`).
     - If $V_{j^*}^k \ge \underline{V}^k$: set `backed_firm[k] = j*`, set `lock_remaining[k] = std::max(0, commitment_periods - 1)`, tally `backers[j*] += 1`, and accumulate `alpha_sum[j*, 0..6] += A[k, 0..6]`.
     - Else: set `backed_firm[k] = -1`, `lock_remaining[k] = 0`.
2. **Step 2 — Customers choose:**
   - Every customer $i \in \{0..69\}$ evaluates $W_j^i$ across all `alive` firms, picks $j^*$ with `1e-5` relative-tolerance random tie-breaking, and buys 1 unit iff $W_{j^*}^i \ge \underline{W}^i$ (incrementing `sales[j*] += 1` and accumulating `beta_sum[j*, 0..6] += B[i, 0..6]`).
   - At $t = 1$, record `firm.is_early_loser = (sales[j] == 0)` for each of the $J = 7$ firms.
   - Update `firm.recent_cust_sales` ring buffer with `sales[j]`.
3. **Step 3 — Money arrives & Steering vector $\omega_j$ updates:**
   - For each active firm $j$:
     - $R^{\text{cust}}_j = \text{cust\_pay} \times S_j$, $R^{\text{inv}}_j = \text{inv\_pay} \times B_j$, $Y_j = R^{\text{cust}}_j + R^{\text{inv}}_j$.
     - `firm.cash += Y_j`.
     - If $Y_j > 10^{-12}$:
       - `firm.no_income_streak = 0`.
       - Update `firm.last_omega`:
         - For $f \in 0..6$: `last_omega[f] = (cust_pay * beta_sum[j, f]) / Y_j`
         - For $g \in 0..6$: `last_omega[7 + g] = (inv_pay * alpha_sum[j, g]) / Y_j`
4. **Step 4 — Bankruptcy (3 consecutive periods without income):**
   - For each active firm $j$ with $Y_j \le 10^{-12}$:
     - `firm.no_income_streak += 1`
     - If `firm.no_income_streak >= 3`: `firm.alive = false` (and `last_omega` is left unchanged if still alive).
5. **Pre-Innovation State Snapshot (if $t \in \text{record\_periods}$):**
   - Across surviving firms (`firm.alive == true`), record `n_firms`, `total_sales`, `total_backers`, unweighted means (`mod_cust`, `mod_inv`, `mod_whole`, `cash`, `components`), sales-weighted means (`mod_cust_sw`, `mod_whole_sw`, `cash_sw`, `components_sw` weighted by $S_{j,t}$ across surviving firms; `NA_REAL` if surviving customer sales sum to 0), and early-loser / early-winner fate counts (`loser_dead`, `loser_alive_no_cust`, `loser_alive_with_cust`, `winner_dead`, `winner_alive_no_cust`, `winner_alive_with_cust`).
   - Note: `total_sales` and `total_backers` (and sales weights) sum over **surviving** firms at the end of Step 4 (note any firm dying at Step 4 had $Y_j = 0 \implies S_j = 0$, so active vs surviving sales are identical anyway; for backers when $p = 0$, sum over surviving firms for consistency).
6. **Steps 5–7 — Target selection, Free search (Gear 1), and Paid search (Gear 2):**
   - For each surviving firm $j$:
     - **Step 5 (Target):** Pick $f^* \in \{0..13\}$ maximizing `last_omega[r]` (random uniform tie-breaking within `1e-12` absolute tolerance).
     - **Step 6 (Gear 1 — Free component search):** Greedy 1-bit flip over `n in poly_idx[f*]`, strictly improving `u[f*]`. If an improvement is found, commit winning flip, re-evaluate all 14 rows (`eval_all_perf`), and stop for this period (leaving `attempts_cur` untouched).
     - **Step 7 (Gear 2 — Paid architectural search):** Otherwise compute `old_score = sum_{r=0..13} last_omega[r] * u[r]`. Track `tries_this_period = 0`. Loop `while (firm.cash >= 1.0 - 1e-12)`:
       - `firm.cash = std::max(0.0, firm.cash - 1.0);`
       - `firm.attempts_cur += 1; tries_this_period += 1;`
       - Draw 14 independent $\text{Bernoulli}(0.5)$ flags via `R::rbinom(1.0, 0.5)`, then force `new_col[f*] = 1`.
       - Redraw `u_new[r] = R::unif_rand()` for affected rows (`new_col[r] == 1`), keeping `u_new[r] = firm.u[r]` for unaffected rows.
       - Compute `new_score = sum_{r=0..13} last_omega[r] * u_new[r]`.
       - If `new_score > old_score`:
         - Draw `new_bit` $\in \{0, 1\}$, append component `N`, increment `N`, push `pleio_cust` (count of affected rows in `0..6`) and `pleio_inv` (count of affected rows in `7..13`), append `new_comp_idx` to `poly_idx[r]` and reset `tables[r]` (seeded with `key_r -> u_new[r]`) for affected rows `r`, set `firm.u = u_new`.
         - Compute event metrics:
           - `uncensored_tries = firm.attempts_cur` (then reset `firm.attempts_cur = 0`),
           - `censored_tries = tries_this_period`,
           - `p_cust = pleio_cust.back()`, `p_whole = pleio_cust.back() + pleio_inv.back()`,
           - `spill = (f* < F_chars) ? pleio_inv.back() : pleio_cust.back()`.
         - Accumulate these 5 event metrics into the current recording window `(t_prev, t_next]`.
         - Break out of Gear 2 loop.
   - If $t \in \text{record\_periods}$, flush the window accumulators (`n_arch_success`, `tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, `spillover`) into the output row for `(world, t)` and reset window accumulators for the next interval.

---

## 4. Locked C++ <-> R Interface Contract (`src/sim_engine.cpp`)

### Export 1: `generate_worlds_cpp`
```cpp
// [[Rcpp::export]]
Rcpp::List generate_worlds_cpp(
    int n_worlds,
    int world_start = 1,
    int F_chars = 7,
    int I_cons = 70,
    int K_inv = 70,
    bool random_favourites = true,
    std::string cohort_mode = "balanced_random"
);
```
Returns a named `Rcpp::List` with elements:
`world_id` (`IntegerVector`), `beta` (`NumericVector`), `alpha` (`NumericVector`), `p` (`NumericVector`), `cust_thresh` (`NumericMatrix` `I_cons x n_worlds`), `cust_fav` (`IntegerMatrix` `I_cons x n_worlds`, 0-based `0..F_chars-1`), `inv_thresh` (`NumericMatrix` `K_inv x n_worlds`), `inv_fav` (`IntegerMatrix` `K_inv x n_worlds`, 0-based `0..F_chars-1`), `inv_entry_period` (`IntegerMatrix` `K_inv x n_worlds`, 1-based `1..3`), `firm_x0` (`IntegerMatrix` `F_chars x n_worlds`, `0/1`), `firm_u0` (`NumericVector` length `2 * F_chars * F_chars * n_worlds`, indexed as `((w * F_chars + j) * (2 * F_chars) + r)` and documented clearly), plus integer scalars `n_worlds`, `F_chars`, `I_cons`, `K_inv`.

### Export 2: `run_batch_ext_cpp`
```cpp
// [[Rcpp::export]]
Rcpp::DataFrame run_batch_ext_cpp(
    Rcpp::List worlds,
    std::string batch_mode,
    int T_periods = 120,
    Rcpp::IntegerVector record_periods = Rcpp::IntegerVector::create(15, 30, 60, 120),
    int commitment_periods = 3,
    bool reset_lock_on_exit = true,
    std::string prior_omega_mode = "pay_weighted",
    Rcpp::Nullable<Rcpp::NumericVector> override_beta = R_NilValue,
    Rcpp::Nullable<Rcpp::NumericVector> override_alpha = R_NilValue,
    Rcpp::Nullable<Rcpp::NumericVector> override_p = R_NilValue
);
```
- Note on `Rcpp::DataFrame::create(...)`: Rcpp's `DataFrame::create()` macro supports at most **20 named arguments**! Because we return **30 columns**, `rcpp-author` **MUST construct the DataFrame from an `Rcpp::List cols(30)`** with explicit `CharacterVector col_names(30)`, setting `cols.attr("names") = col_names`, `cols.attr("class") = "data.frame"`, and `cols.attr("row.names") = Rcpp::IntegerVector::create(NA_INTEGER, -static_cast<int>(total_rows))`! (Do NOT pass 30 arguments to `Rcpp::DataFrame::create()`, which fails to compile in Rcpp!)
- **Exact 30 columns (names & types in order):**
  1. `world_id` (`IntegerVector`)
  2. `t` (`IntegerVector`)
  3. `beta` (`NumericVector`)
  4. `alpha` (`NumericVector`)
  5. `p` (`NumericVector`)
  6. `n_firms` (`NumericVector`)
  7. `total_sales` (`IntegerVector`)
  8. `total_backers` (`IntegerVector`)
  9. `mod_cust` (`NumericVector`)
  10. `mod_inv` (`NumericVector`)
  11. `mod_whole` (`NumericVector`)
  12. `cash` (`NumericVector`)
  13. `components` (`NumericVector`)
  14. `mod_cust_sw` (`NumericVector`)
  15. `mod_whole_sw` (`NumericVector`)
  16. `cash_sw` (`NumericVector`)
  17. `components_sw` (`NumericVector`)
  18. `n_arch_success` (`IntegerVector`)
  19. `tries_uncensored` (`NumericVector`)
  20. `tries_within_period` (`NumericVector`)
  21. `new_pleio_cust` (`NumericVector`)
  22. `new_pleio_whole` (`NumericVector`)
  23. `spillover` (`NumericVector`)
  24. `n_early_losers` (`IntegerVector`)
  25. `loser_dead` (`IntegerVector`)
  26. `loser_alive_no_cust` (`IntegerVector`)
  27. `loser_alive_with_cust` (`IntegerVector`)
  28. `winner_dead` (`IntegerVector`)
  29. `winner_alive_no_cust` (`IntegerVector`)
  30. `winner_alive_with_cust` (`IntegerVector`)

---

## 5. `{targets}` DAG, Edge-Case User Inputs, Validation Targets, & Figures 1–10 (`R/` & `_targets.R`)

### 5.1 User-Input Parameter Targets in `_targets.R` (`deployment = "main"`)
Expose all model dimensions and edge-case policies cleanly as top-level user-input targets:
- `f_chars` (`7L`), `n_cons` (`10L * f_chars`), `n_inv` (`10L * f_chars`), `t_periods` (`120L`), `record_periods` (`c(15L, 30L, 60L, 120L)`)
- `chunk_size` (`1000L`), `n_worlds_abd` (`10000L` -> 10 chunks), `n_worlds_c` (`30000L` -> 30 chunks)
- `ext_config`: named list of edge-case user inputs:
  - `random_favourites = TRUE`
  - `cohort_mode = "balanced_random"` (`24/23/23` random assignment vs `"cyclic"`)
  - `commitment_c = 3L`, `commitment_d = 1L`
  - `reset_lock_on_exit = TRUE` (free committed investors when backed firm dies)
  - `prior_omega_mode = "pay_weighted"` ($\frac{\text{cust\_pay}}{7(\text{cust\_pay}+\text{inv\_pay})}$ on customer block, $\frac{\text{inv\_pay}}{7(\text{cust\_pay}+\text{inv\_pay})}$ on investor block; fallback `"uniform_active"`)
  - `n_bins_1d = 20L`, `n_bins_p_bands = 4L`, `n_bins_2d = 10L`, `map_p_window = c(0.8, 1.2)` (analysis binning/band defaults for §7)

### 5.2 Shared Starting-World Generation & Batch Targets
1. `world_grid`: 30-row tibble (`chunk_id = 1:30`, `world_start`, `n_worlds = 1000L`).
2. `worlds_init`: `pattern = map(world_grid)` (`deployment = "worker"`), calling `generate_world_chunk(sim_engine_spec, world_grid, f_chars, n_cons, n_inv, ext_config)` with `format = "qs"` or default RDS (`storage = "worker"`, `retrieval = "worker"` — stick to default RDS so no unverified `qs` package dependency is required!).
   - *Important `{targets}` branching note:* For Batches A, B, and D (10 chunks = `1..10`) vs Batch C (30 chunks = `1..30`), split starting worlds cleanly into `worlds_shared_grid` (10 chunks: `1..10,000`) -> `worlds_shared` (`map(worlds_shared_grid)`) and `worlds_extra_c_grid` (20 chunks: `10,001..30,000`) -> `worlds_extra_c` (`map(worlds_extra_c_grid)`), so:
     - `batch_a_raw` maps directly over `worlds_shared` (`pattern = map(worlds_shared)`),
     - `batch_b_raw` maps directly over `worlds_shared` (`pattern = map(worlds_shared)`),
     - `batch_d_raw` maps directly over `worlds_shared` (`pattern = map(worlds_shared)`),
     - `batch_c_shared_raw` maps over `worlds_shared` and `batch_c_extra_raw` maps over `worlds_extra_c`, combined into `batch_c_raw` (`dplyr::bind_rows(batch_c_shared_raw, batch_c_extra_raw)`).
   - That guarantees **zero list-slicing headaches** in `{targets}` dynamic branching and 100% shared starting worlds across A, B, C (first 10k), and D!

### 5.3 Three Pre-Run Validation Targets (`docs/extension.md` §7)
- `val_test1` (Batch A at discrete $\beta \in \{1/7, 0.5, 0.7, 1.0\}$ at $t = 30$, using `worlds_shared` chunks or first chunk(s), reporting mean & 95% CI of `n_firms` and `mod_cust` both under `random_favourites = TRUE` and deterministic favourites for transparent comparison against both `extension.md` §7 and paper Fig 3).
- `val_test2` (Batch C with `override_p = 0.0` vs Batch A on the same starting worlds, checking distributional equivalence of `n_firms`, `mod_cust`, `cash`, `components` across $t \in \{15, 30, 60, 120\}$).
- `val_test3` (Batch D with `override_p = 1.0`, checking symmetry between $\beta$-binned and $\alpha$-binned curves for `n_firms`, `mod_whole`, and `mod_cust` vs `mod_inv`).
- `validation_summary`: compact diagnostic summary tibble combining Tests 1, 2, and 3.

### 5.4 Analysis Aggregations & Figures 1–10 (`R/tar_simulation.R` & `R/tar_plotting.R`)
Following `docs/extension.md` §6–§7 (*one world = one observation; average within bands with 95% CIs; include sales-weighted checks*):
- **Part I — Continuous Paper (Batch A):**
  - `fig1`: Firms alive vs $\beta$ across $t \in \{15, 30, 60, 120\}$ (with 95% CI ribbons and `val_test1` discrete-$\beta$ dots at $t = 30$).
  - `fig2`: Customer-block modularity (`mod_cust`, plus sales-weighted `mod_cust_sw` comparison/panel) vs $\beta$ across $t \in \{15, 30, 60, 120\}$, marking each curve's empirical peak $\beta^*$.
  - `fig3`: Mechanism 4-panel patchwork (`cash`, `components`, `tries_uncensored`, `new_pleio_cust`) vs $\beta$ across $t \in \{15, 30, 60, 120\}$.
- **Part II — Investors (Batches B, C, D):**
  - `fig4`: Two tastes side-by-side in Batch C ($t = 120$, or faceted/configurable snapshot): outcome vs $\beta$ (left) and vs $\alpha$ (right) across bands of $p$ (both `n_firms` and `mod_whole`).
  - `fig5`: **The Contest (main figure)** in Batch C: $p$ on x-axis, plotting $\text{Strength}_\beta(p) = \operatorname{sd}_\beta(\mathbb{E}[Y \mid \beta, p])$ vs $\text{Strength}_\alpha(p) = \operatorname{sd}_\alpha(\mathbb{E}[Y \mid \alpha, p])$ (with bootstrap/analytic 95% bands and bias-corrected/binned SD) for `n_firms` and `mod_whole` (plus sales-weighted `mod_whole_sw`).
  - `fig6`: **The Map** in Batch C: 2D binned heatmap of $\beta \times \alpha$ for $p \in [0.8, 1.2]$ colored by `n_firms` and `mod_whole`.
  - `fig7`: **More money or different money?** `n_firms` (and `mod_cust`) vs $p$ comparing Batches A, B, and C (note Batch A uses the shared worlds' $p_w$ on the x-axis as its counterfactual pairing baseline, giving a direct world-matched comparison!).
  - `fig8`: **Can losers be saved?** Stacked bars of period-1 early losers' 3 fates (*dead*, *alive without customers*, *alive with customers*) across Batches A, B, and C, alongside period-1 early winners' survival rate.
  - `fig9`: **Does the product split in two?** `spillover` vs $p$ in Batch C with horizontal dashed line at `3.5`.
  - `fig10`: **Patience:** Contest plot (`Strength_beta(p)` vs `Strength_alpha(p)`) comparing Batch C (3-period commitment) and Batch D (1-period commitment).

---

## 6. Edge Cases Documented for All Reports

Every agent report (and the Scribe's final documentation) must explicitly note how these 6 user-configurable edge cases are handled:
1. **70-investor staggered cohort split & mid-lock firm exit:** `24 / 23 / 23` randomly permuted per world (`cohort_mode = "balanced_random"`), freeing locked investors if their backed firm goes bankrupt (`reset_lock_on_exit = TRUE`); Batch D activates all 70 at $t=1$.
2. **Initial & zero-income steering prior $\omega_j$:** Revenue-rate prior (`prior_omega_mode = "pay_weighted"`) putting $\frac{\text{cust\_pay}}{7(\text{cust\_pay}+\text{inv\_pay})}$ on customer traits and $\frac{\text{inv\_pay}}{7(\text{cust\_pay}+\text{inv\_pay})}$ on investor traits, guaranteeing exact Test 2 ($p=0 \implies$ zero investor weight) and Test 3 ($p=1 \implies 1/14$ symmetry), with persistence across zero-income periods.
3. **Investor reservation thresholds:** Independent $\underline{V}^k \sim U(0, 1)$ per investor; unmet thresholds leave the investor uncommitted (`lock_remaining = 0`) to retry next period.
4. **Common Random Numbers across unequal batch sizes:** First 10,000 starting worlds (`worlds_shared`) shared identically across A, B, C, and D; additional 20,000 worlds (`worlds_extra_c`) extend C to 30,000.
5. **Snapshot vs. window event metrics & censoring:** State metrics recorded pre-innovation at $t \in \{15, 30, 60, 120\}$ (with `n_firms = 0` on total extinction rather than `NA` to prevent world-level survivor bias); Gear 2 event metrics aggregated over intervals `(0, 15]`, `(15, 30]`, `(30, 60]`, `(60, 120]`, recording both cumulative uncensored `tries_uncensored` and within-period `tries_within_period`.
6. **Test 1 benchmark values (`extension.md` §7 vs. paper Fig 3):** `extension.md` cites `~1.0, 1.4, 2.3, 4.8` firms and `0.38, 0.39, 0.35, 0.25` modularity under `[NEW 1]` random favourites (Multinomial niche sizes), whereas paper Fig 3 has `~1.25, 2.25, 2.75, 4.4` and `0.325, 0.335, 0.315, 0.235` under deterministic 10-per-feature favourites; `val_test1` supports checking both.
