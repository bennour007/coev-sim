# R / `{targets}` Pipeline & Plotting Author Report (`r-author`)

> **Execution compliance:** Strictly static file reading, writing, and editing only. No R, `Rscript`, `targets::tar_make()`, `Rcpp::sourceCpp()`, or shell compilation/execution commands were run.

---

## 1. Files Modified & Architectural Scope

All edits stayed strictly within `r-author` file ownership boundaries:

| File | Role | Key Changes |
|---|---|---|
| [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | Pipeline entry point | Replaced 19-target Exp 1 + Exp 2 DAG with 43-target extended Experiment 1 DAG; dropped all Experiment 2 targets; aligned `crew` worker configuration and comments (`n_workers <- 6L`); exposed all model dimensions and edge-case policies as top-level `main` targets; implemented `iteration = "list"` shared-world dynamic branching; wired 3 pre-run validation targets, 4 batches, 8 analysis summaries, and Figures 1–10. |
| [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R) | Two-stage Rcpp build & worker loader | Preserved the race-free `compile_sim_engine()` (main) / memoized `load_sim_engine()` (worker, `rebuild = FALSE`) mechanism verbatim; updated documentation for exports `generate_worlds_cpp` and `run_batch_ext_cpp`. |
| [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R) | World generation, batch runners, validations, & aggregations | Removed all Experiment 2 helpers (`make_schedule`, `build_exp2_*`, `run_exp2_chunk`, `summarize_exp2`); implemented `build_world_grid()`, `generate_world_chunk()`, `run_batch_chunk()`, `run_validation_test1/2/3()`, `summarize_validations()`, and 8 world-level analysis aggregators (`summarize_batch_a()`, `summarize_two_tastes()`, `summarize_contest()`, `summarize_map_2d()`, `summarize_money_comparison()`, `summarize_early_fates()`, `summarize_spillover()`). |
| [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R) | Publication figures | Retained `theme_icc()`; added colorblind-safe palettes (`period_colors`, `taste_colors`, `money_batch_colors`, `fate_colors`, `p_band_palette`); implemented `plot_fig1()` through `plot_fig10()` for Part I (Figs 1–3) and Part II (Figs 4–10). |

### Preserved Safety & Architecture Invariants
- **Explicit `tar_source()`:** [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L32-L36) explicitly sources only `c("R/tar_sim_engine.R", "R/tar_simulation.R", "R/tar_plotting.R")` (never `tar_source("R")`), keeping `R/co_evolution_replication.R` untouched and unexecuted.
- **Two-stage race-free `{Rcpp}` compilation:** `sim_engine_cpp` (`format = "file"`) -> `sim_engine_spec` (`deployment = "main"`, `rebuild = TRUE` into `_targets/user/rcpp_cache`) -> `load_sim_engine()` on workers (`rebuild = FALSE`, O(1) memoization keyed on `cpp_hash` and `cache_dir`).
- **No unverified package dependencies:** Uses only `tidyverse`, `patchwork`, `Rcpp`, `targets`, and `crew` (default RDS storage with `storage = "worker"` and `retrieval = "worker"`).

---

## 2. Target DAG (43 Targets)

```mermaid
flowchart TD
    cfg["Config (main): f_chars, n_cons, n_inv, t_periods, record_periods, chunk_size, n_worlds_abd, n_worlds_c, ext_config"]
    cpp["sim_engine_cpp (file)"] --> spec["sim_engine_spec (main)"]

    cfg --> g_shared["worlds_shared_grid (10 chunks, main)"]
    cfg --> g_extra["worlds_extra_c_grid (20 chunks, main)"]

    spec --> w_shared["worlds_shared (map, iteration=list)"]
    g_shared --> w_shared
    spec --> w_extra["worlds_extra_c (map, iteration=list)"]
    g_extra --> w_extra

    w_shared --> vt1["val_test1"]
    w_shared --> vt2["val_test2"]
    w_shared --> vt3["val_test3"]
    vt1 --> vsum["validation_summary"]
    vt2 --> vsum
    vt3 --> vsum

    w_shared --> ba["batch_a_raw (10 branches)"]
    w_shared --> bb["batch_b_raw (10 branches)"]
    w_shared --> bcs["batch_c_shared_raw (10 branches)"]
    w_extra --> bce["batch_c_extra_raw (20 branches)"]
    bcs --> bc["batch_c_raw (30k worlds)"]
    bce --> bc
    w_shared --> bd["batch_d_raw (10 branches)"]

    ba --> sa["batch_a_sum"]
    bc --> stt["two_tastes_sum"]
    bc --> scc["contest_c_sum"]
    bd --> scd["contest_d_sum"]
    bc --> smap["map_2d_sum"]
    ba --> smon["money_comp_sum"]
    bb --> smon
    bc --> smon
    ba --> sfat["early_fates_sum"]
    bb --> sfat
    bc --> sfat
    bc --> sspi["spillover_sum"]

    sa --> f1["fig1"]
    vt1 --> f1
    sa --> f2["fig2"]
    sa --> f3["fig3"]
    stt --> f4["fig4"]
    scc --> f5["fig5"]
    smap --> f6["fig6"]
    smon --> f7["fig7"]
    sfat --> f8["fig8"]
    sspi --> f9["fig9"]
    scc --> f10["fig10"]
    scd --> f10
```

### Target Groups
- **Configuration & Engine (`11` targets, `deployment = "main"`):** `f_chars`, `n_cons`, `n_inv`, `t_periods`, `record_periods`, `chunk_size`, `n_worlds_abd`, `n_worlds_c`, `ext_config`, `sim_engine_cpp`, `sim_engine_spec`.
- **Shared Starting Worlds (`4` targets):** `worlds_shared_grid` (main, 10 rows), `worlds_extra_c_grid` (main, 20 rows), `worlds_shared` (worker, 10 branches, `iteration = "list"`), `worlds_extra_c` (worker, 20 branches, `iteration = "list"`).
- **Pre-Run Validations (`4` targets, worker):** `val_test1`, `val_test2`, `val_test3`, `validation_summary`.
- **Simulation Batches (`6` targets, worker):** `batch_a_raw` (10 branches = 10k worlds), `batch_b_raw` (10 branches = 10k worlds), `batch_c_shared_raw` (10 branches = worlds 1..10,000), `batch_c_extra_raw` (20 branches = worlds 10,001..30,000), `batch_c_raw` (combined 30k worlds), `batch_d_raw` (10 branches = 10k worlds).
- **Analysis Summaries (`8` targets, worker):** `batch_a_sum`, `two_tastes_sum`, `contest_c_sum`, `contest_d_sum`, `map_2d_sum`, `money_comp_sum`, `early_fates_sum`, `spillover_sum`.
- **Publication Figures (`10` targets, worker):** `fig1` through `fig10`.

---

## 3. Verification of C++ <-> R Interface & `iteration = "list"` Semantics

### Locked C++ Exports Verified
1. **`generate_worlds_cpp`** (called in `generate_world_chunk()` and `run_validation_test1()`):
   - Arguments passed in exact order & types: `n_worlds` (`int`), `world_start` (`int`), `F_chars` (`int`), `I_cons` (`int`), `K_inv` (`int`), `random_favourites` (`bool`), `cohort_mode` (`character`).
   - Returned list fields consumed by `run_validation_test1()`: `n_worlds`, `world_id[[1L]]`, matching §4 of `coordinator_plan.md`.
2. **`run_batch_ext_cpp`** (called in `run_batch_chunk()` and `run_validation_test1/2/3()`):
   - Arguments passed in exact order & types: `worlds` (`Rcpp::List`), `batch_mode` (`"A"`/`"B"`/`"C"`/`"D"`), `T_periods` (`int`), `record_periods` (`int` vector), `commitment_periods` (`int`), `reset_lock_on_exit` (`bool`), `prior_omega_mode` (`character`), `override_beta` (`NULL` or `numeric`), `override_alpha` (`NULL` or `numeric`), `override_p` (`NULL` or `numeric`).
   - All downstream R columns match the exact 30-column locked schema: `world_id`, `t`, `beta`, `alpha`, `p`, `n_firms`, `total_sales`, `total_backers`, `mod_cust`, `mod_inv`, `mod_whole`, `cash`, `components`, `mod_cust_sw`, `mod_whole_sw`, `cash_sw`, `components_sw`, `n_arch_success`, `tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, `spillover`, `n_early_losers`, `loser_dead`, `loser_alive_no_cust`, `loser_alive_with_cust`, `winner_dead`, `winner_alive_no_cust`, `winner_alive_with_cust`.

### Dynamic Branching `iteration = "list"` Semantics
- `worlds_shared` and `worlds_extra_c` explicitly set `iteration = "list"`.
- Each branch returns one raw `Rcpp::List` (1,000 starting worlds). With `iteration = "list"`, `{targets}` aggregates branches into a plain list of chunk lists rather than attempting `vctrs::vec_c()` row-binding, and downstream `pattern = map(worlds_shared)` / `map(worlds_extra_c)` extracts each branch using `[[i]]` so `run_batch_chunk()` receives one unmodified `Rcpp::List` directly.
- Non-mapped consumers (`val_test1`, `val_test2`, `val_test3`) receive the full list of 10 chunk lists and slice `worlds_list[seq_len(n_use)]` cleanly.
- Batch targets (`batch_a_raw`, `batch_b_raw`, `batch_c_shared_raw`, `batch_c_extra_raw`, `batch_d_raw`) use default `iteration = "vector"` so `{targets}` binds their branch tibbles row-wise into a single tidy tibble.

---

## 4. R Function & Figure Specifications

### Statistical Methodology (`R/tar_simulation.R`)
- **One world = one observation:** `.summarize_metrics_by()` and `.mean_ci()` compute world-level means, standard errors `sd / sqrt(n)`, and 95% CIs (`mean +/- 1.96 * se`) within fixed-domain equal-width bins (`.make_equal_bins()`).
- **Bias-corrected taste strength (`summarize_contest()`):** Within each `(t, p_bin)` stratum, `.compute_strength_with_boot()` computes both raw `sd(mu_k)` (`strength_raw`) and ANOVA finite-sample bias-corrected strength $\sqrt{\max(0, \operatorname{Var}(\hat{\mu}_k) - \frac{1}{B}\sum_k s_k^2 / n_k)}$ (`strength`) with 200-replicate percentile bootstrap 95% CIs. Bias correction ensures that `Strength_alpha(0) ~ 0` and that comparing Batch C (30k worlds) against Batch D (10k worlds) in Figure 10 is unaffected by unequal Monte Carlo sample sizes.
- **Sales-weighted checks:** Included in `summarize_batch_a()` (`mod_cust_sw`, `cash_sw`, `components_sw`), `summarize_two_tastes()` (`mod_whole_sw`), `summarize_contest()` (`mod_whole_sw`), `summarize_map_2d()` (`mod_whole_sw`), and `summarize_money_comparison()` (`mod_cust_sw`).

### Figures 1–10 (`R/tar_plotting.R`)
| Target | Constructor | Content |
|---|---|---|
| `fig1` | `plot_fig1(batch_a_sum, val_test1)` | Part I: Surviving firms vs $\beta$ across $t \in \{15, 30, 60, 120\}$ with 95% CI ribbons and `val_test1` discrete-$\beta$ dots at $t = 30$. |
| `fig2` | `plot_fig2(batch_a_sum)` | Part I: 2-panel `patchwork` comparing unweighted `mod_cust` (Panel A) and sales-weighted `mod_cust_sw` (Panel B) vs $\beta$, marking empirical peak $\beta^*$ per period. |
| `fig3` | `plot_fig3(batch_a_sum)` | Part I: 2x2 mechanism `patchwork` (`cash`, `components`, `tries_uncensored`, `new_pleio_cust`) vs $\beta$ across periods. |
| `fig4` | `plot_fig4(two_tastes_sum, focal_t)` | Part II: Two tastes side-by-side (`n_firms` & `mod_whole`) vs $\beta$ (left) and $\alpha$ (right) across 4 bands of $p$ in Batch C. |
| `fig5` | `plot_fig5(contest_c_sum, focal_t)` | Part II (**Main Figure**): `Strength_beta(p)` vs `Strength_alpha(p)` with 95% bootstrap CIs and dashed line at $p = 1$ across `n_firms`, `mod_whole`, and `mod_whole_sw` in Batch C. |
| `fig6` | `plot_fig6(map_2d_sum, focal_t, map_p_window)` | Part II: Side-by-side 2D `beta x alpha` heatmaps for $p \in [0.8, 1.2]$ colored by `n_firms` and `mod_whole` in Batch C. |
| `fig7` | `plot_fig7(money_comp_sum, focal_t)` | Part II: `n_firms` (Panel A) and `mod_cust` (Panel B) vs $p$ comparing Batches A, B, and C. |
| `fig8` | `plot_fig8(early_fates_sum, focal_t)` | Part II: Stacked bars of period-1 early losers' 3 fates (*Dead*, *Alive without customers*, *Alive with customers*) alongside period-1 early winners' survival rate (95% CI) across Batches A, B, and C. |
| `fig9` | `plot_fig9(spillover_sum)` | Part II: Cross-block architectural spillover vs $p$ in Batch C across recorded windows, with dashed pure-chance reference line at `3.5`. |
| `fig10` | `plot_fig10(contest_c_sum, contest_d_sum, focal_t)` | Part II: Patience comparison — `Strength_beta(p)` vs `Strength_alpha(p)` faceted by outcome $\times$ Batch C (3-period) vs Batch D (1-period). |

---

## 5. Handling of the Six Documented Edge Cases (`coordinator_plan.md` §6)

1. **70-investor staggered cohort split & mid-lock firm exit:** Exposed in `ext_config` via `cohort_mode = "balanced_random"` (24/23/23 random split; `"cyclic"` alternative supported), `commitment_c = 3L`, `commitment_d = 1L`, and `reset_lock_on_exit = TRUE`, passed verbatim to `generate_worlds_cpp()` and `run_batch_ext_cpp()`.
2. **Initial & zero-income steering prior $\omega_j$:** Exposed via `ext_config$prior_omega_mode = "pay_weighted"` (with `"uniform_active"` fallback) and verified directly by `val_test2` (Batch C at $p = 0$ matching Batch A) and `val_test3` (Batch D at $p = 1$ symmetric in $\beta$ and $\alpha$).
3. **Investor reservation thresholds:** Drawn independently per world inside `generate_worlds_cpp()` and preserved identically across batches via shared `worlds_shared` chunks.
4. **Common Random Numbers across unequal batch sizes:** Implemented cleanly via `worlds_shared` (10 chunks = `1..10,000`, shared across A, B, C, and D) and `worlds_extra_c` (20 chunks = `10,001..30,000`, extending Batch C to 30,000 worlds), combined into `batch_c_raw`.
5. **Snapshot vs. window event metrics & censoring:** State metrics are summarized at `record_periods = c(15L, 30L, 60L, 120L)` (where extinct worlds have `n_firms = 0` to prevent survivor bias, and sales-weighted `*_sw` metrics are explicitly tracked alongside unweighted means). Both `tries_uncensored` (cumulative across periods) and `tries_within_period` are retained in `batch_a_sum`, with `tries_uncensored` plotted in Figure 3.
6. **Test 1 benchmark values (`extension.md` §7 vs. paper Fig 3):** `run_validation_test1()` evaluates **both** `"random_favourites"` (`[NEW 1]`, compared against `extension.md` §7: `1.0, 1.4, 2.3, 4.8` firms and `0.38, 0.39, 0.35, 0.25` modularity) and `"deterministic_favourites"` (cyclic 10-per-feature, compared against paper Fig 3: `1.25, 2.25, 2.75, 4.4` firms and `0.325, 0.335, 0.315, 0.235` modularity), and overlays both sets of dots in `fig1`.
