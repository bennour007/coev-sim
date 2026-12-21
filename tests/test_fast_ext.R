# ==============================================================================
# tests/test_fast_ext.R
# Extended C++ engine: identical to the main engine when its switches are off,
# and the two fast checks reproduce the slow ones exactly
# ==============================================================================
# Run from the project root: Rscript tests/test_fast_ext.R
suppressMessages(pacman::p_load(dplyr, tibble, tidyr))
for (f in c("R/core_rng.R", "R/core_landscape.R", "R/core_observer.R", "R/core_engine.R",
            "R/ext_noise.R", "R/ext_debt.R", "R/ext_coopt.R", "R/fast_engine.R",
            "R/fast_engine_ext.R", "R/pipe_design.R", "R/pipe_simulate.R",
            "R/pipe_aggregate.R", "R/pipe_checks.R", "R/pipe_checks_ext.R")) {
  source(f)
}

n_pass <- 0L
assert_true <- function(ok, what) {
  if (!isTRUE(ok)) stop("FAILED: ", what, call. = FALSE)
  n_pass <<- n_pass + 1L
}
t0 <- Sys.time()

# build_fast_engine() takes a folder relative to the project root
out_dir <- "_cpp_build"
lib     <- build_fast_engine("src/coev_engine.cpp", out_dir = out_dir)
lib_ext <- build_fast_engine_ext(out_dir = out_dir)
sym     <- fast_engine_symbol(lib)
sym_ext <- fast_engine_symbol(lib_ext)

cat("1. Switches off: identical() to the main engine\n")
cells <- factorial_cells()
for (sc in c(EXP1_SCENARIOS, EXP2_SCENARIOS)) {
  for (v in cells$variant) {
    row <- dplyr::filter(cells, variant == v) |> dplyr::mutate(scenario = sc, batch = 1L, per_batch = 1L)
    cfg <- row_config(row)
    for (s in SEED_OFFSET + 1:4) {
      assert_true(identical(run_world_fast(s, cfg, symbol = sym),
                            run_world_ext(s, cfg, symbol = sym_ext)),
                  sprintf("plain run %s %s %d", sc, v, s))
      # The debt tracker is an environment: compare its log, as tests/test_fast.R does
      a <- run_world_fast(s, cfg, record = TRUE, symbol = sym)
      b <- run_world_ext(s, cfg, record = TRUE, symbol = sym_ext)
      assert_true(identical(a$run, b$run) && identical(a$accuracy, b$accuracy) &&
                    identical(debt_tracker_log(a$debt_tracker), debt_tracker_log(b$debt_tracker)),
                  sprintf("recorded run %s %s %d", sc, v, s))
    }
  }
}
cat("  [PASS] all 8 cells x 8 scenarios x 4 worlds\n")

cat("2. Exit pool on: the run itself is unchanged\n")
row <- dplyr::filter(cells, variant == "111") |> dplyr::mutate(scenario = "30-60-90", batch = 1L, per_batch = 1L)
cfg <- row_config(row)
for (s in SEED_OFFSET + 1:10) {
  r <- run_world_ext(s, cfg, exit_pool = TRUE, symbol = sym_ext)
  assert_true(!is.null(attr(r, "exit_pool")), "pool returned")
  attr(r, "exit_pool") <- NULL
  assert_true(identical(r, run_world_fast(s, cfg, symbol = sym)), "pool does not change the run")
}
cat("  [PASS]\n")

cat("3. benchmark_exits_fast() == benchmark_exits()\n")
bench_rows <- build_grid(dplyr::filter(cells, variant %in% c("000", "100", "010")),
                         c(EXP1_SCENARIOS, EXP2_SCENARIOS), 10L, 10L)
for (i in seq_len(nrow(bench_rows))) {
  slow <- benchmark_exits(bench_rows[i, ], TRUE, lib)
  fast <- benchmark_exits_fast(bench_rows[i, ], TRUE, lib_ext)
  assert_true(identical(slow, fast), sprintf("benchmark row %d (%s %s)", i,
                                             bench_rows$scenario[i], bench_rows$variant[i]))
}
cat(sprintf("  [PASS] %d rows x 10 worlds\n", nrow(bench_rows)))

cat("4. Frozen M-3 replays: C++ == R core (whole result)\n")
for (sc in c("1/F", "1.0")) {
  for (v in c("000", "100")) {
    row <- dplyr::filter(cells, variant == v) |> dplyr::mutate(scenario = sc, batch = 1L, per_batch = 1L)
    cfg <- row_config(row)
    hooks <- if (row$delta > 0) make_s1_hooks() else NULL
    for (s in SEED_OFFSET + 1:3) {
      rs <- 1000000L + (s - SEED_OFFSET) * 1000L + 1:3
      slow <- run_m3_replays(world_seed = s, config = cfg, hooks = hooks, freeze_init_1bit = TRUE,
                             replay_seeds = rs)
      fast <- run_m3_replays_ext(world_seed = s, config = cfg, freeze_init_1bit = TRUE,
                                 replay_seeds = rs, symbol = sym_ext)
      assert_true(identical(slow, fast), sprintf("frozen M-3 %s %s %d", sc, v, s))
    }
  }
}
cat("  [PASS] 2 scenarios x 2 variants x 3 worlds x 3 replays\n")

cat(sprintf("\nALL EXTENDED-ENGINE CHECKS PASSED (%d assertions, 0 failures, %.0f seconds)\n", n_pass,
            as.numeric(difftime(Sys.time(), t0, units = "secs"))))
