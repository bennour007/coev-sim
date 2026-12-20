# ==============================================================================
# R/pipe_simulate.R
# Pipeline Simulation Steps: Verification Gate, World Batches, M-3 Replays
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.

#' Run one verification suite in a fresh R process and parse its verdict
run_test_suite <- function(suite_file, code_files) {
  # `code_files` is an argument only so that code changes re-run the suites
  log <- suppressWarnings(
    system2("Rscript", suite_file, stdout = TRUE, stderr = TRUE, env = "TEST_CORES=3")
  )
  status  <- attr(log, "status")
  verdict <- grep("^ALL .*PASSED", log, value = TRUE)
  passed  <- is.null(status) && length(verdict) == 1L
  nums    <- if (passed) {
    as.numeric(regmatches(verdict, gregexpr("[0-9]+\\.?[0-9]*(?= (assertions|failures|seconds))",
                                            verdict, perl = TRUE))[[1]])
  } else {
    rep(NA_real_, 3L)
  }
  tibble::tibble(
    suite      = basename(suite_file),
    passed     = passed,
    assertions = nums[1],
    failures   = nums[2],
    seconds    = nums[3],
    log        = list(as.character(log))
  )
}

#' Stop the pipeline unless every suite passed
check_gate <- function(test_results) {
  if (nrow(test_results) != 5L || !all(test_results$passed)) {
    failed <- test_results$suite[!test_results$passed]
    stop("Verification gate failed: ", paste(failed, collapse = ", "))
  }
  TRUE
}

#' Simulate one world and reduce it to one summary row and T period rows
simulate_world <- function(seed, cfg, symbol) {
  rec <- run_world_fast(seed, cfg, record = TRUE, symbol = symbol)
  run <- rec$run
  pm  <- run$period_metrics
  ob  <- run$observer
  t_n <- cfg$T_periods

  debt <- if (cfg$debt_limit > 0L) debt_diagnostics(run, rec$debt_tracker) else NULL
  ren  <- ob$renewal_df$renewed
  ren[is.na(ob$renewal_df$pre_leader_id)] <- NA

  world <- tibble::tibble(
    seed                 = seed,
    n_firms_T            = pm$n_firms[t_n],
    modularity_T         = pm$modularity[t_n],
    components_T         = pm$components[t_n],
    leader_share_T       = pm$leader_share[t_n],
    total_sales          = sum(pm$total_sales),
    killed_superior_rate = ob$summary$killed_superior_rate,
    best_ever_killed     = ob$summary$best_ever_killed,
    mean_active_gap      = ob$summary$mean_active_gap,
    final_active_gap     = ob$summary$final_active_gap,
    mean_hist_regret     = ob$summary$mean_hist_regret,
    final_hist_regret    = ob$summary$final_hist_regret,
    leader_quality_T     = ob$period_df$leader_W_bar[t_n],
    renewal_rate         = ob$summary$incumbent_renewal_rate / 100,
    renewed_1            = as.numeric(ren[1]),
    renewed_2            = as.numeric(ren[2]),
    renewed_3            = as.numeric(ren[3]),
    n_exited             = ob$summary$n_exited,
    choice_accuracy      = rec$accuracy,
    paid_tries           = sum(pm$paid_tries),
    add_accepted         = sum(pm$add_accepted),
    coopt_tries          = sum(pm$coopt_tries),
    coopt_accepted       = sum(pm$coopt_accepted),
    n_firms_ever         = nrow(run$firms_summary),
    n_used_debt          = if (is.null(debt)) 0L else sum(debt$used_debt),
    n_recovered          = if (is.null(debt)) 0L else sum(debt$recovered),
    n_rescued            = if (is.null(debt)) 0L else sum(debt$rescued),
    # Audit fields: CRN alignment and stream hygiene across cells
    audit_consumers      = sum(run$consumers$W_thresh),
    audit_sales_t1       = pm$total_sales[1],
    audit_coopt_stream   = run$rng_snapshot$counts[["search_coopt"]],
    audit_entry_stream   = run$rng_snapshot$counts[["entry"]],
    audit_min_resources  = min(run$firms_summary$min_resources)
  )

  period <- tibble::tibble(
    seed           = seed,
    t              = pm$t,
    n_firms        = pm$n_firms,
    modularity     = pm$modularity,
    leader_share   = pm$leader_share,
    active_gap     = ob$period_df$active_gap,
    hist_regret    = ob$period_df$hist_regret,
    mean_p_c       = ob$period_df$mean_p_c,
    paid_tries     = pm$paid_tries,
    coopt_tries    = pm$coopt_tries,
    add_accepted   = pm$add_accepted,
    coopt_accepted = pm$coopt_accepted
  )
  list(world = world, period = period)
}

#' Simulate one design row (one variant, scenario and seed batch)
simulate_batch <- function(row, gate, engine_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  cfg  <- row_config(row)
  sims <- lapply(batch_seeds(row$batch), simulate_world, cfg = cfg,
                 symbol = fast_engine_symbol(engine_lib))
  tag  <- function(part) {
    dplyr::bind_rows(lapply(sims, `[[`, part)) |>
      dplyr::mutate(scenario = row$scenario, variant = row$variant, .before = 1)
  }
  list(world = tag("world"), period = tag("period"))
}

#' Stack one part ("world" or "period") of all simulated batches
stack_part <- function(batches, part) {
  dplyr::bind_rows(lapply(batches, `[[`, part))
}

#' M-3 fixed-I replays for one design row (10 worlds, 10 replays each)
simulate_m3 <- function(row, gate, engine_lib, n_replays = 10L) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  cfg   <- row_config(row)
  seeds <- SEED_OFFSET + (row$m3_batch - 1L) * 10L + seq_len(10L)
  # Replay seeds are set here because the core default overflows 32-bit integers
  # for world seeds above 21474
  lapply(seeds, function(s) {
    run_m3_replays_fast(
      world_seed   = s,
      replay_seeds = 1000000L + (s - SEED_OFFSET) * 1000L + seq_len(n_replays),
      config       = cfg,
      symbol       = fast_engine_symbol(engine_lib)
    )$summary
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(scenario = row$scenario, variant = row$variant, .before = 1)
}

#' Who held the best-ever quality in the original model (S0)?
#'
#' Replays the S0 worlds and classifies the firm with the highest average quality
#' seen up to T: the final leader itself, another living firm, or an exited firm.
trace_best_ever <- function(grid, gate, engine_lib) {
  stopifnot(isTRUE(gate))
  symbol <- fast_engine_symbol(engine_lib)
  rows   <- dplyr::filter(grid, variant == "000")
  lapply(seq_len(nrow(rows)), function(i) {
    cfg <- row_config(rows[i, ])
    lapply(batch_seeds(rows$batch[i]), function(s) {
      ob     <- run_world_fast(s, cfg, symbol = symbol)$observer
      firm   <- ob$firm_df[which.max(ob$firm_df$peak_W_bar), ]
      leader <- ob$period_df$leader_id[cfg$T_periods]
      tibble::tibble(
        scenario = rows$scenario[i],
        seed     = s,
        regret   = ob$summary$final_hist_regret,
        holder   = if (firm$firm_id == leader) "leader" else if (firm$alive_end) "alive" else "exited"
      )
    })
  }) |>
    dplyr::bind_rows()
}
