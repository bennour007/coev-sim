# R / `{targets}` Pipeline & Plotting Static Audit Report (`r-reviewer`)

> **Execution compliance:** Strictly static file reading, writing, and auditing only. Zero code was compiled, executed, or tested.
>
> **Review Status:** **APPROVED / SIGNED OFF (Round 2)** — All Round 1 findings resolved and verified; zero remaining issues.

---

## 1. Files Audited

- [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R)
- [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R)
- [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R)
- [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R)
- [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) (cross-check of exported signatures & 30 output columns)
- [docs/reports/r_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/r_author_report.md)
- Reference specifications: [docs/reports/coordinator_plan.md](file:///home/bmh/Research/co_evolution/docs/reports/coordinator_plan.md), [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md), [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md)

---

## 2. Final Audit Results by Category

### 2.1 `{targets}` + `{crew}` DAG & Dynamic Branching — **PASS**
- **Experiment 2 removal:** All Experiment 2 targets (`exp2_*`, old `fig6`/`fig7`) and helpers (`make_schedule`, `build_exp2_*`, `run_exp2_chunk`, `summarize_exp2`) are completely removed.
- **Exclusion of `R/co_evolution_replication.R`:** [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L32-L36) uses explicit `tar_source(c("R/tar_sim_engine.R", "R/tar_simulation.R", "R/tar_plotting.R"))` (never `tar_source("R")`).
- **Two-stage race-free `{Rcpp}` build/load:** [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R) preserves `compile_sim_engine()` on `deployment = "main"` (`rebuild = TRUE` into `_targets/user/rcpp_cache` using `new.env(parent = baseenv())`) and memoized `load_sim_engine()` on workers (`rebuild = FALSE`, keyed on `cpp_hash` and `cache_dir`).
- **43 targets & deployment split:** Verified all 43 targets, symbol dependencies, `n_workers <- 6L` `{crew}` configuration, `deployment = "main"` (13 lightweight config/engine/grid targets) vs worker targets (30 targets).
- **`iteration = "list"` unwrapping semantics:**
  - `worlds_shared` and `worlds_extra_c` set `iteration = "list"`, so mapped consumers (`batch_a_raw`, `batch_b_raw`, `batch_c_shared_raw`, `batch_c_extra_raw`, `batch_d_raw`) receive each branch's raw `Rcpp::List` directly via `[[i]]` and pass it unmodified to `run_batch_ext_cpp()`.
  - Non-mapped consumers (`val_test1`, `val_test2`, `val_test3`) receive the full list of chunk lists and iterate `worlds_list[seq_len(n_use)]` cleanly via `lapply()`.
  - Mapped batch targets use default `iteration = "vector"` so `{targets}` binds branch tibbles row-wise cleanly.

### 2.2 C++ <-> R Interface & 30-Column Schema — **PASS**
- Every call to `eng$generate_worlds_cpp(...)` (`generate_world_chunk`, `run_validation_test1`) and `eng$run_batch_ext_cpp(...)` (`run_batch_chunk`, `run_validation_test1/2/3`) matches the exact argument names, order, and types in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L486-L494) and [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L606-L617).
- Every column referenced in [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R) matches the exact 30-column schema in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1238-L1267).

### 2.3 Statistical Fidelity (`docs/extension.md` §4–§7) — **PASS**
- **One world = one observation:** Confirmed across `.mean_ci()`, `.summarize_metrics_by()`, all 3 validation runners, and all 8 summary functions.
- **Sales-weighted companions:** `mod_cust_sw`, `mod_whole_sw`, `cash_sw`, `components_sw` tracked and plotted cleanly.
- **Bias-corrected taste strength `.compute_strength_with_boot()`:** Exact ANOVA variance bias correction $\sqrt{\max(0, \operatorname{Var}(\hat{\mu}_k) - \frac{1}{B}\sum_k s_k^2 / n_k)}$ with `pmax(0.0, ...)` and `max(0.0, ...)` clamping before `sqrt()`, safe handling of `n < 4` and `< 2` non-empty bins, and deterministic bootstrap under `{targets}` target seeding.
- **Pre-run validations:** `val_test1` (both `random_favourites` and `deterministic_favourites`), `val_test2` (paired Batch C $p=0$ vs Batch A), `val_test3` (Batch D $p=1$ $\beta$ vs $\alpha$ symmetry), and `validation_summary` all verified.

### 2.4 Plotting Fidelity (`plot_fig1`..`plot_fig10`) — **PASS**
- All 10 figure constructors in [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R) verified line-by-line for `ggplot2` + `patchwork` syntax, aesthetics, scales, palettes, legends, `na.rm = TRUE`, and column/factor-level alignment.

### 2.5 Report Accuracy (`docs/reports/r_author_report.md`) — **PASS**
- All target counts (43), worker counts (`6L`), C++ interface descriptions, figure descriptions, and all 6 documented edge cases match the R implementation accurately.

---

## 3. Round 1 Findings & Round 2 Verification

All three items raised in Round 1 (#9) were resolved by `@r-author` (#10) and verified statically:

1. **`plot_fig8()` stacked-bar & error-bar censoring ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L439-L453)) — RESOLVED:** Switched both `p8a` and `p8b` from `scale_y_continuous(limits = c(0, 1), ...)` (which censors stacked bars summing to `1 + 1e-16` and upper CI bars `> 1`) to `scale_y_continuous(labels = function(x) paste0(round(100 * x), "%")) + coord_cartesian(ylim = c(0, 1))`.
2. **All-`NA` group `NaN` guard ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L93-L96)) — RESOLVED:** Guarded `.summarize_metrics_by()` `mean` with `if (length(v) > 0L) mean(v) else NA_real_` so empty groups return `NA_real_` consistently.
3. **Gear 2 ribbon `na.rm = TRUE` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L213), [L482](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L482)) — RESOLVED:** Added `na.rm = TRUE` to `geom_ribbon()` in `plot_fig3()` and `plot_fig9()`.

---

## 4. Sign-Off

The R / `{targets}` pipeline (`_targets.R`, `R/tar_sim_engine.R`, `R/tar_simulation.R`, `R/tar_plotting.R`) and `docs/reports/r_author_report.md` are **signed off** with zero remaining defects.
