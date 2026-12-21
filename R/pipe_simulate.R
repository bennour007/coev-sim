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
check_gate <- function(test_results, n_suites = 5L) {
  if (nrow(test_results) != n_suites || !all(test_results$passed)) {
    failed <- test_results$suite[!test_results$passed]
    stop("Verification gate failed: ", paste(failed, collapse = ", "))
  }
  TRUE
}

#' Simulate one world and reduce it to one summary row and T period rows
#'
#' Returns plain named lists of columns, not tibbles: building two tibbles per
#' world was about half of an Exp 1 world's time. `simulate_cell()` binds the
#' lists of all its worlds into one tibble with `bind_columns()`.
simulate_world <- function(seed, cfg, symbol) {
  rec <- run_world_fast(seed, cfg, record = TRUE, symbol = symbol)
  run <- rec$run
  pm  <- run$period_metrics
  ob  <- run$observer
  t_n <- cfg$T_periods

  debt <- if (cfg$debt_limit > 0L) debt_diagnostics(run, rec$debt_tracker) else NULL
  ren  <- ob$renewal_df$renewed
  ren[is.na(ob$renewal_df$pre_leader_id)] <- NA

  world <- list(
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

  # Entry happens at the end of a period, and only if something was sold
  entrants <- if (isTRUE(cfg$allow_entry)) cfg$n_entrants * (pm$total_sales > 0L) else 0L

  period <- list(
    seed           = rep(seed, length(pm$t)),
    t              = pm$t,
    n_firms        = pm$n_firms,
    # Two other ways to read the paper's measures (open issues O7 and O10)
    n_firms_entry  = pm$n_firms + entrants,
    modularity     = pm$modularity,
    leader_share   = pm$leader_share,
    leader_share_all = pm$leader_share * pm$total_sales / cfg$I_cons,
    # Series of the paper's Figures 4 and 5
    resources      = pm$resources,
    components     = pm$components,
    # Fig 5A is for "firms that successfully innovate in every period"; for
    # them, attempts since the last success equal attempts within the period
    attempts       = pm$attempts_uncensored,
    attempts_within = pm$attempts_within_period,
    new_pleio      = pm$new_pleio,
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

# Period metrics compared between cells world by world
PERIOD_DIFF_METRICS <- c("n_firms", "modularity", "leader_share", "active_gap", "hist_regret")

#' Sufficient statistics of period metrics: count, sum and sum of squares
#'
#' Kept per batch instead of the raw rows, which at 10,000 worlds would not fit
#' in memory. `stats_to_ci()` turns combined statistics into means and CIs.
period_stats <- function(period) {
  period |>
    tidyr::pivot_longer(!c(scenario, variant, seed, t), names_to = "metric", values_to = "value") |>
    dplyr::filter(!is.na(value)) |>
    dplyr::summarise(n = dplyr::n(), s = sum(value), ss = sum(value^2),
                     .by = c(scenario, variant, metric, t))
}

#' Sufficient statistics of world-paired period differences (variant - ref)
period_diff_stats <- function(period, metrics = PERIOD_DIFF_METRICS, ref = "000") {
  long <- period |>
    dplyr::select(scenario, variant, seed, t, dplyr::all_of(metrics)) |>
    tidyr::pivot_longer(dplyr::all_of(metrics), names_to = "metric", values_to = "value")
  attach_reference(long, ref, c("scenario", "seed", "t", "metric")) |>
    dplyr::mutate(value = value - ref_value) |>
    dplyr::filter(!is.na(value)) |>
    dplyr::summarise(n = dplyr::n(), s = sum(value), ss = sum(value^2),
                     .by = c(scenario, variant, metric, t))
}

#' Simulate one design row's worlds and tag them with scenario and variant
simulate_cell <- function(row, symbol) {
  cfg  <- row_config(row)
  sims <- lapply(batch_seeds(row$batch, row$per_batch), simulate_world, cfg = cfg, symbol = symbol)
  tag  <- function(part) {
    bind_columns(lapply(sims, `[[`, part), scenario = row$scenario, variant = row$variant)
  }
  list(world = tag("world"), period = tag("period"))
}

#' Bind the column lists of many worlds into one tibble
#'
#' Same result as `dplyr::bind_rows()` on one tibble per world: each column is
#' concatenated across worlds, with the usual type promotion (logical <
#' integer < double). `scenario` and `variant` are added as the first columns.
bind_columns <- function(parts, scenario, variant) {
  cols <- names(parts[[1]])
  out  <- lapply(stats::setNames(cols, cols), function(col) {
    unlist(lapply(parts, `[[`, col), use.names = FALSE)
  })
  # Every world must have the same columns, each with one value per row
  same_shape <- function(p) identical(names(p), cols) && all(lengths(p) == length(p[[1]]))
  stopifnot(all(vapply(parts, same_shape, logical(1))))
  n <- length(out[[1]])
  tibble::new_tibble(c(list(scenario = rep(scenario, n), variant = rep(variant, n)), out),
                     nrow = n)
}

#' Simulate one design row (one variant, scenario and seed batch)
simulate_batch <- function(row, gate, engine_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  sim <- simulate_cell(row, fast_engine_symbol(engine_lib))
  list(world = sim$world, pstats = period_stats(sim$period))
}

#' Simulate all 8 factorial cells on one batch of worlds (one block-grid row)
simulate_block <- function(row, gate, engine_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  symbol <- fast_engine_symbol(engine_lib)
  cells  <- block_cells(row)
  sims   <- lapply(seq_len(nrow(cells)), function(i) simulate_cell(cells[i, ], symbol))
  period <- dplyr::bind_rows(lapply(sims, `[[`, "period"))
  list(
    world  = dplyr::bind_rows(lapply(sims, `[[`, "world")),
    pstats = period_stats(period),
    dstats = period_diff_stats(period)
  )
}

#' Stack one part ("world", "pstats" or "dstats") of all simulated batches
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
  rows   <- dplyr::filter(block_cells(grid), variant == "000")
  lapply(seq_len(nrow(rows)), function(i) {
    cfg <- row_config(rows[i, ])
    lapply(batch_seeds(rows$batch[i], rows$per_batch[i]), function(s) {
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

#' Resource path of one example firm under search debt (S2 alone)
#'
#' Returns one row per period of that firm with resources after sales and after
#' search, so the report can show the one-credit-try rule and the floor -D.
#' Takes the first firm that reached the floor and later recovered; if none
#' does, the recovered firm with the deepest debt.
debt_example <- function(gate, engine_lib, scenario = "0.5", seeds = SEED_OFFSET + 1:50) {
  stopifnot(isTRUE(gate))
  symbol <- fast_engine_symbol(engine_lib)
  row    <- dplyr::filter(factorial_cells(), variant == "010") |>
    dplyr::mutate(scenario = scenario, batch = 1L, per_batch = 1L)
  cfg    <- row_config(row)
  best   <- NULL
  for (s in seeds) {
    rec  <- run_world_fast(s, cfg, record = TRUE, symbol = symbol)
    fs   <- rec$run$firms_summary
    dg   <- debt_diagnostics(rec$run, rec$debt_tracker)
    cand <- dg[dg$used_debt & dg$recovered, , drop = FALSE]
    if (nrow(cand) == 0L) next
    depth <- fs$min_resources[match(cand$firm_id, fs$firm_id)]
    if (is.null(best) || min(depth) < best$depth) {
      best <- list(seed = s, rec = rec, firm = cand$firm_id[which.min(depth)], depth = min(depth))
    }
    if (best$depth <= -cfg$debt_limit) break
  }
  if (is.null(best)) {
    stop("No example firm found; widen `seeds`.")
  }
  fs <- best$rec$run$firms_summary
  debt_tracker_log(best$rec$debt_tracker) |>
    tibble::as_tibble() |>
    dplyr::filter(firm_id == best$firm) |>
    dplyr::mutate(seed = best$seed, scenario = scenario, debt_limit = cfg$debt_limit,
                  exit_t = fs$exit_t[fs$firm_id == best$firm])
}
