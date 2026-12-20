# ==============================================================================
# _targets.R
# {targets} + {crew} + Rcpp Pipeline for the Experiment 1 Continuous Tastes &
# Investor Extension Study ("Who shapes the product: customers or investors?")
# ==============================================================================
# Purpose:
#   Orchestrates the extended Experiment 1 pipeline (`docs/extension.md`) with:
#     1. A compiled C++17 simulation engine (`src/sim_engine.cpp`) compiled
#        strictly once on the master process (`deployment = "main"`).
#     2. A 6-worker local `{crew}` controller (`co_evolution_workers`) running
#        dynamic-branch world generation, batch simulations, pre-run
#        validations, aggregations, and publication figures (`fig1`-`fig10`).
#     3. Common Random Numbers via shared starting worlds (`worlds_shared`,
#        10,000 worlds in 10 chunks) reused identically across Batches A, B, C,
#        and D, plus `worlds_extra_c` (20,000 worlds in 20 chunks) extending
#        Batch C to 30,000 worlds.
#     4. Experiment 2 is intentionally dropped from this pipeline (fixed J = 7
#        firms, no firm entry).
# ==============================================================================

library(targets)
library(crew)

# ------------------------------------------------------------------------------
# SOURCE PIPELINE HELPER SCRIPTS EXPLICITLY
# ------------------------------------------------------------------------------
# CRITICAL SAFETY RULE:
#   NEVER call `tar_source("R")` here!
#   `R/co_evolution_replication.R` lives inside `R/` as a standalone top-level
#   script that immediately launches pure-R simulations when sourced. Always
#   list the `{targets}` helper files explicitly:
tar_source(c(
  "R/tar_sim_engine.R",
  "R/tar_simulation.R",
  "R/tar_plotting.R"
))

# ------------------------------------------------------------------------------
# CONFIGURE LOCAL {crew} WORKER POOL (6 WORKERS)
# ------------------------------------------------------------------------------
# Adjust `n_workers` to match available local CPU cores. All heavy simulation
# chunks, validations, aggregations, and plotting targets run on these 6 local
# `{crew}` workers while lightweight setup and C++ compilation run on `main`.
n_workers <- 6L

co_evolution_controller <- crew::crew_controller_local(
  name    = "co_evolution_workers",
  workers = n_workers
)

# ------------------------------------------------------------------------------
# GLOBAL {targets} OPTIONS
# ------------------------------------------------------------------------------
# - `packages`   : attached on every worker (`tidyverse`, `patchwork`, `Rcpp`)
# - `controller` : dispatches worker targets to the 6-worker `{crew}` pool
# - `seed`       : deterministic base seed `2026L`; `{targets}` derives
#                  reproducible per-target and per-branch seeds from this base
# - `storage` / `retrieval = "worker"`: lets each local `crew` worker read and
#                  write its own branch objects directly to `_targets/objects/`,
#                  avoiding IPC serialization of large world lists & raw tibbles
#                  through the master process
tar_option_set(
  packages   = c("tidyverse", "patchwork", "Rcpp"),
  controller = co_evolution_controller,
  seed       = 2026L,
  storage    = "worker",
  retrieval  = "worker"
)

# ------------------------------------------------------------------------------
# TARGET DEFINITIONS (43 TARGETS)
# ------------------------------------------------------------------------------
list(
  # ---- Top-level model dimensions & user-configurable edge-case settings ----

  # Features per block: 7 customer features + 7 investor features = 14 total
  tar_target(
    name       = f_chars,
    command    = 7L,
    deployment = "main"
  ),

  # Total customers I = 10 * F = 70
  tar_target(
    name       = n_cons,
    command    = 10L * f_chars,
    deployment = "main"
  ),

  # Total investors K = 10 * F = 70
  tar_target(
    name       = n_inv,
    command    = 10L * f_chars,
    deployment = "main"
  ),

  # Simulation horizon T = 120 periods per world
  tar_target(
    name       = t_periods,
    command    = 120L,
    deployment = "main"
  ),

  # Snapshot & window-flush periods (`docs/extension.md` Section 4)
  tar_target(
    name       = record_periods,
    command    = c(15L, 30L, 60L, 120L),
    deployment = "main"
  ),

  # Worlds per dynamic-branch chunk (1,000 worlds/chunk -> 10 shared chunks +
  # 20 extra Batch C chunks)
  tar_target(
    name       = chunk_size,
    command    = 1000L,
    deployment = "main"
  ),

  # Shared worlds across Batches A, B, C (first 10k), and D
  tar_target(
    name       = n_worlds_abd,
    command    = 10000L,
    deployment = "main"
  ),

  # Total worlds for Batch C (must be > n_worlds_abd so worlds_extra_c is non-empty)
  tar_target(
    name       = n_worlds_c,
    command    = 30000L,
    deployment = "main"
  ),

  # User-configurable edge-case policies & analysis binning defaults
  tar_target(
    name = ext_config,
    command = list(
      # Edge Case 1: Random vs deterministic favourites & investor cohorts
      random_favourites  = TRUE,
      cohort_mode        = "balanced_random",   # 24/23/23 random split vs "cyclic"
      commitment_c       = 3L,                  # Batch C investor lock (periods)
      commitment_d       = 1L,                  # Batch D impatient investors
      reset_lock_on_exit = TRUE,                # Free investor if backed firm dies
      # Edge Case 2: Initial steering prior omega_j before first income
      prior_omega_mode   = "pay_weighted",      # vs "uniform_active"
      # Analysis & visualization defaults (Section 7)
      n_bins_1d          = 20L,                 # 1D curves (Figs 1-4, 9)
      n_bins_p_bands     = 4L,                  # Payment p bands in Fig 4
      n_bins_2d          = 10L,                 # 2D heatmap grid in Fig 6
      map_p_window       = c(0.8, 1.2),         # p slice near 1 for Fig 6
      contest_p_bins     = 10L,                 # p bins for Figs 5, 7, 10
      contest_taste_bins = 10L,                 # beta/alpha bins for Strength(p)
      contest_n_boot     = 200L,                # Bootstrap draws for Strength(p) CIs
      val_n_chunks       = 2L,                  # Chunks (2,000 worlds) for Tests 1-3
      focal_t            = 120L                 # Default snapshot period for Part II figs
    ),
    deployment = "main"
  ),

  # ---- C++17 simulation engine tracking & single-compile step ----

  tar_target(
    name       = sim_engine_cpp,
    command    = "src/sim_engine.cpp",
    format     = "file",
    deployment = "main"
  ),

  tar_target(
    name       = sim_engine_spec,
    command    = compile_sim_engine(sim_engine_cpp),
    deployment = "main"
  ),

  # ---- Common Random Numbers: shared starting-world chunks ----

  # 10 chunks: world_id 1..10,000 (shared across Batches A, B, C, and D)
  tar_target(
    name       = worlds_shared_grid,
    command    = build_world_grid(
      n_worlds       = n_worlds_abd,
      chunk_size     = chunk_size,
      world_start    = 1L,
      chunk_id_start = 1L
    ),
    deployment = "main"
  ),

  # 20 chunks: world_id 10,001..30,000 (additional worlds for Batch C)
  tar_target(
    name       = worlds_extra_c_grid,
    command    = build_world_grid(
      n_worlds       = max(0L, n_worlds_c - n_worlds_abd),
      chunk_size     = chunk_size,
      world_start    = n_worlds_abd + 1L,
      chunk_id_start = nrow(worlds_shared_grid) + 1L
    ),
    deployment = "main"
  ),

  # IMPORTANT: `iteration = "list"` keeps each dynamic branch's raw `Rcpp::List`
  # intact so downstream `map(worlds_shared)` passes one chunk list directly
  # via `[[i]]` without `vctrs::vec_c` mangling list elements.
  tar_target(
    name      = worlds_shared,
    command   = generate_world_chunk(
      engine_spec = sim_engine_spec,
      grid_row    = worlds_shared_grid,
      F_chars     = f_chars,
      I_cons      = n_cons,
      K_inv       = n_inv,
      ext_config  = ext_config
    ),
    pattern   = map(worlds_shared_grid),
    iteration = "list"
  ),

  tar_target(
    name      = worlds_extra_c,
    command   = generate_world_chunk(
      engine_spec = sim_engine_spec,
      grid_row    = worlds_extra_c_grid,
      F_chars     = f_chars,
      I_cons      = n_cons,
      K_inv       = n_inv,
      ext_config  = ext_config
    ),
    pattern   = map(worlds_extra_c_grid),
    iteration = "list"
  ),

  # ---- Pre-run validation targets (`docs/extension.md` Section 7) ----

  tar_target(
    name    = val_test1,
    command = run_validation_test1(
      engine_spec = sim_engine_spec,
      worlds_list = worlds_shared,
      F_chars     = f_chars,
      I_cons      = n_cons,
      K_inv       = n_inv,
      ext_config  = ext_config
    )
  ),

  tar_target(
    name    = val_test2,
    command = run_validation_test2(
      engine_spec    = sim_engine_spec,
      worlds_list    = worlds_shared,
      T_periods      = t_periods,
      record_periods = record_periods,
      ext_config     = ext_config
    )
  ),

  tar_target(
    name    = val_test3,
    command = run_validation_test3(
      engine_spec    = sim_engine_spec,
      worlds_list    = worlds_shared,
      F_chars        = f_chars,
      T_periods      = t_periods,
      record_periods = record_periods,
      ext_config     = ext_config
    )
  ),

  tar_target(
    name    = validation_summary,
    command = summarize_validations(val_test1, val_test2, val_test3)
  ),

  # ---- Four simulation batches (Batches A, B, C, D) ----

  # Batch A: Original [NEW 1] (cust = 1, no investors, 10,000 shared worlds)
  tar_target(
    name    = batch_a_raw,
    command = run_batch_chunk(
      engine_spec        = sim_engine_spec,
      worlds_chunk       = worlds_shared,
      batch_mode         = "A",
      T_periods          = t_periods,
      record_periods     = record_periods,
      commitment_periods = ext_config$commitment_c,
      ext_config         = ext_config
    ),
    pattern = map(worlds_shared)
  ),

  # Batch B: Self-funded (cust = 1 + p, no investors, 10,000 shared worlds)
  tar_target(
    name    = batch_b_raw,
    command = run_batch_chunk(
      engine_spec        = sim_engine_spec,
      worlds_chunk       = worlds_shared,
      batch_mode         = "B",
      T_periods          = t_periods,
      record_periods     = record_periods,
      commitment_periods = ext_config$commitment_c,
      ext_config         = ext_config
    ),
    pattern = map(worlds_shared)
  ),

  # Batch C (first 10,000 shared worlds): Investors [NEW 2] (cust = 1, inv = p, lock = 3)
  tar_target(
    name    = batch_c_shared_raw,
    command = run_batch_chunk(
      engine_spec        = sim_engine_spec,
      worlds_chunk       = worlds_shared,
      batch_mode         = "C",
      T_periods          = t_periods,
      record_periods     = record_periods,
      commitment_periods = ext_config$commitment_c,
      ext_config         = ext_config
    ),
    pattern = map(worlds_shared)
  ),

  # Batch C (worlds 10,001..30,000): Investors [NEW 2]
  tar_target(
    name    = batch_c_extra_raw,
    command = run_batch_chunk(
      engine_spec        = sim_engine_spec,
      worlds_chunk       = worlds_extra_c,
      batch_mode         = "C",
      T_periods          = t_periods,
      record_periods     = record_periods,
      commitment_periods = ext_config$commitment_c,
      ext_config         = ext_config
    ),
    pattern = map(worlds_extra_c)
  ),

  # Full Batch C (30,000 worlds x 4 periods = 120,000 rows)
  tar_target(
    name    = batch_c_raw,
    command = dplyr::bind_rows(batch_c_shared_raw, batch_c_extra_raw)
  ),

  # Batch D: Impatient investors (cust = 1, inv = p, lock = 1, 10,000 shared worlds)
  tar_target(
    name    = batch_d_raw,
    command = run_batch_chunk(
      engine_spec        = sim_engine_spec,
      worlds_chunk       = worlds_shared,
      batch_mode         = "D",
      T_periods          = t_periods,
      record_periods     = record_periods,
      commitment_periods = ext_config$commitment_d,
      ext_config         = ext_config
    ),
    pattern = map(worlds_shared)
  ),

  # ---- World-level analysis summary targets ----

  tar_target(
    name    = batch_a_sum,
    command = summarize_batch_a(batch_a_raw, F_chars = f_chars, ext_config = ext_config)
  ),

  tar_target(
    name    = two_tastes_sum,
    command = summarize_two_tastes(batch_c_raw, F_chars = f_chars, ext_config = ext_config)
  ),

  tar_target(
    name    = contest_c_sum,
    command = summarize_contest(
      batch_raw   = batch_c_raw,
      batch_label = "C. Investors (3-period commitment)",
      F_chars     = f_chars,
      ext_config  = ext_config,
      n_boot      = ext_config$contest_n_boot
    )
  ),

  tar_target(
    name    = contest_d_sum,
    command = summarize_contest(
      batch_raw   = batch_d_raw,
      batch_label = "D. Impatient investors (1-period)",
      F_chars     = f_chars,
      ext_config  = ext_config,
      n_boot      = ext_config$contest_n_boot
    )
  ),

  tar_target(
    name    = map_2d_sum,
    command = summarize_map_2d(batch_c_raw, F_chars = f_chars, ext_config = ext_config)
  ),

  tar_target(
    name    = money_comp_sum,
    command = summarize_money_comparison(
      batch_a_raw = batch_a_raw,
      batch_b_raw = batch_b_raw,
      batch_c_raw = batch_c_raw,
      ext_config  = ext_config
    )
  ),

  tar_target(
    name    = early_fates_sum,
    command = summarize_early_fates(
      batch_a_raw = batch_a_raw,
      batch_b_raw = batch_b_raw,
      batch_c_raw = batch_c_raw
    )
  ),

  tar_target(
    name    = spillover_sum,
    command = summarize_spillover(batch_c_raw, ext_config = ext_config)
  ),

  # ---- Publication figures: Part I (Figs 1-3) & Part II (Figs 4-10) ----

  tar_target(
    name    = fig1,
    command = plot_fig1(batch_a_sum, val_test1)
  ),

  tar_target(
    name    = fig2,
    command = plot_fig2(batch_a_sum)
  ),

  tar_target(
    name    = fig3,
    command = plot_fig3(batch_a_sum)
  ),

  tar_target(
    name    = fig4,
    command = plot_fig4(two_tastes_sum, focal_t = ext_config$focal_t)
  ),

  tar_target(
    name    = fig5,
    command = plot_fig5(contest_c_sum, focal_t = ext_config$focal_t)
  ),

  tar_target(
    name    = fig6,
    command = plot_fig6(
      map_2d_sum,
      focal_t      = ext_config$focal_t,
      map_p_window = ext_config$map_p_window
    )
  ),

  tar_target(
    name    = fig7,
    command = plot_fig7(money_comp_sum, focal_t = ext_config$focal_t)
  ),

  tar_target(
    name    = fig8,
    command = plot_fig8(early_fates_sum, focal_t = ext_config$focal_t)
  ),

  tar_target(
    name    = fig9,
    command = plot_fig9(spillover_sum)
  ),

  tar_target(
    name    = fig10,
    command = plot_fig10(contest_c_sum, contest_d_sum, focal_t = ext_config$focal_t)
  )
)
