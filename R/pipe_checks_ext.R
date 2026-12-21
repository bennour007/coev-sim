# ==============================================================================
# R/pipe_checks_ext.R
# Fast Versions of Two Review Checks (extended C++ engine)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/pipe_checks.R, R/fast_engine_ext.R
#
# benchmark_exits_fast()    = benchmark_exits(), one run per world instead of
#                             one run per exit period
# simulate_m3_frozen_fast() = simulate_m3_frozen(), in C++ instead of the R core
# Both return identical() results to the originals (tests/test_fast_ext.R).
# ==============================================================================

#' Killed-superior rate against random exit, one run per world
#'
#' The extended engine counts, in each period, the firms that could have exited
#' (on the market for at least the exit threshold) and how many were ever
#' superior. Per exit period the random rate is n_exits x the superior share of
#' that pool, computed with the same R operations as benchmark_exits().
benchmark_exits_fast <- function(row, gate, engine_ext_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  cfg    <- row_config(row)
  symbol <- fast_engine_symbol(engine_ext_lib)
  lapply(batch_seeds(row$batch, row$per_batch), function(s) {
    run   <- run_world_ext(s, cfg, exit_pool = TRUE, symbol = symbol)
    ob    <- run$observer
    pool  <- attr(run, "exit_pool")
    gone  <- ob$firm_df[ob$firm_df$exited, ]
    times <- sort(unique(gone$exit_t))
    if (length(times) == 0L) {
      return(NULL)
    }
    fs <- run$firms_summary
    by_t <- lapply(times, function(t) {
      ex  <- !is.na(fs$exit_t) & fs$exit_t == t
      # Every exiting firm must have been in the pool
      stopifnot(all(t - fs$birth_t[ex] >= cfg$exit_threshold))
      # For a firm exiting at t, "ever superior" up to t is its final flag
      sup <- ob$firm_df$killed_superior_ever[ex]
      n_el <- pool$n_eligible[t]
      n_su <- pool$n_eligible_superior[t]
      # mean() of the pool's logical vector, as in benchmark_exits()
      c(n = sum(ex), obs = sum(sup),
        rnd = sum(ex) * mean(rep.int(c(TRUE, FALSE), c(n_su, n_el - n_su))))
    })
    tot <- Reduce(`+`, by_t)
    stopifnot(isTRUE(all.equal(tot[["obs"]] / tot[["n"]], ob$summary$killed_superior_rate)))
    lead_w <- ob$period_df$leader_W_bar[gone$exit_t]
    tibble::tibble(
      scenario = row$scenario, variant = row$variant, seed = s,
      observed = tot[["obs"]] / tot[["n"]],
      random   = tot[["rnd"]] / tot[["n"]],
      better_than_leader = mean(gone$exit_W_bar > lead_w)
    )
  }) |>
    dplyr::bind_rows()
}

#' M-3 replays with the hidden starting design frozen, in C++
simulate_m3_frozen_fast <- function(row, gate, engine_ext_lib, n_replays = 10L) {
  stopifnot(isTRUE(gate), nrow(row) == 1L, row$variant %in% c("000", "100"))
  cfg    <- row_config(row)
  symbol <- fast_engine_symbol(engine_ext_lib)
  lapply(SEED_OFFSET + (row$m3_batch - 1L) * 10L + seq_len(10L), function(s) {
    run_m3_replays_ext(
      world_seed = s, config = cfg, freeze_init_1bit = TRUE,
      replay_seeds = 1000000L + (s - SEED_OFFSET) * 1000L + seq_len(n_replays),
      symbol = symbol
    )$summary
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(scenario = row$scenario, variant = row$variant, .before = 1)
}

#' Gate for the extended engine: the main gate plus tests/test_fast_ext.R
check_gate_ext <- function(gate, ext_result) {
  if (!isTRUE(gate) || nrow(ext_result) != 1L || !isTRUE(ext_result$passed)) {
    stop("Extended-engine gate failed: ", ext_result$suite)
  }
  TRUE
}
