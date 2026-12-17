# Rcpp/C++17 Author Report: Extended Experiment 1 Simulation Engine

- **Author:** `rcpp-author`
- **Target Source:** [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp)
- **Authoritative Spec:** [docs/reports/coordinator_plan.md](file:///home/bmh/Research/co_evolution/docs/reports/coordinator_plan.md) (§3, §4, §6) & [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md)
- **Execution Constraint:** Static authoring and code-level audit only (no compilation or runtime execution performed).

---

## 1. Overview of Changes in `src/sim_engine.cpp`

The previous Experiment 1 + Experiment 2 engine (`run_simulation_cpp`, `run_simulation_batch_cpp`, `imitate_firm`) has been replaced with the **Experiment 1 Continuous Tastes & Investor Extension** C++17 engine. There is no firm entry or imitation; every world runs with fixed $J = F_{\text{chars}} = 7$ firms over $T_{\text{periods}}$ (default `120`) periods under a dual-block $2 F_{\text{chars}} = 14$ feature architecture.

Two functions are exported via `// [[Rcpp::export]]`:
1. `generate_worlds_cpp(...)`: Generates `n_worlds` shared starting worlds for Common Random Numbers (CRN) across Batches A, B, C, and D.
2. `run_batch_ext_cpp(...)`: Executes Batches `"A"`, `"B"`, `"C"`, or `"D"` on a shared starting-worlds bundle and returns the locked 30-column `Rcpp::DataFrame`.

---

## 2. Core C++17 Data Structures

| Struct | Purpose & Key Fields |
|---|---|
| `Firm` | Dual-block firm state: `int N = 1`, `std::vector<std::uint8_t> x`, `std::vector<std::vector<int>> poly_idx` (size `2 * F_chars`), `std::vector<int> pleio_cust`, `std::vector<int> pleio_inv`, `std::vector<LookupTable> tables` (size `2 * F_chars`), `std::vector<double> u` (`0..F-1` customer `w`, `F..2F-1` investor `v`), `double cash = 0.0` (continuous), `int no_income_streak = 0`, `bool alive = true`, `std::vector<double> last_omega` (length `2 * F_chars`), `int attempts_cur = 0`, `bool is_early_loser = false`, `int recent_cust_sales[3] = {0, 0, 0}`. |
| `InnovateExtResult` | Per-firm return value from `innovate_firm_ext()`: `bool arch_success` plus the 5 Gear 2 event metrics (`tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, `spillover`, defaulting to `NA_REAL`). |
| `ExtOutputBuffers` | Raw pointer view (`int*` / `double*`) into all 30 pre-allocated Rcpp output vectors so each world writes directly at `row_offset + rec_idx` with zero intermediate allocations. |
| `WindowAccum` | Interval-window accumulator over `(t_prev, t]` for Gear 2 successes (`n_arch`, sums of the 5 Gear 2 event metrics), with `add()`, `flush_to()`, and `reset()`. |

---

## 3. Algorithms, Complexity, & Memory Decisions

1. **Direct Value-Owned NK Lookup Tables (`std::vector<LookupTable>`):**
   Because Experiment 2 entry/imitation (`imitate_firm`) is removed, firms never share NK lookup tables. Removing `std::shared_ptr` eliminates pointer indirection and atomic refcount overhead. On Gear 2 success, affected rows `r` reset their table cleanly via `firm.tables[r] = LookupTable(); firm.tables[r].emplace(key_buf, u_new[r]);`.
2. **Arbitrary-Length Bitstring Keys with SSO & Reused `key_buf`:**
   `LookupTable = std::unordered_map<std::string, double>` avoids 64-bit overflow when $N$ grows up to $1 + T = 121$ in $T = 120$ periods, leverages libstdc++/libc++ Small String Optimization (SSO) for short keys, and reuses a single `std::string key_buf` reserved to `1 + T_periods` across the entire batch to avoid per-lookup heap allocations on cache hits.
3. **World-Level Constant Preference Matrices & Column-Major Matrix Access:**
   Because $\beta_w$ and $\alpha_w$ are constant across all $T = 120$ periods of a world, `B_mat` (`I_cons x F_chars`) and `A_mat` (`K_inv x F_chars`, allocated only when `has_investors == true`) are built once per world instead of once per period. Shared-world `Rcpp::NumericMatrix` / `Rcpp::IntegerMatrix` inputs are stored column-major (`nrow = I_cons` or `K_inv`, `ncol = n_worlds`), so `&mat(0, w)` provides a contiguous pointer for world `w`.
4. **Fixed-Firm Direct Indexing (`J = F_chars`):**
   `sales`, `backers`, `beta_sum`, and `alpha_sum` are indexed directly by firm index `j in 0..F_chars-1`, while `alive_idx` and `surv_idx` track active/surviving subsets. All per-world and per-period scratch vectors (`top_r`, `new_col`, `affected`, `u_new`, `score_row`, `backed_firm`, `lock_remaining`) are allocated once outside the `n_worlds` loop and reused.
5. **Two-Pass `max.col(..., ties.method = "random")` Tie-Breaking:**
   `choose_best_firm_maxcol()` reproduces base R's `src/appl/maxcol.c` `1e-5` relative tolerance (`std::abs(val - row_max) <= 1e-5 * std::max(std::abs(row_max), std::abs(val))`) with reservoir sampling via `R::unif_rand()` for both investors (Step 1) and customers (Step 2).
6. **Two-Gear Innovation (`innovate_firm_ext`):**
   - **Step 5 (Target):** Picks $f^* \in \{0, \dots, 2F-1\}$ maximizing `last_omega[r]` with `1e-12` absolute tie tolerance and uniform tie-breaking.
   - **Step 6 (Gear 1):** Greedy 1-bit flip over `poly_idx[f*]`, strictly improving `u[f*]`. Commits winning flip, calls `eval_all_perf()` across all `2 * F_chars` rows, and returns without modifying `attempts_cur`.
   - **Step 7 (Gear 2):** Loops `while (firm.cash >= 1.0 - 1e-12)`, spending `1.0` (`std::max(0.0, firm.cash - 1.0)`), incrementing both `firm.attempts_cur` and `tries_this_period`, drawing `2 * F_chars` independent `R::rbinom(1.0, 0.5)` flags before forcing `new_col[f*] = 1`, redrawing `u_new[r] = R::unif_rand()` for affected rows, and accepting iff `new_score > old_score`. On acceptance, appends `new_bit`, `p_cust`, `p_inv`, resets `firm.attempts_cur = 0`, and returns all 5 event metrics (`spillover = (f* < F_chars) ? p_inv : p_cust`).
7. **Dual/Triple Modularity (`calc_mod_cust`, `calc_mod_inv`, `calc_mod_whole`):**
   - `mod_cust` (base `F_chars`) skips components with `pleio_cust[n] == 0`.
   - `mod_inv` (base `F_chars`) skips components with `pleio_inv[n] == 0`.
   - `mod_whole` (base `2 * F_chars`) averages over all `N` components (`pleio_cust[n] + pleio_inv[n] >= 1`).
   - `log_F` and `log_2F` are precomputed once per batch.
8. **30-Column `DataFrame` Construction via `Rcpp::List(30)`:**
   Because `Rcpp::DataFrame::create()` supports at most 20 arguments, `run_batch_ext_cpp()` builds an `Rcpp::List cols(30)` with explicit `Rcpp::CharacterVector col_names(30)`, sets `cols.attr("names")`, `cols.attr("class") = "data.frame"`, and compact `cols.attr("row.names") = Rcpp::IntegerVector::create(NA_INTEGER, -static_cast<int>(total_rows))` (with an `INT_MAX` guard), and returns `Rcpp::DataFrame(cols)`.

---

## 4. RNG Hygiene & Interrupt Safety

- **Strict R RNG API:** Every random draw uses R's single-threaded C API (`R::unif_rand()` and `R::rbinom(1.0, 0.5)`), automatically guarded by `{Rcpp}`'s `RNGScope` in both exported functions. No `<random>`, `std::mt19937`, `std::rand()`, or OpenMP pragmas exist anywhere in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp).
- **Interruptibility:** Both `generate_worlds_cpp()` and `run_batch_ext_cpp()` call `Rcpp::checkUserInterrupt()` every 64 worlds (`(w & 63) == 0`).
- **Batch D Commitment Guard:** `eff_commitment = (batch_mode == "D") ? 1 : commitment_periods` guarantees Batch D is always 1-period impatient (all 70 investors active at $t = 1$, `lock_remaining = 0`) even if called with default `commitment_periods = 3`, while Batch C honors any user-supplied `commitment_periods >= 1`.

---

## 5. Locked C++ <-> R Interface & 30-Column Schema Verification

### Exported Signatures
- `Rcpp::List generate_worlds_cpp(int n_worlds, int world_start = 1, int F_chars = 7, int I_cons = 70, int K_inv = 70, bool random_favourites = true, std::string cohort_mode = "balanced_random")`
  - Returns 15 named elements: `world_id`, `beta`, `alpha`, `p`, `cust_thresh`, `cust_fav`, `inv_thresh`, `inv_fav`, `inv_entry_period`, `firm_x0`, `firm_u0` (indexed `((w * F_chars + j) * (2 * F_chars) + r)`), `n_worlds`, `F_chars`, `I_cons`, `K_inv`.
- `Rcpp::DataFrame run_batch_ext_cpp(Rcpp::List worlds, std::string batch_mode, int T_periods = 120, Rcpp::IntegerVector record_periods = Rcpp::IntegerVector::create(15, 30, 60, 120), int commitment_periods = 3, bool reset_lock_on_exit = true, std::string prior_omega_mode = "pay_weighted", Rcpp::Nullable<Rcpp::NumericVector> override_beta = R_NilValue, Rcpp::Nullable<Rcpp::NumericVector> override_alpha = R_NilValue, Rcpp::Nullable<Rcpp::NumericVector> override_p = R_NilValue)`
  - Optional overrides accept either length `1` (broadcast across all worlds) or length `n_worlds` (per-world override). Output columns `beta`, `alpha`, `p` record the effective values used.

### 30-Column Output Schema Verification

| # | Column Name | Rcpp Type | Default / Extinction Behavior |
|---|---|---|---|
| 1 | `world_id` | `IntegerVector` | World ID from `worlds$world_id` |
| 2 | `t` | `IntegerVector` | Snapshot period from `record_periods` |
| 3 | `beta` | `NumericVector` | Effective $\beta_w$ |
| 4 | `alpha` | `NumericVector` | Effective $\alpha_w$ |
| 5 | `p` | `NumericVector` | Effective $p_w$ |
| 6 | `n_firms` | `NumericVector` | Surviving firms (`0.0` on total extinction) |
| 7 | `total_sales` | `IntegerVector` | Sum of $S_{j,t}$ over surviving firms (`0` on extinction) |
| 8 | `total_backers` | `IntegerVector` | Sum of $B_{j,t}$ over surviving firms (`0` on extinction) |
| 9 | `mod_cust` | `NumericVector` | Unweighted mean `mod_cust` (`NA_REAL` if `n_firms == 0`) |
| 10 | `mod_inv` | `NumericVector` | Unweighted mean `mod_inv` (`NA_REAL` if `n_firms == 0`) |
| 11 | `mod_whole` | `NumericVector` | Unweighted mean `mod_whole` (`NA_REAL` if `n_firms == 0`) |
| 12 | `cash` | `NumericVector` | Unweighted mean `cash` (`NA_REAL` if `n_firms == 0`) |
| 13 | `components` | `NumericVector` | Unweighted mean `N` (`NA_REAL` if `n_firms == 0`) |
| 14 | `mod_cust_sw` | `NumericVector` | Sales-weighted `mod_cust` (`NA_REAL` if `total_sales == 0`) |
| 15 | `mod_whole_sw` | `NumericVector` | Sales-weighted `mod_whole` (`NA_REAL` if `total_sales == 0`) |
| 16 | `cash_sw` | `NumericVector` | Sales-weighted `cash` (`NA_REAL` if `total_sales == 0`) |
| 17 | `components_sw` | `NumericVector` | Sales-weighted `N` (`NA_REAL` if `total_sales == 0`) |
| 18 | `n_arch_success` | `IntegerVector` | Gear 2 successes in `(t_prev, t]` (`0` if none) |
| 19 | `tries_uncensored` | `NumericVector` | Mean cumulative attempts per Gear 2 success in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`) |
| 20 | `tries_within_period` | `NumericVector` | Mean within-period attempts per Gear 2 success in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`) |
| 21 | `new_pleio_cust` | `NumericVector` | Mean `pleio_cust` of new components in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`) |
| 22 | `new_pleio_whole` | `NumericVector` | Mean `pleio_cust + pleio_inv` of new components in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`) |
| 23 | `spillover` | `NumericVector` | Mean cross-block features touched in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`) |
| 24 | `n_early_losers` | `IntegerVector` | Count of firms with $S_{j,1} == 0$ |
| 25 | `loser_dead` | `IntegerVector` | Early losers with `alive == false` (`== n_early_losers` on extinction) |
| 26 | `loser_alive_no_cust` | `IntegerVector` | Surviving early losers with 3-period rolling customer sales `== 0` |
| 27 | `loser_alive_with_cust` | `IntegerVector` | Surviving early losers with 3-period rolling customer sales `> 0` |
| 28 | `winner_dead` | `IntegerVector` | Early winners ($S_{j,1} > 0$) with `alive == false` |
| 29 | `winner_alive_no_cust` | `IntegerVector` | Surviving early winners with 3-period rolling customer sales `== 0` |
| 30 | `winner_alive_with_cust` | `IntegerVector` | Surviving early winners with 3-period rolling customer sales `> 0` |

---

## 6. Explicit Handling of the 6 Edge Cases (`coordinator_plan.md` §6)

1. **70-Investor Staggered Cohort Split & Mid-Lock Firm Exit:**
   In `generate_worlds_cpp()`, `cohort_mode = "balanced_random"` initializes `(k % 3) + 1` (exact `24 / 23 / 23` split for $K = 70$) and applies a Fisher-Yates shuffle via `draw_uniform_int()` per world (`cohort_mode = "cyclic"` omits the shuffle). In `run_batch_ext_cpp()`, when `reset_lock_on_exit = true` (default), a locked investor whose `backed_firm[k]` went bankrupt is immediately unlocked and re-evaluates all alive firms. Batch D enforces `eff_commitment = 1`, activating all 70 investors at $t = 1$ with `lock_remaining = 0`.
2. **Initial & Zero-Income Steering Prior $\omega_j$:**
   Under `prior_omega_mode = "pay_weighted"` (default), initial `last_omega` assigns $\frac{\text{cust\_pay}}{F(\text{cust\_pay} + \text{inv\_pay})}$ to rows `0..F-1` and $\frac{\text{inv\_pay}}{F(\text{cust\_pay} + \text{inv\_pay})}$ to rows `F..2F-1`. This guarantees exact Test 2 ($p = 0 \implies$ zero investor weight, matching Batch A) and exact Test 3 ($p = 1 \implies 1/14$ uniform symmetry across all 14 rows). Under `prior_omega_mode = "uniform_active"`, uniform $1/(2F)$ is used when `has_investors && inv_pay > 1e-12`, and $1/F$ on customer rows (0 on investor rows) otherwise. Across zero-income periods ($Y_j \le 10^{-12}$), `last_omega` persists unchanged until bankruptcy (`no_income_streak >= 3`).
3. **Investor Reservation Thresholds:**
   Each investor $k$ has an independent threshold $\underline{V}^k \sim U(0, 1)$ stored in `worlds$inv_thresh`. If the best alive firm's score $V_{j^*}^k < \underline{V}^k$, the investor sets `backed_firm[k] = -1` and `lock_remaining[k] = 0` so it retries in the next period.
4. **Common Random Numbers Across Unequal Batch Sizes:**
   `generate_worlds_cpp()` is decoupled from `run_batch_ext_cpp()` and parameterized by `(n_worlds, world_start)`. Thus shared world chunks (`world_id` 1..10,000) can be passed identically to Batches A, B, C, and D, while extra chunks (`10,001..30,000`) extend Batch C to 30,000 worlds.
5. **Snapshot vs. Window Event Metrics & Censoring:**
   State metrics are recorded pre-innovation (after Step 4 bankruptcy, before Steps 5–7 innovation) at each $t \in \text{record\_periods}$. On total extinction (`alive_idx.empty()`), remaining `record_periods` receive `n_firms = 0.0`, `total_sales = 0`, `total_backers = 0`, exact dead counts for early losers/winners, and `NA_REAL` for per-survivor metrics—preventing world-level survivor bias. Gear 2 architectural successes are accumulated over half-open intervals `(t_prev, t]` (flushing any pre-extinction events in the interval into the first post-extinction snapshot, then resetting to `0`/`NA_REAL` for subsequent snapshots), reporting both cumulative uncensored `tries_uncensored` and within-period `tries_within_period`.
6. **Test 1 Benchmark Values (`random_favourites` Toggle):**
   `generate_worlds_cpp()` exposes `bool random_favourites = true` (default `[NEW 1]` uniform random favourites) alongside `random_favourites = false` (cyclic `i % F_chars`, 10 agents per feature, matching paper Fig 3). Combined with `override_beta` in `run_batch_ext_cpp()`, `val_test1` can verify both `extension.md` §7 benchmarks and paper Fig 3 benchmarks using the exact same C++ engine.
