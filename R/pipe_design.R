# ==============================================================================
# R/pipe_design.R
# Pipeline Design Grids: Factorial Cells, Scenarios, Sensitivity, D-7 & M-3
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.

# Baseline "on" values of the three switches (locked D-3, D-4, D-6)
BASE_DELTA <- 0.1
BASE_DEBT  <- 3L
BASE_THETA <- 1 / 7

# Worlds per dynamic branch in dev mode. Prod uses larger batches (see
# run_mode_reps()). A world's seed depends only on its position, so the same
# seed gives the same world in either mode.
WORLDS_PER_BATCH <- 25L
SEED_OFFSET      <- 20000L

EXP1_SCENARIOS <- c("1/F", "0.5", "0.7", "1.0", "mixed")
EXP2_SCENARIOS <- c("30-60-90", "15-60-105", "45-60-75")

#' Number of worlds for the chosen run mode
run_mode_reps <- function(mode) {
  # n_reps: worlds per cell of the main experiments (the paper uses 10,000)
  # n_check: worlds for the review checks, which use slower R-level code
  switch(
    mode,
    dev  = list(n_reps = 200L, n_m3_worlds = 40L, n_check = 200L, per_batch = 25L),
    # A fifth of prod: tight enough to read effects, minutes instead of an hour
    test = list(n_reps = 2000L, n_m3_worlds = 100L, n_check = 1000L, per_batch = 100L),
    prod = list(n_reps = 10000L, n_m3_worlds = 200L, n_check = 2000L, per_batch = 250L),
    stop("CO_EVO_RUN_MODE must be 'dev', 'test' or 'prod'.")
  )
}

#' World seeds of one batch
batch_seeds <- function(batch, per_batch = WORLDS_PER_BATCH) {
  SEED_OFFSET + (batch - 1L) * per_batch + seq_len(per_batch)
}

#' The 2 x 2 x 2 factorial cells, labelled S1 S2 S3 ("000" is S0)
factorial_cells <- function() {
  tidyr::expand_grid(s1 = 0:1, s2 = 0:1, s3 = 0:1) |>
    dplyr::mutate(
      variant    = paste0(s1, s2, s3),
      delta      = s1 * BASE_DELTA,
      debt_limit = s2 * BASE_DEBT,
      s3_on      = s3 == 1L,
      theta      = BASE_THETA,
      entrant    = "redraw"
    ) |>
    dplyr::select(variant, delta, debt_limit, s3_on, theta, entrant)
}

#' Sensitivity variants that are not already factorial cells
sensitivity_variants <- function() {
  tibble::tribble(
    ~variant,       ~delta, ~debt_limit, ~s3_on, ~theta,
    "delta_0.05",   0.05,   0L,          FALSE,  BASE_THETA,
    "delta_0.20",   0.20,   0L,          FALSE,  BASE_THETA,
    "debt_1",       0,      1L,          FALSE,  BASE_THETA,
    "debt_5",       0,      5L,          FALSE,  BASE_THETA,
    "theta_1/(2F)", 0,      0L,          TRUE,   BASE_THETA / 2
  ) |>
    dplyr::mutate(entrant = "redraw")
}

#' Cell 001 with inherited instead of redrawn entrant propensities (open D-7)
d7_variant <- function() {
  factorial_cells() |>
    dplyr::filter(variant == "001") |>
    dplyr::mutate(variant = "001_inherit", entrant = "inherit")
}

#' Cross variants, scenarios and seed batches into one row per branch
build_grid <- function(variants, scenarios, n_reps, per_batch = WORLDS_PER_BATCH) {
  if (n_reps %% per_batch != 0L) {
    stop("n_reps must be a multiple of per_batch.")
  }
  tidyr::expand_grid(
    batch    = seq_len(n_reps %/% per_batch),
    scenario = scenarios,
    variants
  ) |>
    dplyr::mutate(per_batch = as.integer(per_batch))
}

#' Main experiments: one row per (scenario, seed batch); each branch runs all 8
#' factorial cells on the same worlds, so paired differences are formed inside it
build_block_grid <- function(scenarios, n_reps, per_batch = WORLDS_PER_BATCH) {
  if (n_reps %% per_batch != 0L) {
    stop("n_reps must be a multiple of per_batch.")
  }
  tidyr::expand_grid(batch = seq_len(n_reps %/% per_batch), scenario = scenarios) |>
    dplyr::mutate(per_batch = as.integer(per_batch))
}

#' The factorial cells of a block grid, one row per (scenario, batch, cell)
block_cells <- function(grid) {
  tidyr::expand_grid(grid, factorial_cells())
}

#' M-3 grid: one row per (variant, regime, world batch of 10)
build_m3_grid <- function(n_worlds) {
  tidyr::expand_grid(
    m3_batch = seq_len(n_worlds %/% 10L),
    scenario = EXP1_SCENARIOS,
    factorial_cells() |> dplyr::filter(variant %in% c("000", "100", "010", "001"))
  )
}

#' Simulation configuration for one design row
row_config <- function(row) {
  is_exp2 <- row$scenario %in% EXP2_SCENARIOS
  extra   <- if (row$s3_on) list() else list(fixed_p_c = 0)
  if (is_exp2) {
    make_sim_config(
      T_periods               = 120L,
      transitions             = as.integer(strsplit(row$scenario, "-")[[1]]),
      allow_entry             = TRUE,
      delta                   = row$delta,
      debt_limit              = row$debt_limit,
      theta                   = row$theta,
      entrant_propensity_mode = row$entrant,
      extra                   = extra
    )
  } else {
    make_sim_config(
      T_periods  = 30L,
      regime     = row$scenario,
      delta      = row$delta,
      debt_limit = row$debt_limit,
      theta      = row$theta,
      extra      = extra
    )
  }
}
