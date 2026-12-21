# ==============================================================================
# tests/test_fast_checks.R
# C++ engine options used by the review checks: the exit pool leaves the run
# unchanged, and the two fast checks reproduce the slow ones exactly
# ==============================================================================
# Run from the project root: Rscript tests/test_fast_checks.R
suppressMessages(pacman::p_load(dplyr, tibble, tidyr))
for (f in c("R/core_rng.R", "R/core_landscape.R", "R/core_observer.R", "R/core_engine.R",
            "R/ext_noise.R", "R/ext_debt.R", "R/ext_coopt.R", "R/fast_engine.R",
            "R/pipe_design.R", "R/pipe_simulate.R", "R/pipe_aggregate.R",
            "R/pipe_checks.R", "R/pipe_checks_fast.R")) {
  source(f)
}

n_pass <- 0L
assert_true <- function(ok, what) {
  if (!isTRUE(ok)) stop("FAILED: ", what, call. = FALSE)
  n_pass <<- n_pass + 1L
}
t0 <- Sys.time()

# build_fast_engine() takes a folder relative to the project root
lib <- build_fast_engine("src/coev_engine.cpp", out_dir = "_cpp_build")
sym <- fast_engine_symbol(lib)

cat("1. exit_pool = TRUE adds the pool and leaves the run unchanged\n")
cells <- factorial_cells()
drop_pool <- function(x) {
  attr(x, "exit_pool") <- NULL
  x
}
for (sc in c(EXP1_SCENARIOS, EXP2_SCENARIOS)) {
  for (v in cells$variant) {
    row <- dplyr::filter(cells, variant == v) |> dplyr::mutate(scenario = sc, batch = 1L, per_batch = 1L)
    cfg <- row_config(row)
    for (s in SEED_OFFSET + 1:4) {
      off <- run_world_fast(s, cfg, symbol = sym)
      on  <- run_world_fast(s, cfg, exit_pool = TRUE, symbol = sym)
      pool <- attr(on, "exit_pool")
      assert_true(is.null(attr(off, "exit_pool")) && is.data.frame(pool) &&
                    nrow(pool) == cfg$T_periods && all(pool$n_eligible_superior <= pool$n_eligible),
                  sprintf("pool shape %s %s %d", sc, v, s))
      assert_true(identical(off, drop_pool(on)), sprintf("plain run %s %s %d", sc, v, s))
      # The debt tracker is an environment: compare its log, as tests/test_fast.R does
      a <- run_world_fast(s, cfg, record = TRUE, symbol = sym)
      b <- run_world_fast(s, cfg, record = TRUE, exit_pool = TRUE, symbol = sym)
      assert_true(identical(a$run, b$run) && identical(a$accuracy, b$accuracy) &&
                    identical(debt_tracker_log(a$debt_tracker), debt_tracker_log(b$debt_tracker)),
                  sprintf("recorded run %s %s %d", sc, v, s))
    }
  }
}
cat("  [PASS] all 8 cells x 8 scenarios x 4 worlds\n")

cat("2. benchmark_exits_fast() == benchmark_exits()\n")
bench_rows <- build_grid(dplyr::filter(cells, variant %in% c("000", "100", "010")),
                         c(EXP1_SCENARIOS, EXP2_SCENARIOS), 10L, 10L)
for (i in seq_len(nrow(bench_rows))) {
  slow <- benchmark_exits(bench_rows[i, ], TRUE, lib)
  fast <- benchmark_exits_fast(bench_rows[i, ], TRUE, lib)
  assert_true(identical(slow, fast), sprintf("benchmark row %d (%s %s)", i,
                                             bench_rows$scenario[i], bench_rows$variant[i]))
}
cat(sprintf("  [PASS] %d rows x 10 worlds\n", nrow(bench_rows)))

cat("3. Frozen M-3 replays: C++ == R core (whole result)\n")
for (sc in c("1/F", "1.0")) {
  for (v in c("000", "100")) {
    row <- dplyr::filter(cells, variant == v) |> dplyr::mutate(scenario = sc, batch = 1L, per_batch = 1L)
    cfg <- row_config(row)
    hooks <- if (row$delta > 0) make_s1_hooks() else NULL
    for (s in SEED_OFFSET + 1:3) {
      rs <- 1000000L + (s - SEED_OFFSET) * 1000L + 1:3
      slow <- run_m3_replays(world_seed = s, config = cfg, hooks = hooks, freeze_init_1bit = TRUE,
                             replay_seeds = rs)
      fast <- run_m3_replays_fast(world_seed = s, config = cfg, freeze_init_1bit = TRUE,
                                  replay_seeds = rs, symbol = sym)
      assert_true(identical(slow, fast), sprintf("frozen M-3 %s %s %d", sc, v, s))
    }
  }
}
cat("  [PASS] 2 scenarios x 2 variants x 3 worlds x 3 replays\n")

cat(sprintf("\nALL FAST-CHECK TESTS PASSED (%d assertions, 0 failures, %.0f seconds)\n", n_pass,
            as.numeric(difftime(Sys.time(), t0, units = "secs"))))
