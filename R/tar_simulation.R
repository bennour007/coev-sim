# ==============================================================================
# R/tar_simulation.R
# Experiment Setup, Dynamic-Branch Chunk Execution, and Aggregation Helpers
# ==============================================================================
# Purpose:
#   Provides pure, modular functions invoked by `_targets.R` to orchestrate
#   Experiment 1 (constant consumer preferences, T = 30, no entry) and
#   Experiment 2 (evolving consumer preferences, T = 120, imperfect imitation
#   entry with n_entrants = 3) across 10 `crew` workers using the compiled C++17
#   engine (`src/sim_engine.cpp`).
#
# Correspondence to `R/co_evolution_replication.R`:
#   - `build_exp1_regimes()`  <-> lines 325-331 (`regimes` tibble & factor levels)
#   - `build_exp1_grid()`     <-> lines 333-348 (chunks N_REPS = 10,000 per regime)
#   - `run_exp1_chunk()`      <-> lines 337-346 (replaces `future_map` with C++ batch)
#   - `summarize_exp1()`      <-> lines 351-361 (`exp1_sum` group_by + summarise)
#   - `make_schedule()`       <-> lines 439-446 (exact piecewise beta schedule)
#   - `build_exp2_schedules()`<-> lines 448-452 (`schedules` named list)
#   - `build_exp2_grid()`     <-> lines 454-467 (chunks N_REPS = 10,000 per schedule)
#   - `run_exp2_chunk()`      <-> lines 456-465 (replaces `future_map` with C++ batch)
#   - `summarize_exp2()`      <-> lines 469-476 (`exp2_sum` group_by + summarise)
# ==============================================================================

#' Internal helper: partition `1:n_reps` into `n_chunks` contiguous ranges
#'
#' Splits `n_reps` replications (default `10000L`, matching `N_REPS` on line 25
#' of `R/co_evolution_replication.R`) into `n_chunks` balanced chunks so dynamic
#' branching in `{targets}` saturates all 10 `crew` workers evenly.
#'
#' @param n_reps Positive integer total replications per scenario.
#' @param n_chunks Positive integer number of chunks per scenario.
#' @return A tibble with columns `chunk_id`, `rep_start`, and `n_reps`.
.split_rep_chunks <- function(n_reps, n_chunks) {
  n_reps   <- as.integer(n_reps)
  n_chunks <- as.integer(n_chunks)

  if (is.na(n_reps) || n_reps < 1L) {
    stop("`n_reps` must be a positive integer.")
  }
  if (is.na(n_chunks) || n_chunks < 1L) {
    stop("`n_chunks` must be a positive integer.")
  }

  # Never create empty chunks if a user temporarily lowers `n_reps < n_chunks`
  k <- min(n_reps, n_chunks)

  # Distribute any remainder replications (+1) across the earliest chunks
  base_size <- n_reps %/% k
  remainder <- n_reps %% k
  sizes     <- base_size + as.integer(seq_len(k) <= remainder)

  # Compute 1-based starting replication index for each chunk (`1, 1001, ...`)
  starts <- cumsum(c(1L, utils::head(sizes, -1L)))

  tibble::tibble(
    chunk_id  = seq_len(k),
    rep_start = as.integer(starts),
    n_reps    = as.integer(sizes)
  )
}

# ==============================================================================
# EXPERIMENT 1: CONSTANT CONSUMER PREFERENCES (T = 30, NO ENTRY)
# Mirrors `R/co_evolution_replication.R` lines 324-361
# ==============================================================================

#' Build the Experiment 1 demand-regime table
#'
#' Exact mirror of `regimes` in `R/co_evolution_replication.R` lines 325-331,
#' preserving the exact 4 factor levels and numeric `beta_mode` values.
#'
#' @param F_chars Integer number of product characteristics (default `7L`,
#'   matching `F_CHARS` on line 23 of `R/co_evolution_replication.R`).
#' @return A 4-row tibble with columns `label` (ordered factor) and `beta_mode`.
build_exp1_regimes <- function(F_chars = 7L) {
  # Exact factor level ordering from `R/co_evolution_replication.R` lines 326-329
  regime_levels <- c(
    "1/F (Diffuse)",
    "0.5 (Moderate)",
    "0.7 (High)",
    "1.0 (Polarized)"
  )

  # Pair each regime label with its constant modal preference weight (line 330)
  tibble::tibble(
    label     = factor(regime_levels, levels = regime_levels),
    beta_mode = c(1 / F_chars, 0.5, 0.7, 1.0)
  )
}

#' Build the Experiment 1 dynamic-branching task grid
#'
#' Expands the 4 demand regimes (`exp1_regimes`) across `n_chunks` replication
#' chunks (default `4 * 10 = 40` rows) so `tar_target(exp1_raw, ..., pattern =
#' map(exp1_grid))` dispatches 40 independent work units across the 10 `crew`
#' workers. Replaces the nested `lapply` + `future_map` loop in
#' `R/co_evolution_replication.R` lines 333-348.
#'
#' @param exp1_regimes Tibble produced by `build_exp1_regimes()`.
#' @param n_reps Total replications per regime (default `10000L`, line 25).
#' @param n_chunks Number of chunks per regime (default `10L`).
#' @return A tibble with columns `regime` (factor), `beta_mode` (numeric),
#'   `chunk_id` (int), `rep_start` (int), and `n_reps` (int).
build_exp1_grid <- function(exp1_regimes, n_reps = 10000L, n_chunks = 10L) {
  chunks <- .split_rep_chunks(n_reps = n_reps, n_chunks = n_chunks)

  # Expand each regime row across all replication chunks while preserving the
  # exact factor class and level ordering of `exp1_regimes$label`
  dplyr::bind_rows(lapply(seq_len(nrow(exp1_regimes)), function(r) {
    tibble::tibble(
      regime    = rep(exp1_regimes$label[r], nrow(chunks)),
      beta_mode = rep(exp1_regimes$beta_mode[r], nrow(chunks)),
      chunk_id  = chunks$chunk_id,
      rep_start = chunks$rep_start,
      n_reps    = chunks$n_reps
    )
  }))
}

#' Execute one dynamic-branch chunk of Experiment 1 in C++
#'
#' Replaces the per-replication `run_simulation(T_periods = 30, beta_schedule =
#' rep(b_val, 30), allow_entry = FALSE)` call inside `future_map()` in
#' `R/co_evolution_replication.R` lines 337-346 with a single batched C++ call
#' (`run_simulation_batch_cpp`) on a `crew` worker.
#'
#' @param engine_spec Serializable list from `compile_sim_engine()`.
#' @param grid_row A 1-row tibble slice of `exp1_grid` supplied by `{targets}`
#'   dynamic branching (`pattern = map(exp1_grid)`).
#' @param T_periods Integer simulation horizon (default `30L`, line 340).
#' @param F_chars Integer number of product characteristics (default `7L`, line 23).
#' @return A tibble with `chunk_reps * T_periods` rows containing `rep`, `t`,
#'   `n_firms`, `modularity`, `resources`, `components`, `leader_share`,
#'   `attempts`, `new_pleio`, and `regime` (factor).
run_exp1_chunk <- function(engine_spec,
                           grid_row,
                           T_periods = 30L,
                           F_chars = 7L) {
  # Load (or retrieve memoized) worker-local Rcpp environment
  eng <- load_sim_engine(engine_spec)

  # Unpack scalar parameters from the 1-row dynamic-branch slice
  lbl        <- grid_row$regime[[1L]]
  b_val      <- grid_row$beta_mode[[1L]]
  rep_start  <- as.integer(grid_row$rep_start[[1L]])
  chunk_reps <- as.integer(grid_row$n_reps[[1L]])
  T_periods  <- as.integer(T_periods)
  F_chars    <- as.integer(F_chars)

  # Run the entire chunk of `chunk_reps` replications inside C++17
  # Constant preference schedule `rep(b_val, T_periods)` and `allow_entry = FALSE`
  # mirror `R/co_evolution_replication.R` line 340 verbatim
  df <- eng$run_simulation_batch_cpp(
    n_reps        = chunk_reps,
    rep_start     = rep_start,
    T_periods     = T_periods,
    beta_schedule = rep(b_val, T_periods),
    allow_entry   = FALSE,
    n_entrants    = 3L,
    F_chars       = F_chars
  )

  # Attach the regime factor label (mirroring `df$regime <- lbl` on line 342)
  df$regime <- lbl

  # Return as tibble so `{targets}` binds all 40 branches into `exp1_raw` cleanly
  tibble::as_tibble(df)
}

#' Aggregate Experiment 1 raw replications into period-level means
#'
#' Exact mirror of `exp1_sum` in `R/co_evolution_replication.R` lines 351-361.
#'
#' @param exp1_raw Combined raw simulation tibble from all 40 `exp1_raw` branches.
#' @return A tibble grouped and summarized by `(regime, t)` with columns
#'   `regime`, `t`, `n_firms`, `modularity`, `resources`, `components`,
#'   `attempts`, and `new_pleio`.
summarize_exp1 <- function(exp1_raw) {
  # Exact `group_by` + `summarise(..., na.rm = TRUE, .groups = "drop")` logic
  # from `R/co_evolution_replication.R` lines 351-361
  exp1_raw |>
    dplyr::group_by(regime, t) |>
    dplyr::summarise(
      n_firms    = mean(n_firms, na.rm = TRUE),
      modularity = mean(modularity, na.rm = TRUE),
      resources  = mean(resources, na.rm = TRUE),
      components = mean(components, na.rm = TRUE),
      attempts   = mean(attempts, na.rm = TRUE),
      new_pleio  = mean(new_pleio, na.rm = TRUE),
      .groups    = "drop"
    )
}

# ==============================================================================
# EXPERIMENT 2: EVOLVING CONSUMER PREFERENCES & ENTRY (T = 120, n_entrants = 3)
# Mirrors `R/co_evolution_replication.R` lines 438-476
# ==============================================================================

#' Construct a piecewise-constant beta_mode transition schedule
#'
#' Exact mirror of `make_schedule()` in `R/co_evolution_replication.R`
#' lines 439-446, preserving the exact 1-based inclusive segment boundaries:
#'   - `1:t1`            -> `1.0`         (Polarized)
#'   - `(t1 + 1):t2`     -> `0.7`         (High)
#'   - `(t2 + 1):t3`     -> `0.5`         (Moderate)
#'   - `(t3 + 1):T_tot`  -> `1 / F_chars` (Diffuse)
#'
#' @param t1 Last period of the 1.0 (Polarized) phase.
#' @param t2 Last period of the 0.7 (High) phase.
#' @param t3 Last period of the 0.5 (Moderate) phase.
#' @param T_tot Total periods (default `120L`, line 439).
#' @param F_chars Number of product characteristics (default `7L`, line 23).
#' @return Numeric vector of length `T_tot` giving `beta_mode` at each period `t`.
make_schedule <- function(t1, t2, t3, T_tot = 120L, F_chars = 7L) {
  # Pre-allocate numeric vector of length T_tot (line 440)
  sched <- numeric(T_tot)

  # Assign the four demand-evolution phases with exact boundary indexing
  # matching `R/co_evolution_replication.R` lines 441-444
  sched[1:t1]           <- 1.0
  sched[(t1 + 1):t2]    <- 0.7
  sched[(t2 + 1):t3]    <- 0.5
  sched[(t3 + 1):T_tot] <- 1 / F_chars

  sched
}

#' Build the named list of Experiment 2 preference-transition schedules
#'
#' Exact mirror of `schedules` in `R/co_evolution_replication.R` lines 448-452.
#'
#' @param T_tot Total periods (default `120L`, line 439).
#' @param F_chars Number of product characteristics (default `7L`, line 23).
#' @return Named list of 3 length-`T_tot` numeric vectors:
#'   `"Baseline (30-60-90)"`, `"Early (15-60-105)"`, and `"Late (45-60-75)"`.
build_exp2_schedules <- function(T_tot = 120L, F_chars = 7L) {
  # Exact schedule names and transition dates from lines 448-452
  list(
    "Baseline (30-60-90)" = make_schedule(30L, 60L, 90L, T_tot = T_tot, F_chars = F_chars),
    "Early (15-60-105)"   = make_schedule(15L, 60L, 105L, T_tot = T_tot, F_chars = F_chars),
    "Late (45-60-75)"     = make_schedule(45L, 60L, 75L, T_tot = T_tot, F_chars = F_chars)
  )
}

#' Build the Experiment 2 dynamic-branching task grid
#'
#' Expands the 3 preference schedules (`exp2_schedules`) across `n_chunks`
#' replication chunks (default `3 * 10 = 30` rows) so `tar_target(exp2_raw, ...,
#' pattern = map(exp2_grid))` dispatches 30 independent work units across the
#' 10 `crew` workers. Replaces the nested `lapply` + `future_map` loop in
#' `R/co_evolution_replication.R` lines 454-467.
#'
#' @param exp2_schedules Named list produced by `build_exp2_schedules()`.
#' @param n_reps Total replications per schedule (default `10000L`, line 25).
#' @param n_chunks Number of chunks per schedule (default `10L`).
#' @return A tibble with columns `schedule` (character), `beta_schedule`
#'   (list-column of length-`T_tot` numeric vectors), `chunk_id` (int),
#'   `rep_start` (int), and `n_reps` (int).
build_exp2_grid <- function(exp2_schedules, n_reps = 10000L, n_chunks = 10L) {
  chunks <- .split_rep_chunks(n_reps = n_reps, n_chunks = n_chunks)

  # Store each schedule's numeric vector in a list-column (`beta_schedule`) so
  # `{targets}` slices `exp2_grid` row-by-row cleanly during dynamic branching
  dplyr::bind_rows(lapply(names(exp2_schedules), function(s_name) {
    sched_vec <- exp2_schedules[[s_name]]
    tibble::tibble(
      schedule      = rep(s_name, nrow(chunks)),
      beta_schedule = rep(list(sched_vec), nrow(chunks)),
      chunk_id      = chunks$chunk_id,
      rep_start     = chunks$rep_start,
      n_reps        = chunks$n_reps
    )
  }))
}

#' Execute one dynamic-branch chunk of Experiment 2 in C++
#'
#' Replaces the per-replication `run_simulation(T_periods = 120, beta_schedule =
#' sched, allow_entry = TRUE, n_entrants = 3L)` call inside `future_map()` in
#' `R/co_evolution_replication.R` lines 456-465 with a single batched C++ call
#' (`run_simulation_batch_cpp`) on a `crew` worker.
#'
#' @param engine_spec Serializable list from `compile_sim_engine()`.
#' @param grid_row A 1-row tibble slice of `exp2_grid` supplied by `{targets}`
#'   dynamic branching (`pattern = map(exp2_grid)`).
#' @param T_periods Integer simulation horizon (default `120L`, line 459).
#' @param n_entrants Integer entrants per period via imperfect imitation
#'   (default `3L`, line 459).
#' @param F_chars Integer number of product characteristics (default `7L`, line 23).
#' @return A tibble with `chunk_reps * T_periods` rows containing `rep`, `t`,
#'   `n_firms`, `modularity`, `resources`, `components`, `leader_share`,
#'   `attempts`, `new_pleio`, and `schedule` (character).
run_exp2_chunk <- function(engine_spec,
                           grid_row,
                           T_periods = 120L,
                           n_entrants = 3L,
                           F_chars = 7L) {
  # Load (or retrieve memoized) worker-local Rcpp environment
  eng <- load_sim_engine(engine_spec)

  # Carefully unwrap the list-column `beta_schedule` from the 1-row tibble slice:
  # `grid_row$beta_schedule` is a length-1 list, so `[[1]]` extracts the
  # underlying numeric vector of length `T_periods` expected by Rcpp
  stopifnot(
    is.list(grid_row$beta_schedule),
    length(grid_row$beta_schedule) == 1L
  )
  sched <- grid_row$beta_schedule[[1]]

  # Unpack scalar parameters from the 1-row dynamic-branch slice
  s_name     <- grid_row$schedule[[1L]]
  rep_start  <- as.integer(grid_row$rep_start[[1L]])
  chunk_reps <- as.integer(grid_row$n_reps[[1L]])
  T_periods  <- as.integer(T_periods)
  n_entrants <- as.integer(n_entrants)
  F_chars    <- as.integer(F_chars)

  # Run the entire chunk of `chunk_reps` replications inside C++17
  # `allow_entry = TRUE` and `n_entrants = 3L` mirror line 459 verbatim
  df <- eng$run_simulation_batch_cpp(
    n_reps        = chunk_reps,
    rep_start     = rep_start,
    T_periods     = T_periods,
    beta_schedule = sched,
    allow_entry   = TRUE,
    n_entrants    = n_entrants,
    F_chars       = F_chars
  )

  # Attach the schedule label (mirroring `df$schedule <- s_name` on line 461)
  df$schedule <- s_name

  # Return as tibble so `{targets}` binds all 30 branches into `exp2_raw` cleanly
  tibble::as_tibble(df)
}

#' Aggregate Experiment 2 raw replications into period-level means
#'
#' Exact mirror of `exp2_sum` in `R/co_evolution_replication.R` lines 469-476.
#'
#' @param exp2_raw Combined raw simulation tibble from all 30 `exp2_raw` branches.
#' @return A tibble grouped and summarized by `(schedule, t)` with columns
#'   `schedule`, `t`, `n_firms`, `leader_share`, and `modularity`.
summarize_exp2 <- function(exp2_raw) {
  # Exact `group_by` + `summarise(..., na.rm = TRUE, .groups = "drop")` logic
  # from `R/co_evolution_replication.R` lines 469-476
  exp2_raw |>
    dplyr::group_by(schedule, t) |>
    dplyr::summarise(
      n_firms      = mean(n_firms, na.rm = TRUE),
      leader_share = mean(leader_share, na.rm = TRUE),
      modularity   = mean(modularity, na.rm = TRUE),
      .groups      = "drop"
    )
}
