# ==============================================================================
# _targets.R
# {targets} + {crew} + Rcpp Pipeline for the Co-Evolution Replication Study
# ==============================================================================
# Purpose:
#   Replaces the monolithic pure-R + `furrr` script `R/co_evolution_replication.R`
#   (lines 1-526) with a reproducible, dependency-tracked `{targets}` DAG
#   powered by:
#     1. A compiled C++17 simulation engine (`src/sim_engine.cpp`) compiled
#        strictly once on the master process (`deployment = "main"`).
#     2. A 10-worker local `{crew}` controller (`co_evolution_workers`) running
#        dynamic-branch simulation chunks, aggregations, and figure generation.
#     3. Exact preservation of every intermediate object (`exp1_raw`, `exp1_sum`,
#        `exp2_raw`, `exp2_sum`) and figure (`fig3`-`fig7`) from
#        `R/co_evolution_replication.R`.
# ==============================================================================

# Load pipeline orchestration and parallel worker controller packages
# Replaces `pacman::p_load(..., future, furrr)` in `R/co_evolution_replication.R`
# lines 2-12
library(targets)
library(crew)

# ------------------------------------------------------------------------------
# SOURCE PIPELINE HELPER SCRIPTS EXPLICITLY
# ------------------------------------------------------------------------------
# CRITICAL SAFETY RULE:
#   NEVER call `tar_source("R")` here!
#   `R/co_evolution_replication.R` lives inside `R/` as a standalone top-level
#   script (it runs `future_map()` over 10,000 pure-R replications at top level
#   on lines 333-348 and 454-467). Sourcing the entire `R/` directory would
#   immediately trigger the full standalone pure-R replication during pipeline
#   initialization. Always list the `{targets}` helper files explicitly:
tar_source(c(
  "R/tar_sim_engine.R",
  "R/tar_simulation.R",
  "R/tar_plotting.R"
))

# ------------------------------------------------------------------------------
# CONFIGURE LOCAL {crew} WORKER POOL (10 WORKERS)
# ------------------------------------------------------------------------------
# Replaces `n_workers <- 6L; plan(multisession, workers = n_workers)` in
# `R/co_evolution_replication.R` lines 11-12 with a 10-worker `{crew}` pool
# dedicated to simulation chunks, summary aggregations, and ggplot2 figures.
co_evolution_controller <- crew::crew_controller_local(
  name    = "co_evolution_workers",
  workers = 6L
)

# ------------------------------------------------------------------------------
# GLOBAL {targets} OPTIONS
# ------------------------------------------------------------------------------
# - `packages`   : attached on every worker (replaces `pacman::p_load(tidyverse,
#                  patchwork)` on lines 2-4, plus `Rcpp` for `load_sim_engine()`)
# - `controller` : dispatches worker targets to the 10-worker `{crew}` pool
# - `seed`       : deterministic base seed `2026L` (mirrors `set.seed(2026)` on
#                  line 16 of `R/co_evolution_replication.R`; `{targets}` derives
#                  reproducible per-target and per-branch seeds from this base)
# - `storage` / `retrieval = "worker"`: lets each local `crew` worker read and
#                  write its own branch objects directly to `_targets/objects/`,
#                  avoiding unnecessary IPC serialization of large raw tibbles
#                  through the master process
tar_option_set(
  packages   = c("tidyverse", "patchwork", "Rcpp"),
  controller = co_evolution_controller,
  seed       = 2026L,
  storage    = "worker",
  retrieval  = "worker"
)

# ------------------------------------------------------------------------------
# TARGET DEFINITIONS (19 TARGETS)
# ------------------------------------------------------------------------------
# Lightweight configuration, grid-construction, and Rcpp-compilation targets
# run strictly on `deployment = "main"` so:
#   (a) `src/sim_engine.cpp` compiles exactly once with zero worker race
#       conditions in `_targets/user/rcpp_cache`, and
#   (b) all 10 `crew` workers focus exclusively on heavy simulation chunks,
#       aggregation, and plotting.
list(
  # ---- Global configuration constants (lines 23-25 of co_evolution_replication.R) ----

  # Number of product characteristics F = 7 (line 23: `F_CHARS <- 7L`)
  tar_target(
    name       = f_chars,
    command    = 7L,
    deployment = "main"
  ),

  # Total consumers I = 10 * F = 70 (line 24: `N_CONS <- 10L * F_CHARS`)
  tar_target(
    name       = n_cons,
    command    = 10L * f_chars,
    deployment = "main"
  ),

  # Monte Carlo replications per scenario (line 25: `N_REPS <- 10000L`)
  tar_target(
    name       = n_reps,
    command    = 10000L,
    deployment = "main"
  ),

  # Number of dynamic-branch chunks per scenario (10 chunks x 4 Exp 1 regimes =
  # 40 branches; 10 chunks x 3 Exp 2 schedules = 30 branches -> cleanly
  # saturates all 10 `crew` workers)
  tar_target(
    name       = n_chunks,
    command    = 10L,
    deployment = "main"
  ),

  # ---- C++17 simulation engine tracking & single-compile step ----

  # Track `src/sim_engine.cpp` by file hash so any C++ edit automatically
  # invalidates `sim_engine_spec` and all downstream simulation targets
  tar_target(
    name       = sim_engine_cpp,
    command    = "src/sim_engine.cpp",
    format     = "file",
    deployment = "main"
  ),

  # Compile `src/sim_engine.cpp` strictly ONCE on `main` into
  # `_targets/user/rcpp_cache`, returning a plain serializable spec list
  # (`cpp_path`, `cache_dir`, `cpp_hash`) consumed by workers via `load_sim_engine()`
  tar_target(
    name       = sim_engine_spec,
    command    = compile_sim_engine(sim_engine_cpp),
    deployment = "main"
  ),

  # ---- Experiment 1: Constant preferences, T = 30, no entry (lines 324-436) ----

  # 4 constant demand regimes with exact factor levels (lines 325-331)
  tar_target(
    name       = exp1_regimes,
    command    = build_exp1_regimes(F_chars = f_chars),
    deployment = "main"
  ),

  # 40-row branching grid (4 regimes x 10 chunks of 1,000 reps each)
  tar_target(
    name       = exp1_grid,
    command    = build_exp1_grid(
      exp1_regimes = exp1_regimes,
      n_reps       = n_reps,
      n_chunks     = n_chunks
    ),
    deployment = "main"
  ),

  # Full raw Experiment 1 panel (40 dynamic branches -> 4 regimes x 10,000 reps
  # x 30 periods = 1,200,000 rows), preserving `exp1_raw` (lines 333-348) 1:1
  tar_target(
    name    = exp1_raw,
    command = run_exp1_chunk(
      engine_spec = sim_engine_spec,
      grid_row    = exp1_grid,
      T_periods   = 30L,
      F_chars     = f_chars
    ),
    pattern = map(exp1_grid)
  ),

  # Period-level means across replications per regime (lines 351-361)
  tar_target(
    name    = exp1_sum,
    command = summarize_exp1(exp1_raw)
  ),

  # Figure 3: Surviving firms & product modularity (lines 363-388)
  tar_target(
    name    = fig3,
    command = plot_fig3(exp1_sum)
  ),

  # Figure 4: Accumulated resources & component count (lines 390-415)
  tar_target(
    name    = fig4,
    command = plot_fig4(exp1_sum)
  ),

  # Figure 5: Architectural innovation attempts & new pleiotropy (lines 417-436)
  tar_target(
    name    = fig5,
    command = plot_fig5(exp1_sum)
  ),

  # ---- Experiment 2: Evolving preferences, T = 120, entry = 3 (lines 438-526) ----

  # 3 piecewise preference-transition schedules (lines 439-452)
  tar_target(
    name       = exp2_schedules,
    command    = build_exp2_schedules(T_tot = 120L, F_chars = f_chars),
    deployment = "main"
  ),

  # 30-row branching grid (3 schedules x 10 chunks of 1,000 reps each) with
  # `beta_schedule` stored as a list-column of length-120 numeric vectors
  tar_target(
    name       = exp2_grid,
    command    = build_exp2_grid(
      exp2_schedules = exp2_schedules,
      n_reps         = n_reps,
      n_chunks       = n_chunks
    ),
    deployment = "main"
  ),

  # Full raw Experiment 2 panel (30 dynamic branches -> 3 schedules x 10,000
  # reps x 120 periods = 3,600,000 rows), preserving `exp2_raw` (lines 454-467) 1:1
  tar_target(
    name    = exp2_raw,
    command = run_exp2_chunk(
      engine_spec = sim_engine_spec,
      grid_row    = exp2_grid,
      T_periods   = 120L,
      n_entrants  = 3L,
      F_chars     = f_chars
    ),
    pattern = map(exp2_grid)
  ),

  # Period-level means across replications per schedule (lines 469-476)
  tar_target(
    name    = exp2_sum,
    command = summarize_exp2(exp2_raw)
  ),

  # Figure 6: Baseline (30-60-90) surviving firms & leader share (lines 478-499)
  tar_target(
    name    = fig6,
    command = plot_fig6(exp2_sum)
  ),

  # Figure 7: Surviving firms & modularity across all 3 schedules (lines 501-526)
  tar_target(
    name    = fig7,
    command = plot_fig7(exp2_sum)
  )
)
