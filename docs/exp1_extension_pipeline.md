# Experiment 1 Extension Pipeline: Continuous Tastes & Investors (`{targets}` + `{crew}` + `{Rcpp}`)

This document provides a complete, standalone technical specification of the extended Experiment 1 `{targets}` + `{crew}` + `{Rcpp}` pipeline implementing [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md) (*"Who shapes the product: customers or investors?"*). It builds on the architectural foundations of the original replication pipeline ([docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md)), detailing the extension philosophy, 43-target DAG, C++17 engine and locked 30-column schema, codebase crosswalk, user-configurable edge cases and statistical methodology, swarm implementation and static audit trail, and static usage commands.

---

## 1. Overview & Extension Philosophy

### Research Question

In Frenken and Romagnoli (2026), customers perform three coupled roles simultaneously: they **select** which firms survive, **fund** architectural R&D, and **steer** the direction of innovation. The extended study ([docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md)) introduces a second group of resource providers—**investors**—who perform the same three roles over a distinct block of product features, asking:

> *When customers and investors want different things from the same product, whose tastes shape the product and the market?*

### Two Extensions: `[NEW 1]` and `[NEW 2]`

1. **`[NEW 1]` Continuous Customer Tastes & Longer Horizon (Batch A):**
   - Replaces the paper's four discrete $\beta \in \{1/7, 0.5, 0.7, 1.0\}$ regimes with a continuous per-world draw $\beta_w \sim U(1/7, 1)$.
   - Replaces deterministic 10-per-feature favourites with uniform random customer favourites $f_i \in \{0, \dots, 6\}$ (while retaining a `random_favourites = FALSE` toggle for exact paper benchmarking).
   - Extends the simulation horizon from $T = 30$ to $T = 120$ periods, recording snapshots and interval-windowed innovation events at $t \in \{15, 30, 60, 120\}$ to track how the modularity peak $\beta^*(t)$ shifts over time.
2. **`[NEW 2]` Dual-Block 14-Feature Architecture & Investors (Batches B, C, D):**
   - Expands the product architecture matrix from $F = 7$ rows to $2F = 14$ rows: rows `0..6` are **customer features** ($w_{j,f} \in [0, 1]$) and rows `7..13` are **investor features** ($v_{j,g} \in [0, 1]$). Because the *same* $N$ components map into both blocks, pleasing one side can degrade the other.
   - Adds $K = 70$ investors mirroring the $I = 70$ customers, with per-world focus $\alpha_w \sim U(1/7, 1)$, independent reservation thresholds $\underline{V}^k \sim U(0, 1)$, continuous per-period payment $p_w \sim U(0, 2)$ (versus customer payment $1$), and multi-period commitment (3 periods in Batch C with staggered `24/23/23` entry across $t \in \{1, 2, 3\}$; 1 period in Batch D with all 70 active at $t = 1$).
   - Replaces sales-only income with total income $Y_j = \text{cust\_pay} \cdot S_j + \text{inv\_pay} \cdot B_j$ (stored as continuous `double cash`), updates bankruptcy to 3 consecutive periods without *income* ($Y_j \le 10^{-12}$), and steers search via the 14-element revenue-weighted preference vector:

$$\omega_j = \frac{\text{cust\_pay} \cdot S_j\,\bar{\beta}_j + \text{inv\_pay} \cdot B_j\,\bar{\alpha}_j}{Y_j}$$

### Four Experimental Batches & Causal Contrasts

| Batch | `batch_mode` | Customer Pays | Active Investors | Investor Pays | Commitment | Worlds | Causal Contrast |
|---|---|---|---|---|---|---|---|
| **A. Original** `[NEW 1]` | `"A"` | `1.0` | No | `0.0` | None | 10,000 (`1..10,000`) | Continuous-$\beta$ baseline |
| **B. Self-funded** | `"B"` | `1.0 + p` | No | `0.0` | None | 10,000 (`1..10,000`) | **B − A**: effect of *more* money |
| **C. Investors** `[NEW 2]` | `"C"` | `1.0` | Yes | `p` | 3 periods (staggered) | 30,000 (`1..30,000`) | **C − B**: effect of *whose* money |
| **D. Impatient investors** | `"D"` | `1.0` | Yes | `p` | 1 period (all at $t=1$) | 10,000 (`1..10,000`) | **C − D**: effect of *patience* |

### Scope: Experiment 1 Only (Experiment 2 Dropped)

The active pipeline is scoped strictly to the extended **Experiment 1** design (fixed $J = F = 7$ firms, no firm entry, no imitation). All Experiment 2 transition-schedule targets (`exp2_schedules`, `exp2_grid`, `exp2_raw`, `exp2_sum`, original `fig6`/`fig7`), R helpers (`make_schedule`, `build_exp2_schedules`, `build_exp2_grid`, `run_exp2_chunk`, `summarize_exp2`), and C++ entry/imitation logic (`imitate_firm`) have been removed from the active pipeline. The original monolithic replication script ([R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R)) and its documentation ([docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md)) remain completely untouched.

As in the original pipeline, [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L32-L36) **never** calls `tar_source("R")` because sourcing [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) immediately executes pure-R simulations at parse time; it explicitly enumerates only the three modular helper files.

### Repository File Map

| Path | Role | Pipeline Status |
|---|---|---|
| [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) | Original monolithic replication script (526 lines). Preserved untouched. | **Excluded** from `tar_source()` |
| [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | Extended 43-target DAG, 6-worker `{crew}` controller, `seed = 2026L`, explicit `tar_source()`, `ext_config`, CRN branching, validations, summaries, and `fig1`–`fig10`. | Entry point |
| [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | C++17 `{Rcpp}` engine (1,274 lines) exporting `generate_worlds_cpp()` and `run_batch_ext_cpp()` returning the locked 30-column `DataFrame`. | Tracked via `format = "file"` |
| [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R) | Two-stage race-free Rcpp build (`compile_sim_engine()`) and per-worker memoized loader (`load_sim_engine()`). | Sourced by `_targets.R` |
| [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R) | Chunked world grid builders, batch runners, pre-run validations (`run_validation_test1/2/3`, `summarize_validations`), and 8 world-level aggregators (1,053 lines). | Sourced by `_targets.R` |
| [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R) | `theme_icc()`, colorblind-safe palettes, and `plot_fig1()`–`plot_fig10()` (534 lines). | Sourced by `_targets.R` |
| [docs/extension.md](file:///home/bmh/Research/co_evolution/docs/extension.md) | Research design & figure specification. Preserved untouched. | Specification |
| [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md) | Technical documentation for the original 19-target replication pipeline. Preserved untouched. | Historical reference |
| [docs/exp1_extension_pipeline.md](file:///home/bmh/Research/co_evolution/docs/exp1_extension_pipeline.md) | This standalone technical documentation for the extended 43-target pipeline. | Documentation |
| [docs/reports/coordinator_plan.md](file:///home/bmh/Research/co_evolution/docs/reports/coordinator_plan.md) | Swarm master plan, mathematical spec, locked C++/R contract, and 6 edge cases. | Audit trail |
| [docs/reports/rcpp_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_author_report.md) | C++17 engine implementation report (`rcpp-author`). | Audit trail |
| [docs/reports/rcpp_review_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_review_report.md) | C++17 static audit & sign-off report (`rcpp-reviewer`). | Audit trail |
| [docs/reports/r_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/r_author_report.md) | R / `{targets}` / plotting implementation report (`r-author`). | Audit trail |
| [docs/reports/r_review_report.md](file:///home/bmh/Research/co_evolution/docs/reports/r_review_report.md) | R / `{targets}` / plotting Round-1 & Round-2 audit & sign-off report (`r-reviewer`). | Audit trail |

---

## 2. Pipeline Architecture & 43-Target DAG

### Target Dependency Graph

```mermaid
flowchart TD
    f_chars["f_chars (7L, main)"]
    n_cons["n_cons (70L, main)"]
    n_inv["n_inv (70L, main)"]
    t_periods["t_periods (120L, main)"]
    record_periods["record_periods (15/30/60/120, main)"]
    chunk_size["chunk_size (1000L, main)"]
    n_worlds_abd["n_worlds_abd (10000L, main)"]
    n_worlds_c["n_worlds_c (30000L, main)"]
    ext_config["ext_config (edge cases & bins, main)"]

    sim_engine_cpp["sim_engine_cpp (file: src/sim_engine.cpp, main)"]
    sim_engine_spec["sim_engine_spec (compile_sim_engine, main)"]

    worlds_shared_grid["worlds_shared_grid (10 chunks: 1..10000, main)"]
    worlds_extra_c_grid["worlds_extra_c_grid (20 chunks: 10001..30000, main)"]
    worlds_shared["worlds_shared (10 branches, iteration='list', worker)"]
    worlds_extra_c["worlds_extra_c (20 branches, iteration='list', worker)"]

    val_test1["val_test1 (Batch A discrete beta, worker)"]
    val_test2["val_test2 (Batch C p=0 vs A, worker)"]
    val_test3["val_test3 (Batch D p=1 symmetry, worker)"]
    validation_summary["validation_summary (Tests 1-3 table, worker)"]

    batch_a_raw["batch_a_raw (10 branches = 10k worlds, worker)"]
    batch_b_raw["batch_b_raw (10 branches = 10k worlds, worker)"]
    batch_c_shared_raw["batch_c_shared_raw (10 branches = 10k worlds, worker)"]
    batch_c_extra_raw["batch_c_extra_raw (20 branches = 20k worlds, worker)"]
    batch_c_raw["batch_c_raw (bind_rows = 30k worlds, worker)"]
    batch_d_raw["batch_d_raw (10 branches = 10k worlds, worker)"]

    batch_a_sum["batch_a_sum (Part I bands & peaks, worker)"]
    two_tastes_sum["two_tastes_sum (Batch C beta/alpha x p bands, worker)"]
    contest_c_sum["contest_c_sum (Batch C Strength(p) + boot, worker)"]
    contest_d_sum["contest_d_sum (Batch D Strength(p) + boot, worker)"]
    map_2d_sum["map_2d_sum (Batch C beta x alpha near p=1, worker)"]
    money_comp_sum["money_comp_sum (A vs B vs C over p, worker)"]
    early_fates_sum["early_fates_sum (Losers 3 fates & winners, worker)"]
    spillover_sum["spillover_sum (Batch C cross-block spillover, worker)"]

    fig1["fig1 (Firms Alive vs beta)"]
    fig2["fig2 (Modularity & Shifting Peak)"]
    fig3["fig3 (4-Panel Mechanisms)"]
    fig4["fig4 (Two Tastes Side by Side)"]
    fig5["fig5 (The Contest: Main Figure)"]
    fig6["fig6 (The Map: 2D Heatmap)"]
    fig7["fig7 (More Money vs Different Money)"]
    fig8["fig8 (Can Losers Be Saved?)"]
    fig9["fig9 (Cross-Block Spillover)"]
    fig10["fig10 (Patience: Batch C vs D)"]

    f_chars --> n_cons
    f_chars --> n_inv
    sim_engine_cpp --> sim_engine_spec

    n_worlds_abd --> worlds_shared_grid
    chunk_size --> worlds_shared_grid
    n_worlds_c --> worlds_extra_c_grid
    n_worlds_abd --> worlds_extra_c_grid
    chunk_size --> worlds_extra_c_grid
    worlds_shared_grid --> worlds_extra_c_grid

    sim_engine_spec --> worlds_shared
    worlds_shared_grid --> worlds_shared
    f_chars --> worlds_shared
    n_cons --> worlds_shared
    n_inv --> worlds_shared
    ext_config --> worlds_shared

    sim_engine_spec --> worlds_extra_c
    worlds_extra_c_grid --> worlds_extra_c
    f_chars --> worlds_extra_c
    n_cons --> worlds_extra_c
    n_inv --> worlds_extra_c
    ext_config --> worlds_extra_c

    sim_engine_spec --> val_test1
    worlds_shared --> val_test1
    f_chars --> val_test1
    n_cons --> val_test1
    n_inv --> val_test1
    ext_config --> val_test1

    sim_engine_spec --> val_test2
    worlds_shared --> val_test2
    t_periods --> val_test2
    record_periods --> val_test2
    ext_config --> val_test2

    sim_engine_spec --> val_test3
    worlds_shared --> val_test3
    f_chars --> val_test3
    t_periods --> val_test3
    record_periods --> val_test3
    ext_config --> val_test3

    val_test1 --> validation_summary
    val_test2 --> validation_summary
    val_test3 --> validation_summary

    sim_engine_spec --> batch_a_raw
    worlds_shared --> batch_a_raw
    t_periods --> batch_a_raw
    record_periods --> batch_a_raw
    ext_config --> batch_a_raw

    sim_engine_spec --> batch_b_raw
    worlds_shared --> batch_b_raw
    t_periods --> batch_b_raw
    record_periods --> batch_b_raw
    ext_config --> batch_b_raw

    sim_engine_spec --> batch_c_shared_raw
    worlds_shared --> batch_c_shared_raw
    t_periods --> batch_c_shared_raw
    record_periods --> batch_c_shared_raw
    ext_config --> batch_c_shared_raw

    sim_engine_spec --> batch_c_extra_raw
    worlds_extra_c --> batch_c_extra_raw
    t_periods --> batch_c_extra_raw
    record_periods --> batch_c_extra_raw
    ext_config --> batch_c_extra_raw

    batch_c_shared_raw --> batch_c_raw
    batch_c_extra_raw --> batch_c_raw

    sim_engine_spec --> batch_d_raw
    worlds_shared --> batch_d_raw
    t_periods --> batch_d_raw
    record_periods --> batch_d_raw
    ext_config --> batch_d_raw

    batch_a_raw --> batch_a_sum
    f_chars --> batch_a_sum
    ext_config --> batch_a_sum

    batch_c_raw --> two_tastes_sum
    f_chars --> two_tastes_sum
    ext_config --> two_tastes_sum

    batch_c_raw --> contest_c_sum
    f_chars --> contest_c_sum
    ext_config --> contest_c_sum

    batch_d_raw --> contest_d_sum
    f_chars --> contest_d_sum
    ext_config --> contest_d_sum

    batch_c_raw --> map_2d_sum
    f_chars --> map_2d_sum
    ext_config --> map_2d_sum

    batch_a_raw --> money_comp_sum
    batch_b_raw --> money_comp_sum
    batch_c_raw --> money_comp_sum
    ext_config --> money_comp_sum

    batch_a_raw --> early_fates_sum
    batch_b_raw --> early_fates_sum
    batch_c_raw --> early_fates_sum

    batch_c_raw --> spillover_sum
    ext_config --> spillover_sum

    batch_a_sum --> fig1
    val_test1 --> fig1
    batch_a_sum --> fig2
    batch_a_sum --> fig3
    two_tastes_sum --> fig4
    ext_config --> fig4
    contest_c_sum --> fig5
    ext_config --> fig5
    map_2d_sum --> fig6
    ext_config --> fig6
    money_comp_sum --> fig7
    ext_config --> fig7
    early_fates_sum --> fig8
    ext_config --> fig8
    spillover_sum --> fig9
    contest_c_sum --> fig10
    contest_d_sum --> fig10
    ext_config --> fig10
```

### Target-by-Target Reference Table (All 43 Targets)

All 43 targets defined in [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L73-L474) are listed below. The 13 lightweight configuration, file-tracking, C++ compilation, and grid-construction targets run on `deployment = "main"`, while the 30 simulation, validation, aggregation, and plotting targets run on the 6-worker `{crew}` pool (`n_workers <- 6L`, `storage = "worker"`, `retrieval = "worker"`, `seed = 2026L`, [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L44-L68)).

| # | Target | Producer / Expression | Pattern | Iteration | Deployment | Output Shape / Role |
|---|---|---|---|---|---|---|
| 1 | `f_chars` | `7L` | Static | `vector` | `main` | Features per block ($F = 7$; total product features $2F = 14$). |
| 2 | `n_cons` | `10L * f_chars` | Static | `vector` | `main` | Total customers ($I = 70$). |
| 3 | `n_inv` | `10L * f_chars` | Static | `vector` | `main` | Total investors ($K = 70$). |
| 4 | `t_periods` | `120L` | Static | `vector` | `main` | Simulation horizon ($T = 120$ periods per world). |
| 5 | `record_periods` | `c(15L, 30L, 60L, 120L)` | Static | `vector` | `main` | Snapshot and Gear 2 window-flush periods. |
| 6 | `chunk_size` | `1000L` | Static | `vector` | `main` | Worlds per dynamic-branch chunk. |
| 7 | `n_worlds_abd` | `10000L` | Static | `vector` | `main` | Shared worlds across Batches A, B, C (first 10k), and D. |
| 8 | `n_worlds_c` | `30000L` | Static | `vector` | `main` | Total worlds for Batch C (`worlds_shared` + `worlds_extra_c`). |
| 9 | `ext_config` | Named `list(...)` ([_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L134-L157)) | Static | `vector` | `main` | 15 user-configurable edge-case policies and analysis/binning defaults (see §5). |
| 10 | `sim_engine_cpp` | `"src/sim_engine.cpp"` (`format = "file"`) | Static | `vector` | `main` | Content-hashed C++17 source file; edits invalidate engine and all simulations. |
| 11 | `sim_engine_spec` | `compile_sim_engine(sim_engine_cpp)` | Static | `vector` | `main` | Compiles C++17 engine once into `_targets/user/rcpp_cache`; returns `list(cpp_path, cache_dir, cpp_hash)`. |
| 12 | `worlds_shared_grid` | `build_world_grid(n_worlds_abd, chunk_size, 1L, 1L)` | Static | `vector` | `main` | 10-row tibble (`chunk_id` `1..10`, `world_start` `1..9001`, `n_worlds = 1000L`). |
| 13 | `worlds_extra_c_grid` | `build_world_grid(max(0L, n_worlds_c - n_worlds_abd), ...)` | Static | `vector` | `main` | 20-row tibble (`chunk_id` `11..30`, `world_start` `10001..29001`, `n_worlds = 1000L`). |
| 14 | `worlds_shared` | `generate_world_chunk(sim_engine_spec, worlds_shared_grid, ...)` | `map(worlds_shared_grid)` | **`list`** | `worker` | 10 dynamic branches, each a raw 15-element `Rcpp::List` of 1,000 starting worlds (`1..10,000`). |
| 15 | `worlds_extra_c` | `generate_world_chunk(sim_engine_spec, worlds_extra_c_grid, ...)` | `map(worlds_extra_c_grid)` | **`list`** | `worker` | 20 dynamic branches, each a raw 15-element `Rcpp::List` of 1,000 starting worlds (`10,001..30,000`). |
| 16 | `val_test1` | `run_validation_test1(sim_engine_spec, worlds_shared, ...)` | Static | `vector` | `worker` | Pre-run Test 1: Batch A at discrete $\beta \in \{1/7, 0.5, 0.7, 1.0\}$ ($t = 30$) under both random and deterministic favourites. |
| 17 | `val_test2` | `run_validation_test2(sim_engine_spec, worlds_shared, ...)` | Static | `vector` | `worker` | Pre-run Test 2: Paired Batch C (`override_p = 0.0`) vs Batch A across all `record_periods`. |
| 18 | `val_test3` | `run_validation_test3(sim_engine_spec, worlds_shared, ...)` | Static | `vector` | `worker` | Pre-run Test 3: Batch D (`override_p = 1.0`) $\beta$-binned vs $\alpha$-binned symmetry check (`list(binned, summary)`). |
| 19 | `validation_summary` | `summarize_validations(val_test1, val_test2, val_test3)` | Static | `vector` | `worker` | Compact 4-row diagnostic summary across Tests 1 (both modes), 2, and 3. |
| 20 | `batch_a_raw` | `run_batch_chunk(..., worlds_shared, batch_mode = "A", ...)` | `map(worlds_shared)` | `vector` | `worker` | 10 dynamic branches binding to $10{,}000 \times 4 = 40{,}000$ rows $\times$ 31 cols (30 C++ cols + `batch`). |
| 21 | `batch_b_raw` | `run_batch_chunk(..., worlds_shared, batch_mode = "B", ...)` | `map(worlds_shared)` | `vector` | `worker` | 10 dynamic branches binding to $40{,}000$ rows $\times$ 31 cols (`cust_pay = 1 + p`). |
| 22 | `batch_c_shared_raw` | `run_batch_chunk(..., worlds_shared, batch_mode = "C", ...)` | `map(worlds_shared)` | `vector` | `worker` | 10 dynamic branches binding to $40{,}000$ rows (`world_id` `1..10,000`, 3-period lock). |
| 23 | `batch_c_extra_raw` | `run_batch_chunk(..., worlds_extra_c, batch_mode = "C", ...)` | `map(worlds_extra_c)` | `vector` | `worker` | 20 dynamic branches binding to $80{,}000$ rows (`world_id` `10,001..30,000`, 3-period lock). |
| 24 | `batch_c_raw` | `dplyr::bind_rows(batch_c_shared_raw, batch_c_extra_raw)` | Static | `vector` | `worker` | Full Batch C: $30{,}000 \times 4 = 120{,}000$ rows $\times$ 31 cols. |
| 25 | `batch_d_raw` | `run_batch_chunk(..., worlds_shared, batch_mode = "D", ...)` | `map(worlds_shared)` | `vector` | `worker` | 10 dynamic branches binding to $40{,}000$ rows $\times$ 31 cols (1-period lock). |
| 26 | `batch_a_sum` | `summarize_batch_a(batch_a_raw, f_chars, ext_config)` | Static | `vector` | `worker` | `list(binned, peaks)`: 20-bin $\beta$ summaries (95% CIs) across $t$ + per-period peaks $\beta^*$ for `mod_cust` & `mod_cust_sw`. |
| 27 | `two_tastes_sum` | `summarize_two_tastes(batch_c_raw, f_chars, ext_config)` | Static | `vector` | `worker` | Batch C summaries vs $\beta$ and vs $\alpha$ across 4 bands of $p$ (`n_firms`, `mod_whole`, `mod_whole_sw`, `mod_cust`, `mod_inv`). |
| 28 | `contest_c_sum` | `summarize_contest(batch_c_raw, "C. Investors (3-period commitment)", ...)` | Static | `vector` | `worker` | Bias-corrected `Strength_beta(p)` & `Strength_alpha(p)` + 200-rep bootstrap 95% CIs for Batch C. |
| 29 | `contest_d_sum` | `summarize_contest(batch_d_raw, "D. Impatient investors (1-period)", ...)` | Static | `vector` | `worker` | Bias-corrected `Strength_beta(p)` & `Strength_alpha(p)` + 200-rep bootstrap 95% CIs for Batch D. |
| 30 | `map_2d_sum` | `summarize_map_2d(batch_c_raw, f_chars, ext_config)` | Static | `vector` | `worker` | $10 \times 10$ binned $(\beta, \alpha)$ heatmap means in Batch C for $p \in [0.8, 1.2]$. |
| 31 | `money_comp_sum` | `summarize_money_comparison(batch_a_raw, batch_b_raw, batch_c_raw, ext_config)` | Static | `vector` | `worker` | Batches A, B, C world-level means & 95% CIs binned over $p \in [0, 2]$ (A uses shared worlds' $p_w$). |
| 32 | `early_fates_sum` | `summarize_early_fates(batch_a_raw, batch_b_raw, batch_c_raw)` | Static | `vector` | `worker` | `list(losers, winners)`: world-level proportions of period-1 early losers' 3 fates & early winners' survival rate. |
| 33 | `spillover_sum` | `summarize_spillover(batch_c_raw, ext_config)` | Static | `vector` | `worker` | Batch C cross-block `spillover`, `new_pleio_cust`, `new_pleio_whole`, and `n_arch_success` across 20 $p$-bins. |
| 34 | `fig1` | `plot_fig1(batch_a_sum, val_test1)` | Static | `vector` | `worker` | `ggplot`: Part I Firms alive vs $\beta$ across $t \in \{15, 30, 60, 120\}$ with `val_test1` dots at $t = 30$. |
| 35 | `fig2` | `plot_fig2(batch_a_sum)` | Static | `vector` | `worker` | `patchwork` (`p2a / p2b`): Unweighted (`mod_cust`) & sales-weighted (`mod_cust_sw`) modularity vs $\beta$ with peaks $\beta^*$. |
| 36 | `fig3` | `plot_fig3(batch_a_sum)` | Static | `vector` | `worker` | `patchwork` (2x2): `cash`, `components`, `tries_uncensored`, and `new_pleio_cust` vs $\beta$. |
| 37 | `fig4` | `plot_fig4(two_tastes_sum, ext_config$focal_t)` | Static | `vector` | `worker` | `patchwork` (`p4a / p4b`): `n_firms` & `mod_whole` vs $\beta$ (left) and $\alpha$ (right) across 4 $p$-bands. |
| 38 | `fig5` | `plot_fig5(contest_c_sum, ext_config$focal_t)` | Static | `vector` | `worker` | `ggplot` (**Main Figure**): `Strength_beta(p)` vs `Strength_alpha(p)` with bootstrap 95% CIs & $p=1$ line. |
| 39 | `fig6` | `plot_fig6(map_2d_sum, ext_config$focal_t, ext_config$map_p_window)` | Static | `vector` | `worker` | `patchwork` (`p6a + p6b`): 2D $(\beta, \alpha)$ heatmaps of `n_firms` and `mod_whole` for $p \in [0.8, 1.2]$. |
| 40 | `fig7` | `plot_fig7(money_comp_sum, ext_config$focal_t)` | Static | `vector` | `worker` | `patchwork` (`p7a / p7b`): `n_firms` & `mod_cust` vs $p$ across Batches A, B, and C. |
| 41 | `fig8` | `plot_fig8(early_fates_sum, ext_config$focal_t)` | Static | `vector` | `worker` | `patchwork` (`p8a + p8b`): Early-loser 3-fate stacked bars & early-winner survival rate (95% CI). |
| 42 | `fig9` | `plot_fig9(spillover_sum)` | Static | `vector` | `worker` | `ggplot`: Cross-block architectural spillover vs $p$ across windows with pure-chance reference line at `3.5`. |
| 43 | `fig10` | `plot_fig10(contest_c_sum, contest_d_sum, ext_config$focal_t)` | Static | `vector` | `worker` | `ggplot`: Patience comparison (`Strength_beta(p)` vs `Strength_alpha(p)`) in Batch C vs Batch D. |

### Shared-World CRN Branching (`iteration = "list"`)

To implement Common Random Numbers across unequal batch sizes without list-slicing hacks:
- Starting worlds are split into `worlds_shared` (10 chunks: `world_id` `1..10,000`) and `worlds_extra_c` (20 chunks: `world_id` `10,001..30,000`), both configured with **`iteration = "list"`** ([_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L203-L229)).
- Each branch returns a raw 15-element `Rcpp::List`. Setting `iteration = "list"` instructs `{targets}` to aggregate branches as a plain list of chunk lists (rather than attempting `vctrs::vec_c()` row-binding), so downstream mapped consumers (`batch_a_raw`, `batch_b_raw`, `batch_c_shared_raw`, `batch_c_extra_raw`, `batch_d_raw`) receive one unmodified `Rcpp::List` via `[[i]]` and pass it directly to `run_batch_ext_cpp()`.
- Non-mapped consumers (`val_test1`, `val_test2`, `val_test3`) receive the full list of 10 chunk lists and slice `worlds_list[seq_len(n_use)]` cleanly ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L282-L283)).
- Mapped batch targets retain default `iteration = "vector"` so `{targets}` automatically row-binds branch tibbles into a single tidy tibble per batch.

### Two-Stage Race-Free `{Rcpp}` Compile & Load Pattern

Preserved verbatim from [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md) in [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R#L38-L146):
1. **Stage 1 (`compile_sim_engine`, `deployment = "main"`, [L54–L91](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R#L54-L91)):** Tracks `"src/sim_engine.cpp"` with `format = "file"`, compiles strictly once on `main` into `_targets/user/rcpp_cache` using `rebuild = TRUE` and `new.env(parent = baseenv())`, and returns a plain serializable `list(cpp_path, cache_dir, cpp_hash)` containing zero external pointers.
2. **Stage 2 (`load_sim_engine`, `deployment = "worker"`, [L106–L146](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R#L106-L146)):** On each worker's first branch (or if `cpp_hash` or `cache_dir` changed), loads the pre-compiled shared library in read-only cache-hit mode (`rebuild = FALSE`, zero compiler writes) into a fresh `new.env(parent = baseenv())` and memoizes it in `.sim_engine_cache` for $O(1)$ reuse across all subsequent branches.

---

## 3. C++17 `{Rcpp}` Engine Design & Locked 30-Column Schema (`src/sim_engine.cpp`)

### Unified 14-Row `Firm` Struct & Supporting Types

Because Experiment 2 entry and imitation (`imitate_firm`) are dropped, firms never share NK lookup tables. Consequently, [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L49-L154) replaces `std::shared_ptr<LookupTable>` with direct value-owned `std::vector<LookupTable>`, eliminating pointer indirection and atomic refcount overhead while preserving arbitrary-length `std::string` bitstring keys (immune to 64-bit overflow as $N \to 1 + T = 121$), Small String Optimization (SSO), and a single pre-reserved `std::string key_buf` reused across all lookups.

```cpp
using LookupTable = std::unordered_map<std::string, double>;

struct Firm {
  int N = 1;                              // Component count (starts at 1)
  std::vector<std::uint8_t> x;            // Binary component bitstring in {0, 1}^N
  std::vector<std::vector<int>> poly_idx; // Length 2*F_chars (14); ascending component indices per row
  std::vector<int> pleio_cust;            // Length N; customer rows (0..6) touched by component n
  std::vector<int> pleio_inv;             // Length N; investor rows (7..13) touched by component n
  std::vector<LookupTable> tables;        // Length 2*F_chars (14); independent NK hash maps
  std::vector<double> u;                  // Length 2*F_chars (14); u[0..6] = w, u[7..13] = v
  double cash = 0.0;                      // Continuous R&D budget (must be double because p ~ U(0, 2))
  int no_income_streak = 0;               // Consecutive periods with Y_j <= 1e-12 (exit at >= 3)
  bool alive = true;                      // Survival flag
  std::vector<double> last_omega;         // Length 2*F_chars (14); revenue-weighted steering vector
  int attempts_cur = 0;                   // Cumulative Gear 2 attempts since last Gear 2 success
  bool is_early_loser = false;            // Set at t = 1: true iff period-1 customer sales S_{j,1} == 0
  int recent_cust_sales[3] = {0, 0, 0};   // Rolling 3-period customer sales ring buffer
};
```

Three companion structs support zero-allocation inner loops:
- `InnovateExtResult` ([L72–L79](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L72-L79)): returns `arch_success` and the 5 Gear 2 event metrics (`tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, `spillover`).
- `ExtOutputBuffers` ([L82–L113](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L82-L113)): raw pointer view into all 30 pre-allocated Rcpp output vectors.
- `WindowAccum` ([L116–L154](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L116-L154)): interval-window accumulator over `(t_prev, t]` with `add()`, `flush_to()`, and `reset()`.

### Common Random Numbers via `generate_worlds_cpp()`

Exported at [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L486-L598), `generate_worlds_cpp(n_worlds, world_start = 1, F_chars = 7, I_cons = 70, K_inv = 70, random_favourites = true, cohort_mode = "balanced_random")` draws all exogenous world-level quantities once and returns a 15-element named `Rcpp::List`:
- World parameters: `world_id`, `beta` ($\sim U(1/F, 1)$), `alpha` ($\sim U(1/F, 1)$), `p` ($\sim U(0, 2)$).
- Agent matrices (column-major with `ncol = n_worlds` so `&mat(0, w)` is contiguous per world): `cust_thresh` ($I \times W$), `cust_fav` ($I \times W$, 0-based `0..F-1`), `inv_thresh` ($K \times W$), `inv_fav` ($K \times W$, 0-based `0..F-1`), `inv_entry_period` ($K \times W$, 1-based `{1, 2, 3}` with exact `24/23/23` split Fisher-Yates shuffled per world under `"balanced_random"`).
- Initial firm states: `firm_x0` ($F \times W$, binary `{0, 1}`) and `firm_u0` (64-bit `R_xlen_t`-indexed flat vector of length `n_worlds * F_chars * 2 * F_chars`, indexed as `((w * F_chars + j) * (2 * F_chars) + r)`).
- Metadata scalars: `n_worlds`, `F_chars`, `I_cons`, `K_inv`.

### 7-Step Period Mechanics in `run_batch_ext_cpp()`

Exported at [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L606-L1274), `run_batch_ext_cpp()` validates all inputs, resolves optional scalar or per-world overrides (`override_beta`, `override_alpha`, `override_p`), builds constant-across-periods preference matrices `B_mat` and (when `has_investors`) `A_mat` once per world, initializes the $J = 7$ firms from `firm_x0` and `firm_u0` with the configured `prior_omega`, and executes periods $t = 1, \dots, T$:

1. **Extinction Check ([L931–L951](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L931-L951)):** Collects `alive_idx`. If empty, writes `n_firms = 0.0`, `total_sales = 0`, `total_backers = 0`, fate counts, and flushes any remaining interval Gear 2 successes into the first post-extinction snapshot (resetting to `0`/`NA_REAL` for later snapshots), then breaks.
2. **Step 1 — Investors Choose ([L964–L1022](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L964-L1022), Batches C & D only):** Activates investor $k$ at `act_t = (eff_commitment >= 3) ? inv_entry_col[k] : 1` (with `eff_commitment = (batch_mode == "D") ? 1 : commitment_periods`). Locked investors stay with `backed_firm[k]` (unless `reset_lock_on_exit && !firms[cur_firm].alive`), decrementing `lock_remaining[k]`. Uncommitted investors score all alive firms on rows `7..13`, choose $j^*$ via `choose_best_firm_maxcol()` (`1e-5` relative tolerance), and back $j^*$ iff $V_{j^*}^k \ge \underline{V}^k$ (setting `lock_remaining[k] = std::max(0, eff_commitment - 1)`).
3. **Step 2 — Customers Choose ([L1024–L1065](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1024-L1065)):** Every customer $i$ scores all alive firms on rows `0..6`, picks $j^*$ via `choose_best_firm_maxcol()`, and buys 1 unit iff $W_{j^*}^i \ge \underline{W}^i$. At $t = 1$, sets `firm.is_early_loser = (sales[j] == 0)`. Updates `firm.recent_cust_sales[(t - 1) % 3] = sales[j]`.
4. **Steps 3 & 4 — Income, Steering $\omega_j$, & Bankruptcy ([L1067–L1100](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1067-L1100)):** Adds $Y_j = \text{cust\_pay} \cdot S_j + \text{inv\_pay} \cdot B_j$ to `firm.cash`. If $Y_j > 10^{-12}$, resets `no_income_streak = 0` and updates `last_omega[0..6] = cust_pay * beta_sum / Y_j` and `last_omega[7..13] = inv_pay * alpha_sum / Y_j`. Otherwise increments `no_income_streak` (marking `alive = false` at `>= 3`) while leaving `last_omega` unchanged.
5. **Pre-Innovation State Snapshot ([L1110–L1182](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1110-L1182)):** When $t \in \text{record\_periods}$, records `n_firms`, 3-fate counts, `total_sales`, `total_backers`, unweighted survivor means (`mod_cust`, `mod_inv`, `mod_whole`, `cash`, `components`), and customer-sales-weighted means (`mod_cust_sw`, `mod_whole_sw`, `cash_sw`, `components_sw`; `NA_REAL` if surviving sales sum to 0).
6. **Steps 5–7 — Target Selection, Gear 1 Free Search, & Gear 2 Paid Search ([L289–L426](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L289-L426), [L1184–L1200](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1184-L1200)):**
   - **Step 5:** Picks $f^* \in \{0..13\}$ maximizing `last_omega[r]` with `1e-12` absolute tie tolerance and uniform tie-breaking.
   - **Step 6 (Gear 1):** Greedy 1-bit flip over `poly_idx[f*]`, strictly improving `u[f*]`; on success, commits flip, re-evaluates all 14 rows via `eval_all_perf()`, and stops without modifying `attempts_cur`.
   - **Step 7 (Gear 2):** Loops `while (firm.cash >= 1.0 - 1e-12)`, spends `1.0`, increments both `attempts_cur` and `tries_this_period`, draws 14 independent `R::rbinom(1.0, 0.5)` flags before forcing `new_col[f*] = 1`, redraws affected rows `~ U(0, 1)`, and accepts iff `new_score > old_score`. On acceptance, appends component `N`, resets `tables[r]` only for affected rows, resets `attempts_cur = 0`, computes `spill = (f* < F_chars) ? p_inv : p_cust`, and adds the event to `WindowAccum`.
   - At `t in record_periods`, flushes `WindowAccum` to the output row and resets for the next interval.

### Strict R C-API RNG Hygiene & `Rcpp::List(30)` Construction

- **RNG Hygiene:** Every random draw uses exclusively R's single-threaded C RNG API (`R::unif_rand()` and `R::rbinom(1.0, 0.5)`), guarded by `{Rcpp}`'s automatic `RNGScope`. Zero `<random>`, `std::mt19937`, `std::rand()`, or OpenMP calls appear anywhere in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp). `draw_uniform_int(k)` ([L163–L172](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L163-L172)) safely clamps `[0, k - 1]`, and `Rcpp::checkUserInterrupt()` runs every 64 worlds (`(w & 63) == 0`).
- **30-Column `DataFrame` Construction:** Because `Rcpp::DataFrame::create()` supports at most 20 named arguments, `run_batch_ext_cpp()` builds `Rcpp::List cols(30)` with explicit `Rcpp::CharacterVector col_names(30)`, sets `names`, `class = "data.frame"`, and compact `row.names = c(NA_INTEGER, -total_rows)` (guarded against `INT_MAX`), and returns `Rcpp::DataFrame(cols)` ([L1204–L1273](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1204-L1273)).

### Locked 30-Column Output Contract

| # | Column | Rcpp Type | Definition & Extinction / Empty-Event Semantics |
|---|---|---|---|
| 1 | `world_id` | `IntegerVector` | Unique world identifier from `worlds$world_id`. |
| 2 | `t` | `IntegerVector` | Snapshot period from `record_periods` (`15`, `30`, `60`, `120`). |
| 3 | `beta` | `NumericVector` | Effective customer focus $\beta_w$ (reflecting `override_beta` if provided). |
| 4 | `alpha` | `NumericVector` | Effective investor focus $\alpha_w$ (reflecting `override_alpha` if provided). |
| 5 | `p` | `NumericVector` | Effective payment parameter $p_w$ (reflecting `override_p` if provided). |
| 6 | `n_firms` | `NumericVector` | Surviving firms after Step 4 (`0.0` on total extinction). |
| 7 | `total_sales` | `IntegerVector` | Sum of customer sales $S_{j,t}$ across surviving firms (`0` on extinction). |
| 8 | `total_backers` | `IntegerVector` | Sum of investor backers $B_{j,t}$ across surviving firms (`0` on extinction). |
| 9 | `mod_cust` | `NumericVector` | Unweighted survivor mean customer-block modularity (base $F = 7$, skipping `pleio_cust == 0`; `NA_REAL` if `n_firms == 0`). |
| 10 | `mod_inv` | `NumericVector` | Unweighted survivor mean investor-block modularity (base $F = 7$, skipping `pleio_inv == 0`; `NA_REAL` if `n_firms == 0`). |
| 11 | `mod_whole` | `NumericVector` | Unweighted survivor mean whole-product modularity (base $2F = 14$ across all $N$ components; `NA_REAL` if `n_firms == 0`). |
| 12 | `cash` | `NumericVector` | Unweighted survivor mean accumulated `cash` (`NA_REAL` if `n_firms == 0`). |
| 13 | `components` | `NumericVector` | Unweighted survivor mean component count $N$ (`NA_REAL` if `n_firms == 0`). |
| 14 | `mod_cust_sw` | `NumericVector` | Customer-sales-weighted mean `mod_cust` (`NA_REAL` if `total_sales == 0`). |
| 15 | `mod_whole_sw` | `NumericVector` | Customer-sales-weighted mean `mod_whole` (`NA_REAL` if `total_sales == 0`). |
| 16 | `cash_sw` | `NumericVector` | Customer-sales-weighted mean `cash` (`NA_REAL` if `total_sales == 0`). |
| 17 | `components_sw` | `NumericVector` | Customer-sales-weighted mean $N$ (`NA_REAL` if `total_sales == 0`). |
| 18 | `n_arch_success` | `IntegerVector` | Count of Gear 2 architectural successes in interval `(t_prev, t]` (`0` if none). |
| 19 | `tries_uncensored` | `NumericVector` | Mean cumulative `attempts_cur` per Gear 2 success in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`). |
| 20 | `tries_within_period` | `NumericVector` | Mean within-period tries per Gear 2 success in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`). |
| 21 | `new_pleio_cust` | `NumericVector` | Mean `pleio_cust` of newly added components in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`). |
| 22 | `new_pleio_whole` | `NumericVector` | Mean `pleio_cust + pleio_inv` of newly added components in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`). |
| 23 | `spillover` | `NumericVector` | Mean cross-block features touched (`p_inv` if $f^* < F$, else `p_cust`) in `(t_prev, t]` (`NA_REAL` if `n_arch_success == 0`). |
| 24 | `n_early_losers` | `IntegerVector` | Count of firms with period-1 customer sales $S_{j,1} == 0$. |
| 25 | `loser_dead` | `IntegerVector` | Early losers with `alive == false` (`== n_early_losers` on extinction). |
| 26 | `loser_alive_no_cust` | `IntegerVector` | Surviving early losers with 3-period rolling customer sales `== 0`. |
| 27 | `loser_alive_with_cust` | `IntegerVector` | Surviving early losers with 3-period rolling customer sales `> 0`. |
| 28 | `winner_dead` | `IntegerVector` | Early winners ($S_{j,1} > 0$) with `alive == false`. |
| 29 | `winner_alive_no_cust` | `IntegerVector` | Surviving early winners with 3-period rolling customer sales `== 0`. |
| 30 | `winner_alive_with_cust` | `IntegerVector` | Surviving early winners with 3-period rolling customer sales `> 0`. |

*(In R, `run_batch_chunk()` appends a 31st column `batch` (`"A"`, `"B"`, `"C"`, or `"D"`) before returning a `tibble`.)*

---

## 4. Model & Codebase Crosswalk (Original Replication $\to$ Extended Experiment 1)

### Function-by-Function Crosswalk

| Original Replication (`R/co_evolution_replication.R` / Prior Pipeline) | Extended Experiment 1 Implementation | Status / Behavioral Evolution |
|---|---|---|
| `calc_modularity()` ([L50–L54](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L50-L54)) | `calc_mod_cust()`, `calc_mod_inv()`, `calc_mod_whole()` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L178-L214)) | Split into customer-block (base $F$, skips `pleio_cust == 0`), investor-block (base $F$, skips `pleio_inv == 0`), and whole-product (base $2F$). |
| `eval_char_perf()`, `eval_all_perf()` ([L58–L74](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L58-L74)) | `eval_char_perf()`, `eval_all_perf()` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L219-L245)) | Evaluates all `2 * F_chars = 14` rows using value-owned `LookupTable` and reused `key_buf`. |
| `init_firm()`, `build_beta_matrix()` ([L77–L104](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L77-L104)) | `generate_worlds_cpp()` ([L486–L598](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L486-L598)) + `build_pref_matrix()` ([L250–L263](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L250-L263)) | World-level exogenous draws decoupled for CRN; preference matrices built once per world for both customers (`B_mat`) and investors (`A_mat`). |
| `imitate_firm()` ([L107–L129](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L107-L129)) | **Removed** | Experiment 2 entry/imitation dropped; fixed $J = 7$ firms. |
| `innovate_firm()` ([L133–L210](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L133-L210)) | `innovate_firm_ext()` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L289-L426)) | Steered by 14-element `last_omega`; spends continuous `cash >= 1 - 1e-12`; tracks `tries_uncensored`, `tries_within_period`, `new_pleio_cust`, `new_pleio_whole`, and `spillover`. |
| `run_simulation()` ([L213–L322](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L213-L322)) | `run_batch_ext_cpp()` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L606-L1274)) | Adds Step 1 investor selection & lock-in, Batches A/B/C/D payment rules, sales-weighted metrics, 3-fate counters, extinction recording, and interval-windowed Gear 2 flushing. |
| `compile_sim_engine()`, `load_sim_engine()` | `compile_sim_engine()`, `load_sim_engine()` ([R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R#L54-L146)) | Preserved verbatim; updated docstrings for `generate_worlds_cpp` and `run_batch_ext_cpp`. |
| `build_exp1_regimes()`, `build_exp1_grid()`, `run_exp1_chunk()`, `summarize_exp1()` | `build_world_grid()`, `generate_world_chunk()`, `run_batch_chunk()`, `summarize_batch_a()`, + 7 Part II aggregators ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L133-L1053)) | Replaces 4 discrete regimes with shared-world CRN chunks, 4 batches, 3 pre-run validations, and world-level CI/bootstrap summaries. |
| `make_schedule()`, `build_exp2_*()`, `run_exp2_chunk()`, `summarize_exp2()` | **Removed** | Experiment 2 dropped from active pipeline. |

### Figure & Validation Crosswalk (`val_test1`–`val_test3` & `fig1`–`fig10`)

| Target | Original Paper / `extension.md` Counterpart | Summary / Helper Function | Plot Constructor |
|---|---|---|---|
| `val_test1` | `extension.md` §7 Test 1 & Paper Fig 3 | `run_validation_test1()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L274-L365)) | Overlaid on `fig1` |
| `val_test2` | `extension.md` §7 Test 2 (Batch C at $p=0$ vs A) | `run_validation_test2()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L379-L440)) | — (table in `validation_summary`) |
| `val_test3` | `extension.md` §7 Test 3 (Batch D at $p=1$ symmetry) | `run_validation_test3()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L458-L537)) | — (table in `validation_summary`) |
| `validation_summary` | Consolidated pre-run diagnostic check | `summarize_validations()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L545-L586)) | — |
| `fig1` | Paper Fig 3A (continuous $\beta$, $t \in \{15,30,60,120\}$) | `summarize_batch_a()` ([L604–L640](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L604-L640)) | `plot_fig1()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L94-L134)) |
| `fig2` | Paper Fig 3B + sales-weighted check & peak $\beta^*(t)$ | `summarize_batch_a()` ([L604–L640](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L604-L640)) | `plot_fig2()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L144-L197)) |
| `fig3` | Paper Figs 4 & 5 (4-panel mechanisms vs $\beta$) | `summarize_batch_a()` ([L604–L640](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L604-L640)) | `plot_fig3()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L207-L240)) |
| `fig4` | `extension.md` Fig 4: Two tastes side by side | `summarize_two_tastes()` ([L653–L685](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L653-L685)) | `plot_fig4()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L254-L294)) |
| `fig5` | `extension.md` Fig 5: **The Contest** (Main Figure) | `summarize_contest()` ([L772–L854](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L772-L854)) | `plot_fig5()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L307-L327)) |
| `fig6` | `extension.md` Fig 6: **The Map** ($\beta \times \alpha$, $p \approx 1$) | `summarize_map_2d()` ([L865–L886](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L865-L886)) | `plot_fig6()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L339-L372)) |
| `fig7` | `extension.md` Fig 7: More money (B−A) vs different money (C−B) | `summarize_money_comparison()` ([L900–L927](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L900-L927)) | `plot_fig7()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L383-L418)) |
| `fig8` | `extension.md` Fig 8: Can losers be saved? (3 fates + winners) | `summarize_early_fates()` ([L941–L1031](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L941-L1031)) | `plot_fig8()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L429-L466)) |
| `fig9` | `extension.md` Fig 9: Cross-block spillover vs `3.5` | `summarize_spillover()` ([L1042–L1053](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L1042-L1053)) | `plot_fig9()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L476-L493)) |
| `fig10` | `extension.md` Fig 10: Patience (Batch C vs Batch D) | `summarize_contest()` ([L772–L854](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L772-L854)) | `plot_fig10()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L505-L534)) |

---

## 5. User-Configurable Edge Cases (`ext_config`) & Statistical Methodology

### `ext_config` Parameter Reference ([_targets.R](file:///home/bmh/Research/co_evolution/_targets.R#L134-L157))

| Field | Default | Purpose |
|---|---|---|
| `random_favourites` | `TRUE` | `[NEW 1]` uniform random favourites (`FALSE` = cyclic 10-per-feature). |
| `cohort_mode` | `"balanced_random"` | Staggered investor entry cohorts: `24/23/23` shuffled per world vs `"cyclic"`. |
| `commitment_c` | `3L` | Batch C investor commitment duration (periods). |
| `commitment_d` | `1L` | Batch D impatient investor duration (enforced `= 1` in C++). |
| `reset_lock_on_exit` | `TRUE` | Immediately unlock committed investors if their backed firm goes bankrupt. |
| `prior_omega_mode` | `"pay_weighted"` | Initial $\omega_j$ prior before first income (`"pay_weighted"` vs `"uniform_active"`). |
| `n_bins_1d` | `20L` | Equal-width bins for 1D curves (`fig1`–`fig4`, `fig9`). |
| `n_bins_p_bands` | `4L` | Equal-width $p$-bands on `[0, 2]` in `fig4`. |
| `n_bins_2d` | `10L` | Grid resolution (`10 x 10`) for 2D heatmap in `fig6`. |
| `map_p_window` | `c(0.8, 1.2)` | Slice of $p$ near $1$ used for `fig6`. |
| `contest_p_bins` | `10L` | Number of $p$-bins for `fig5`, `fig7`, and `fig10`. |
| `contest_taste_bins` | `10L` | Number of $\beta$/$\alpha$ bins inside each $p$-bin for `Strength(p)`. |
| `contest_n_boot` | `200L` | Nonparametric bootstrap replicates per `(t, p_bin, outcome, taste)` for `Strength(p)` CIs. |
| `val_n_chunks` | `2L` | Number of shared chunks (`2,000` worlds) used by `val_test1`–`val_test3`. |
| `focal_t` | `120L` | Default snapshot period rendered in Part II figures (`fig4`–`fig8`, `fig10`). |

### Documentation of the Six Edge Cases

1. **70-Investor Staggered Cohort Split & Mid-Lock Firm Exit:**
   Because $K = 70$ is not divisible by 3, `generate_worlds_cpp()` initializes `(k % 3) + 1` (producing an exact `24 / 23 / 23` split across periods 1, 2, and 3) and applies a per-world Fisher-Yates shuffle when `cohort_mode = "balanced_random"` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L553-L566)). In `run_batch_ext_cpp()`, when `reset_lock_on_exit = TRUE`, an investor whose backed firm exited is immediately unlocked to re-evaluate surviving firms. Batch D enforces `eff_commitment = 1`, activating all 70 investors at $t = 1$ with `lock_remaining = 0` ([L720](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L720), [L966](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L966)).
2. **Initial & Zero-Income Steering Prior $\omega_j$ (Guaranteeing Tests 2 & 3):**
   Under `prior_omega_mode = "pay_weighted"` (default), each firm's initial `last_omega` assigns $\frac{\text{cust\_pay}}{F(\text{cust\_pay} + \text{inv\_pay})}$ to customer rows `0..6` and $\frac{\text{inv\_pay}}{F(\text{cust\_pay} + \text{inv\_pay})}$ to investor rows `7..13` ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L856-L876)). This guarantees exact **Test 2** equivalence ($p = 0 \implies$ zero investor weight, matching Batch A) and exact **Test 3** symmetry ($p = 1 \implies 1/14$ uniform weight across all 14 rows). Under `"uniform_active"`, uniform $1/14$ is used whenever `has_investors && inv_pay > 1e-12` (and $1/7$ on customer rows otherwise). Across zero-income periods ($Y_j \le 10^{-12}$), `last_omega` persists unchanged until exit (`no_income_streak >= 3`).
3. **Investor Reservation Thresholds:**
   Each investor $k$ draws an independent $\underline{V}^k \sim U(0, 1)$ stored in `worlds$inv_thresh`. If the best alive firm's score $V_{j^*}^k < \underline{V}^k$, the investor sets `backed_firm[k] = -1` and `lock_remaining[k] = 0` so it retries in the following period ([src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp#L1006-L1019)).
4. **Common Random Numbers Across Unequal Batch Sizes:**
   `worlds_shared` (`10` chunks = `world_id` `1..10,000`) is reused identically across Batches A, B, C (first 10k), and D, while `worlds_extra_c` (`20` chunks = `world_id` `10,001..30,000`) extends Batch C to 30,000 worlds. In `summarize_money_comparison()`, Batch A is binned over the shared worlds' $p_w$ so `B − A` and `C − B` are direct world-matched counterfactual contrasts.
5. **Pre-Innovation State Snapshots vs. Interval-Windowed Gear 2 Metrics & Extinction:**
   State metrics are recorded pre-innovation (after Step 4 bankruptcy, before Steps 5–7 search) at $t \in \{15, 30, 60, 120\}$. On total extinction (`alive_idx.empty()`), remaining snapshots record `n_firms = 0.0` (never `NA`, preventing world-level survivor bias), `total_sales = 0`, `total_backers = 0`, exact dead counts for early losers/winners, and `NA_REAL` for per-survivor averages. Gear 2 architectural successes are accumulated over half-open intervals `(0, 15]`, `(15, 30]`, `(30, 60]`, `(60, 120]` (flushing pre-extinction successes into the first post-extinction snapshot) and report both cumulative uncensored `tries_uncensored` (plotted in `fig3`) and within-period `tries_within_period`.
6. **Test 1 Benchmark Values (Random vs. Deterministic Favourites):**
   `docs/extension.md` §7 cites `~1.0, 1.4, 2.3, 4.8` firms and `0.38, 0.39, 0.35, 0.25` modularity under `[NEW 1]` random favourites (Multinomial niche sizes), whereas Frenken & Romagnoli (2026) Fig 3 reports `~1.25, 2.25, 2.75, 4.4` firms and `0.325, 0.335, 0.315, 0.235` modularity under deterministic 10-per-feature favourites. `run_validation_test1()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L274-L365)) runs **both** modes and overlays both sets of dots in `fig1`.

### Statistical Methodology (`R/tar_simulation.R`)

- **One World = One Observation:** `.mean_ci()` ([L61–L76](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L61-L76)) and `.summarize_metrics_by()` ([L85–L115](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L85-L115)) treat each world as a single independent unit, reporting equal-width bin means, SEs (`sd / sqrt(n)`), and 95% normal CIs (`mean ± 1.96 * se`).
- **Sales-Weighted Survivor Checks:** To ensure that unweighted survivor averages are not distorted by weak investor-subsidized firms, customer-sales-weighted companions (`mod_cust_sw`, `mod_whole_sw`, `cash_sw`, `components_sw`) are computed in C++ and surfaced in `batch_a_sum` (`fig2` Panel B), `two_tastes_sum`, `contest_c_sum` / `contest_d_sum` (`fig5` & `fig10` third facet), `map_2d_sum`, and `money_comp_sum`.
- **ANOVA Bias-Corrected Bootstrap `Strength(p)`:** Naive plug-in $\operatorname{sd}_k(\hat{\mu}_k)$ across $B$ taste bins has positive finite-sample upward bias $\frac{1}{B}\sum_{k=1}^B s_k^2 / n_k$ that shrinks with sample size $n$, which would distort both `Strength_alpha(0)` and the 30k-world Batch C vs. 10k-world Batch D comparison in `fig10`. `.compute_strength_with_boot()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L696-L754)) computes the ANOVA bias-corrected estimator:

$$\widehat{\text{Strength}}(p) = \sqrt{\max\!\left(0,\; \operatorname{Var}_k(\hat{\mu}_k) - \frac{1}{B}\sum_{k=1}^{B} \frac{s_k^2}{n_k}\right)}$$

  alongside `strength_raw` and 200-replicate nonparametric percentile bootstrap 95% CIs (`lo`, `hi`).

---

## 6. Swarm Implementation & Review Audit Summary

All implementation and verification phases were executed under strict file-ownership isolation and static code/mathematical auditing (zero runtime execution during authoring and review):

| Role / Agent | Artifact | Key Deliverables & Audit Findings |
|---|---|---|
| **Coordinator** | [coordinator_plan.md](file:///home/bmh/Research/co_evolution/docs/reports/coordinator_plan.md) | Defined Experiment 1 scoping (dropping Exp 2), zero-collision file ownership, exact dual-block 14-feature math spec, locked C++/R signatures & 30-column schema (noting Rcpp's 20-arg `DataFrame::create()` limit), CRN `worlds_shared`/`worlds_extra_c` split, validation tests 1–3, Figures 1–10, and the 6 edge cases. |
| **Rcpp Author (`rcpp-author`)** | [rcpp_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_author_report.md) | Replaced [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) with the 1,274-line C++17 extended Experiment 1 engine exporting `generate_worlds_cpp()` and `run_batch_ext_cpp()` via `Rcpp::List(30)`, value-owned NK `LookupTable`s, `double cash`, `1e-5` `max.col` tie-breaking, strict R C-API RNG, periodic `checkUserInterrupt()`, and all 6 edge cases. |
| **Rcpp Reviewer (`rcpp-reviewer`)** | [rcpp_review_report.md](file:///home/bmh/Research/co_evolution/docs/reports/rcpp_review_report.md) | **Signed off (0 issues).** Verified C++17 headers, 64-bit `R_xlen_t` indexing and exact `firm_u0` flat indexing match, all 30 columns/types/order, strict R C-API RNG & `< k` clamping, Test 2 & Test 3 mathematical guarantees, dual/triple modularity, extinction & windowed Gear 2 flushing, and 100% alignment with `rcpp_author_report.md`. |
| **R / Targets Author (`r-author`)** | [r_author_report.md](file:///home/bmh/Research/co_evolution/docs/reports/r_author_report.md) | Implemented the 43-target DAG in [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R), preserved the race-free two-stage Rcpp build/load in [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R), implemented CRN branching (`iteration = "list"`), `val_test1`–`val_test3`, `validation_summary`, and 8 aggregators (including ANOVA bias-corrected bootstrap `Strength(p)`) in [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R), and `plot_fig1()`–`plot_fig10()` in [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R). |
| **R / Targets Reviewer (`r-reviewer`)** | [r_review_report.md](file:///home/bmh/Research/co_evolution/docs/reports/r_review_report.md) | **Signed off (Round 2, 0 remaining issues).** Verified all 43 targets, Exp 2 removal, explicit `tar_source()`, `iteration = "list"` unwrapping, exact C++ $\leftrightarrow$ R interface & 30-column alignment, statistical formulas, and Figures 1–10. Caught and verified 3 Round-1 fixes resolved by `r-author` in Round 2 (board #9–#11):<br>1. **[Bug]** `plot_fig8()` ([R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L439-L453)): switched `p8a` and `p8b` from `scale_y_continuous(limits = c(0, 1))` (which silently censors stacked bars summing to `1 + 1e-16` and error bars `> 1`) to `coord_cartesian(ylim = c(0, 1))`.<br>2. **[Minor]** `.summarize_metrics_by()` ([R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R#L93-L96)): added `if (length(v) > 0L) mean(v) else NA_real_` guard so all-`NA` groups return `NA_real_` instead of `NaN`.<br>3. **[Minor]** `plot_fig3()` ([L213](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L213)) & `plot_fig9()` ([L482](file:///home/bmh/Research/co_evolution/R/tar_plotting.R#L482)): added `na.rm = TRUE` to `geom_ribbon()` to match `geom_line(..., na.rm = TRUE)`. |

---

## 7. Usage Reference (Static)

> **Note:** The commands below are a static reference for inspecting, running, and reading targets from the project root (`/home/bmh/Research/co_evolution`).

### Inspecting the 43-Target DAG Before Execution

```r
# List all 43 targets, commands, dynamic branching patterns, and deployment modes
targets::tar_manifest(fields = c(name, command, pattern, iteration, deployment))

# Visualize the full target dependency graph
targets::tar_visnetwork()

# Check which targets are outdated
targets::tar_outdated()
```

### Running Pre-Run Validations & the Full Pipeline

```r
# Optional: run only the three pre-run validation tests first
targets::tar_make(names = validation_summary)
targets::tar_read(validation_summary)

# Execute the full 43-target pipeline (compiles src/sim_engine.cpp once on main,
# then runs 30 world chunks, 60 batch branches, validations, summaries, and figs 1-10
# across 6 local crew workers)
targets::tar_make()

# Inspect progress and target metadata
targets::tar_progress()
targets::tar_meta(fields = c(name, seconds, bytes, format))
```

### Reading Validation Diagnostics, Summaries, & Figures 1–10

```r
# Pre-run validation diagnostics
targets::tar_read(validation_summary)
targets::tar_read(val_test1)
targets::tar_read(val_test2)
targets::tar_read(val_test3)$summary

# Part I figures (Batch A: continuous paper)
targets::tar_read(fig1)
targets::tar_read(fig2)
targets::tar_read(fig3)

# Part II figures (Batches B, C, D: investors)
targets::tar_read(fig4)
targets::tar_read(fig5)
targets::tar_read(fig6)
targets::tar_read(fig7)
targets::tar_read(fig8)
targets::tar_read(fig9)
targets::tar_read(fig10)
```
