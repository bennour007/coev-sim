# Rcpp / C++17 Static Review & Sign-Off Report

- **Reviewer:** `rcpp-reviewer`
- **Audited Source:** [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) (1,274 lines)
- **Audited Author Report:** [docs/reports/rcpp_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_author_report.md)
- **Specifications Checked:** [docs/reports/coordinator_plan.md](file:///home/bmh/Research/co_evolution/docs/reports/coordinator_plan.md) (§1–§4, §6), [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md), [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md)
- **Execution Constraint:** Strictly static code and mathematical audit (zero code compilation or execution).
- **Verdict:** **APPROVED / SIGNED OFF (0 blocking issues, 0 mismatches).**

---

## 1. C++17 Correctness, Headers, Indexing, & Rcpp Safety

| Audit Item | Result | Verification Details |
|---|---|---|
| C++17 plugin & standard headers | **PASS** | `// [[Rcpp::plugins(cpp17)]]` ([L32](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L32)); includes `<Rcpp.h>`, `<algorithm>`, `<cmath>`, `<cstddef>`, `<cstdint>`, `<limits>`, `<string>`, `<unordered_map>`, `<utility>`, `<vector>` ([L34–L43](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L34-L43)). Every `std::` symbol used is covered. |
| 64-bit `R_xlen_t` indexing | **PASS** | `u0_len` and `u0_base` use `R_xlen_t` in both `generate_worlds_cpp()` ([L528–L531](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L528-L531), [L572–L574](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L572-L574)) and `run_batch_ext_cpp()` ([L672–L675](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L672-L675), [L906–L908](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L906-L908)). Output indexing `total_rows`, `row_offset`, `idx`, `out_idx` all use `R_xlen_t` ([L724–L728](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L724-L728), [L845–L847](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L845-L847), [L941](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L941), [L1113](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1113), [L1196](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1196)) with an `INT_MAX` guard for compact R `row.names`. |
| Exact `firm_u0` 3D flat indexing match | **PASS** | Both `generate_worlds_cpp()` ([L572–L576](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L572-L576)) and `run_batch_ext_cpp()` ([L906–L910](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L906-L910)) use `((w * F_chars + j) * (2 * F_chars) + r)`, matching §4 of `coordinator_plan.md`. |
| Input validation & division-by-zero guards | **PASS** | Validates `n_worlds > 0`, `F_chars >= 2` (ensuring `F_chars - 1 >= 1` and `log_F > 0`), `I_cons > 0`, `K_inv > 0`, `cohort_mode`, `batch_mode`, `T_periods > 0`, `commitment_periods >= 1`, `prior_omega_mode`, strictly increasing `record_periods` in `[1, T_periods]`, and all 11 `worlds` element dimensions ([L495–L509](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L495-L509), [L619–L687](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L619-L687)). Guards `count > 0` in modularity helpers, `Y_j > 1e-12` in steering update, `n_surv > 0`, `sum_surv_sales > 0`, and `n_arch > 0`. |
| 30-column `DataFrame` via `Rcpp::List(30)` | **PASS** | Constructs `Rcpp::List cols(30)` ([L1205–L1235](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1205-L1235)) with `Rcpp::CharacterVector col_names(30)` ([L1237–L1267](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1237-L1267)), sets `names`, `class = "data.frame"`, and compact `row.names = c(NA_INTEGER, -total_rows)` ([L1269–L1273](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1269-L1273)), avoiding the 20-argument limit of `Rcpp::DataFrame::create()`. All 30 column names, order, Rcpp vector types, and `ExtOutputBuffers` pointer slots match §4 of `coordinator_plan.md` 1:1. |
| Exported signatures | **PASS** | Both `generate_worlds_cpp()` ([L486–L494](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L486-L494)) and `run_batch_ext_cpp()` ([L606–L617](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L606-L617)) match the locked §4 contract verbatim (types, parameter names, and defaults). |

---

## 2. Strict R C-API RNG Hygiene & Interruptibility

- **Exclusively R C-API RNG:** Verified every random draw in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) uses `R::unif_rand()` or `R::rbinom(1.0, 0.5)` (`draw_binary_bit`, `draw_uniform_int`, `eval_char_perf`, `choose_best_firm_maxcol`, `innovate_firm_ext`, `generate_worlds_cpp`). Zero `<random>`, `std::mt19937`, `std::rand()`, or OpenMP usage.
- **Safe `< k` Clamping:** `draw_uniform_int(int k)` ([L163–L172](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L163-L172)) clamps `pick >= k` to `k - 1` and `pick < 0` to `0`, safely handling the `unif_rand() == 1.0` boundary.
- **Interruptibility:** `Rcpp::checkUserInterrupt()` is called every 64 worlds (`(w & 63) == 0`) in both `generate_worlds_cpp()` ([L537–L539](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L537-L539)) and `run_batch_ext_cpp()` ([L832–L834](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L832-L834)).

---

## 3. Model Fidelity Audit (`docs/extension.md` & `coordinator_plan.md`)

1. **Dual-Block 14-Feature Product (`2 * F_chars`):**
   - Rows `0..F_chars-1` represent customer features $w$, rows `F_chars..2*F_chars-1` represent investor features $v$.
   - Every firm starts at $N = 1$ with component 0 touching all 14 rows (`poly_idx` initialized to `{0}` for all 14 rows, `pleio_cust = {F_chars}`, `pleio_inv = {F_chars}`), fresh per-world `tables` seeded with `init_key -> firm_u0` ([L893–L924](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L893-L924)). Fixed $J = F_{\text{chars}} = 7$ firms, no entry/imitation. **PASS.**
2. **Batches A, B, C, D & Overrides:**
   - `has_investors = (batch_mode == "C" || batch_mode == "D")`, `cust_pay = (batch_mode == "B") ? (1.0 + p_w) : 1.0`, `inv_pay = has_investors ? p_w : 0.0`, `eff_commitment = (batch_mode == "D") ? 1 : commitment_periods` ([L718–L720](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L718-L720), [L841–L842](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L841-L842)).
   - Staggered cohorts: `(k % 3) + 1` gives an exact `24 / 23 / 23` split for $K = 70$, Fisher-Yates shuffled per world under `"balanced_random"` ([L553–L566](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L553-L566)). Activated via `act_t = (eff_commitment >= 3) ? inv_entry_col[k] : 1` ([L966](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L966)).
   - Commitment lock: sets `lock_remaining[k] = std::max(0, eff_commitment - 1)` on selection (giving 3 total periods for `eff_commitment = 3`, 1 period for Batch D) and frees locked investors immediately if their backed firm died when `reset_lock_on_exit == true` ([L974–L1020](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L974-L1020)).
   - Overrides: `resolve_override()` accepts `R_NilValue`, length-1 scalar broadcast, or length-`n_worlds` vector for `override_beta`, `override_alpha`, and `override_p`, writing the effective values to the output columns ([L690–L715](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L690-L715), [L850–L852](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L850-L852)). **PASS.**
3. **Market Selection Tie-Breaking & Thresholds:**
   - `choose_best_firm_maxcol()` implements two-pass `1e-5` relative-tolerance reservoir sampling (`std::abs(val - row_max) <= 1e-5 * std::max(abs_row_max, std::abs(val))`) via `R::unif_rand()` ([L269–L284](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L269-L284)).
   - Both investors ([L1006](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1006)) and customers ([L1045](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1045)) check `best_val >= thresh`; unmet investor thresholds leave `backed_firm[k] = -1, lock_remaining[k] = 0`. **PASS.**
4. **Continuous Cash, Bankruptcy, Steering $\omega_j$, & Tests 2 & 3:**
   - `double cash`, `Y_j = cust_pay * sales[j] + inv_pay * backers[j]`, 3-period consecutive zero-income (`Y_j <= 1e-12`) bankruptcy (`no_income_streak >= 3`), and `last_omega` persistence across zero-income periods ([L1068–L1100](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1068-L1100)).
   - **Test 2 (`C` at `p = 0` vs `A`):** Both `"pay_weighted"` and `"uniform_active"` priors assign `1/7` to rows `0..6` and `0.0` to rows `7..13` when `inv_pay == 0.0`; `Y_j = sales[j]` and `last_omega[7..13] == 0.0` at every period, guaranteeing exact distributional equivalence with Batch A.
   - **Test 3 (`D` at `p = 1` symmetry):** Both priors assign `1/14` to all 14 rows; `eff_commitment = 1` activates all 70 investors at $t = 1$ with `lock_remaining = 0`; customer and investor blocks enter `Y_j`, `last_omega`, Gear 1, Gear 2, and `mod_whole` identically, guaranteeing exact $\beta \leftrightarrow \alpha$ symmetry. **PASS.**
5. **Two-Gear Search (Steps 5–7):**
   - Step 5 picks $f^* \in \{0..13\}$ maximizing `last_omega` with `1e-12` absolute tie tolerance and uniform tie-breaking ([L301–L317](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L301-L317)).
   - Step 6 (Gear 1): greedy 1-bit flip over `poly_idx[f*]`, strict `u_cand > best_u`, commits winning flip, re-evaluates all 14 rows via `eval_all_perf()`, and leaves `attempts_cur` untouched ([L319–L340](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L319-L340)).
   - Step 7 (Gear 2): loops `while (firm.cash >= 1.0 - 1e-12)`, spends `1.0`, increments `attempts_cur` and `tries_this_period`, draws `2 * F_chars` independent `R::rbinom(1.0, 0.5)` flags before forcing `new_col[f*] = 1`, redraws affected rows `~ U(0, 1)`, accepts iff `new_score > old_score`, resets lookup tables for affected rows only (seeded with `key_buf -> u_new[r]`), resets `attempts_cur = 0`, and computes `spill = (f* < F_chars) ? p_inv : p_cust` ([L342–L425](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L342-L425)). **PASS.**
6. **Modularity, Extinction, Windowed Gear 2 Metrics, & 3-Fate Counters:**
   - `calc_mod_cust` (base $F$, skips `pleio_cust == 0`), `calc_mod_inv` (base $F$, skips `pleio_inv == 0`), `calc_mod_whole` (base $2F$) ([L178–L214](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L178-L214)).
   - Pre-innovation state snapshot records unweighted and customer-sales-weighted survivor averages (`NA_REAL` if `n_surv == 0` or `sum_surv_sales == 0`), with `n_firms = 0.0` on total extinction ([L939–L951](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L939-L951), [L1111–L1182](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1111-L1182)).
   - Interval-windowed `(t_prev, t]` Gear 2 metrics (`n_arch_success`, `tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, `spillover`) flush correctly both on normal snapshots ([L1195–L1200](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1195-L1200)) and on mid-interval total extinction ([L946–L947](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L946-L947)).
   - Early-loser (`sales[j] == 0` at $t = 1$) and early-winner 3-fate counts use the 3-slot `recent_cust_sales[(t - 1) % 3]` ring buffer ([L431–L476](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L431-L476), [L1057–L1065](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1057-L1065)). **PASS.**

---

## 4. Author Report Cross-Check (`docs/reports/rcpp_author_report.md`)

Every structural, algorithmic, RNG, schema, and edge-case claim in [docs/reports/rcpp_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_author_report.md) (including all 6 edge cases from §6 of `coordinator_plan.md`) was verified line-by-line against [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) with **100% accuracy**.

---

## 5. Final Sign-Off

`src/sim_engine.cpp` passes all C++17, Rcpp safety, RNG hygiene, interface contract, and mathematical model fidelity checks with zero issues remaining. Signed off for downstream R/`{targets}` integration.
