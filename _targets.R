# ==============================================================================
# _targets.R
# Pipeline: 2 x 2 x 2 factorial of choice noise (S1), search debt (S2) and
# co-option (S3) on the Frenken & Romagnoli (2026) model
# ==============================================================================
# Run mode : CO_EVO_RUN_MODE=dev (200 worlds, default) or prod (10,000 worlds,
#            as in the paper; review checks at 2,000)
# Store    : _targets_coev (set in _targets.yaml)
# Previous investor pipeline: git tag `pre-t5-pipeline`, store `_targets`
# ==============================================================================

library(targets)

# Always list files explicitly. R/ contains standalone scripts that start
# simulations when sourced, so never point tar_source() at the whole folder.
CODE_FILES <- c(
  "R/core_rng.R", "R/core_landscape.R", "R/core_observer.R", "R/core_engine.R",
  "R/ext_noise.R", "R/ext_debt.R", "R/ext_coopt.R"
)
FAST_FILES <- c("R/fast_engine.R", "src/coev_engine.cpp")
# Extended engine for two review checks: a patch on a copy of the engine, so
# src/coev_engine.cpp (and every simulation built on it) stays untouched
FAST_EXT_FILES <- c("R/fast_engine_ext.R", "src/coev_engine_ext.diff")
PIPE_FILES <- c("R/pipe_design.R", "R/pipe_simulate.R", "R/pipe_aggregate.R",
                "R/pipe_checks.R", "R/pipe_checks_ext.R", "R/paper_compare.R")
tar_source(c(CODE_FILES, "R/fast_engine.R", "R/fast_engine_ext.R", PIPE_FILES))

RUN_MODE <- Sys.getenv("CO_EVO_RUN_MODE", unset = "dev")
REPS     <- run_mode_reps(RUN_MODE)

# One thread per worker: the matrices are small and workers fill the cores
Sys.setenv(OPENBLAS_NUM_THREADS = "1", OMP_NUM_THREADS = "1")
n_workers <- as.integer(Sys.getenv(
  "CO_EVO_WORKERS",
  unset = as.character(max(1L, min(12L, parallel::detectCores() - 4L)))
))

tar_option_set(
  packages           = c("dplyr", "tidyr", "tibble"),
  controller         = crew::crew_controller_local(workers = n_workers, seconds_idle = 60),
  format             = "qs",
  storage            = "worker",
  retrieval          = "worker",
  memory             = "transient",
  garbage_collection = TRUE
)

list(
  # ---- 1. Verification gate: nothing is simulated unless all suites pass ----
  tar_target(code_files, CODE_FILES, format = "file", deployment = "main"),
  tar_target(
    suite_files,
    c("tests/test_g0.R", "tests/test_s1.R", "tests/test_s2.R", "tests/test_s3.R"),
    format = "file", deployment = "main"
  ),
  tar_target(suite_names, suite_files, deployment = "main"),
  tar_target(tar_tests, run_test_suite(suite_names, c(code_files, suite_files)), pattern = map(suite_names)),

  # The C++ engine must reproduce the R core exactly before it is used
  tar_target(fast_files, FAST_FILES, format = "file", deployment = "main"),
  tar_target(engine_lib, build_fast_engine(fast_files[2]), format = "file", deployment = "main"),
  tar_target(fast_suite, "tests/test_fast.R", format = "file", deployment = "main"),
  tar_target(tar_test_fast, run_test_suite(fast_suite, c(code_files, fast_files, engine_lib))),
  tar_target(gate, check_gate(bind_rows(tar_tests, tar_test_fast)), deployment = "main"),

  # The extended engine must equal the main engine with its switches off, and
  # the fast checks must equal the slow ones, before they are used
  tar_target(fast_ext_files, FAST_EXT_FILES, format = "file", deployment = "main"),
  tar_target(engine_ext_lib, build_fast_engine_ext(fast_files[2], fast_ext_files[2]),
             format = "file", deployment = "main"),
  tar_target(fast_ext_suite, "tests/test_fast_ext.R", format = "file", deployment = "main"),
  tar_target(
    tar_test_fast_ext,
    run_test_suite(fast_ext_suite, c(code_files, fast_files, fast_ext_files, engine_ext_lib))
  ),
  tar_target(gate_ext, check_gate_ext(gate, tar_test_fast_ext), deployment = "main"),

  # ---- 2. Full factorial: Exp 1 (5 regimes) and Exp 2 (3 schedules) ----
  # One branch = one batch of worlds in one scenario, run through all 8 cells
  tar_target(exp1_grid, build_block_grid(EXP1_SCENARIOS, REPS$n_reps, REPS$per_batch),
             deployment = "main"),
  tar_target(exp2_grid, build_block_grid(EXP2_SCENARIOS, REPS$n_reps, REPS$per_batch),
             deployment = "main"),
  tar_target(exp1_sim, simulate_block(exp1_grid, gate, engine_lib), pattern = map(exp1_grid), iteration = "list"),
  tar_target(exp2_sim, simulate_block(exp2_grid, gate, engine_lib), pattern = map(exp2_grid), iteration = "list"),

  # ---- 3. One-at-a-time sensitivity and the open D-7 comparison ----
  tar_target(
    sens_grid,
    build_grid(sensitivity_variants(), c(EXP1_SCENARIOS, "30-60-90"), REPS$n_reps, REPS$per_batch),
    deployment = "main"
  ),
  tar_target(d7_grid, build_grid(d7_variant(), EXP2_SCENARIOS, REPS$n_reps, REPS$per_batch),
             deployment = "main"),
  tar_target(sens_sim, simulate_batch(sens_grid, gate, engine_lib), pattern = map(sens_grid), iteration = "list"),
  tar_target(d7_sim, simulate_batch(d7_grid, gate, engine_lib), pattern = map(d7_grid), iteration = "list"),

  # ---- 4. M-3 fixed-I replays (exploratory, open) ----
  tar_target(m3_grid, build_m3_grid(REPS$n_m3_worlds), deployment = "main"),
  tar_target(m3_sim, simulate_m3(m3_grid, gate, engine_lib), pattern = map(m3_grid)),
  tar_target(m3_summary, summarise_m3(m3_sim)),

  # ---- 5. World table and period statistics, with integrity audit ----
  # Period data are kept as per-batch sums (n, sum, sum of squares): raw rows
  # for 10,000 worlds x 120 periods would not fit in memory
  tar_target(exp_world, bind_rows(stack_part(exp1_sim, "world"), stack_part(exp2_sim, "world"))),
  tar_target(exp_pstats, bind_rows(stack_part(exp1_sim, "pstats"), stack_part(exp2_sim, "pstats"))),
  tar_target(exp_dstats, bind_rows(stack_part(exp1_sim, "dstats"), stack_part(exp2_sim, "dstats"))),
  tar_target(
    world_audit,
    audit_worlds(exp_world, block_cells(bind_rows(exp1_grid, exp2_grid)), REPS$n_reps)
  ),
  tar_target(missing_values, count_missing(exp_world)),

  # ---- 6. Cell means, paired differences and factorial contrasts ----
  # The world-level summaries hold a few GB each at 10,000 worlds; running them
  # one at a time in the main process keeps peak memory bounded
  tar_target(cell_means, summarise_cells(exp_world), deployment = "main"),
  tar_target(cell_diffs, paired_diffs(exp_world), deployment = "main"),
  tar_target(contrasts, factorial_contrasts(exp_world), deployment = "main"),
  tar_target(period_means, stats_to_ci(exp_pstats)),
  tar_target(period_diffs, stats_to_ci(exp_dstats)),
  tar_target(
    coopt_share,
    coopt_share_from_stats(filter(exp_pstats, variant == "001", scenario %in% EXP2_SCENARIOS))
  ),

  # Sensitivity variants and the matching factorial cells, all against S0
  tar_target(
    sens_diffs,
    {
      cells <- filter(exp_world, variant %in% c("000", "100", "010", "001"),
                      scenario %in% unique(sens_grid$scenario))
      paired_diffs(bind_rows(cells, stack_part(sens_sim, "world")))
    },
    deployment = "main"
  ),

  # D-7: inherit minus redraw, per world and per period
  tar_target(
    d7_diffs,
    paired_diffs(
      bind_rows(filter(exp_world, variant == "001", scenario %in% EXP2_SCENARIOS),
                stack_part(d7_sim, "world")),
      ref = "001"
    )
  ),
  tar_target(
    d7_period,
    bind_rows(filter(exp_pstats, variant == "001", scenario %in% EXP2_SCENARIOS),
              stack_part(d7_sim, "pstats")) |>
      filter(metric %in% c("mean_p_c", "modularity", "n_firms")) |>
      stats_to_ci()
  ),

  # Checks on how two selection measures may be read
  tar_target(best_ever_holder, trace_best_ever(bind_rows(exp1_grid, exp2_grid), gate, engine_lib)),

  # Our S0 baseline against the values read from the published figures
  tar_target(scorecard, replication_scorecard(period_means)),
  tar_target(survivors, survivor_distribution(exp_world)),
  tar_target(killed_given_exits, killed_rate_given_exits(exp_world), deployment = "main"),
  tar_target(debt_path, debt_example(gate, engine_lib)),

  # ---- 7. Report: reads the tables above with tar_read(), simulates nothing ----
  tar_target(report_files, c("report.qmd", "R/pipe_plots.R", "R/paper_compare.R", PAPER_FIGURES),
             format = "file", deployment = "main"),
  tar_target(
    report,
    {
      # Listed so that the report is rebuilt whenever one of its inputs changes
      list(cell_means, cell_diffs, contrasts, period_means, period_diffs, sens_diffs, d7_diffs,
           d7_period, coopt_share, m3_summary, m3_sim, tar_tests, tar_test_fast, world_audit,
           best_ever_holder, killed_given_exits, scorecard, survivors, debt_path)
      quarto::quarto_render(report_files[1], quiet = TRUE)
      "report.html"
    },
    format = "file", deployment = "main"
  ),

  # ---- 8. Review follow-up: extra checks, core model and locked measures unchanged ----
  tar_target(chk_grid, checks_grid(REPS$n_check), deployment = "main"),
  tar_target(chk_sim, simulate_checks(chk_grid, gate, engine_lib), pattern = map(chk_grid)),
  tar_target(chk_world, assert_matches_store(chk_sim, exp_world)),
  tar_target(slow_exit_test, survival_test(chk_world, SLOW_EXIT)),
  tar_target(no_exit_test, survival_test(chk_world, NO_EXIT)),
  tar_target(tie_test, tie_probe_test(chk_world)),
  tar_target(
    bench_grid,
    build_grid(filter(factorial_cells(), variant %in% c("000", "100", "010")),
               c(EXP1_SCENARIOS, EXP2_SCENARIOS), REPS$n_check, REPS$per_batch),
    deployment = "main"
  ),
  # One run per world on the extended engine (was one run per exit period)
  tar_target(bench_sim, benchmark_exits_fast(bench_grid, gate_ext, engine_ext_lib),
             pattern = map(bench_grid)),
  tar_target(bench_summary, summarise_benchmark(bench_sim)),
  tar_target(bench_effects, benchmark_effects(bench_sim)),
  tar_target(m3_frozen_grid, filter(m3_grid, variant %in% c("000", "100")), deployment = "main"),
  # Frozen replays in C++ on the extended engine (was the R core)
  tar_target(m3_frozen_sim, simulate_m3_frozen_fast(m3_frozen_grid, gate_ext, engine_ext_lib),
             pattern = map(m3_frozen_grid)),
  tar_target(m3_frozen, compare_frozen(filter(m3_sim, variant %in% c("000", "100")), m3_frozen_sim)),
  tar_target(m3_lottery, lottery_entropy()),
  tar_target(phase_effects, phase_end_effects(period_diffs)),

  # Reassessment report: reads the tables above, simulates nothing
  tar_target(next_steps_files, c("next_steps.qmd", "R/next_plots.R", "R/pipe_plots.R"),
             format = "file", deployment = "main"),
  tar_target(
    next_steps,
    {
      list(cell_means, cell_diffs, phase_effects, slow_exit_test, no_exit_test, tie_test,
           bench_summary, bench_effects, m3_frozen, m3_lottery, chk_world)
      quarto::quarto_render(next_steps_files[1], quiet = TRUE)
      "next_steps.html"
    },
    format = "file", deployment = "main"
  )
)
