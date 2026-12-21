# ==============================================================================
# R/pipe_checks.R
# Review Follow-Up: Survival Test, Tie Probe, Random-Exit Benchmark, Frozen Replays
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Additive only: the core model and the locked measures are unchanged.

SLOW_EXIT <- 10L
NO_EXIT   <- 1000L
TIE_EPS   <- 1e-6

# Frenken & Romagnoli (2026), Figure 3, t = 30: read from the printed figure by
# eye, so accurate to about 0.1 firms and 0.005 modularity
PUBLISHED_FIG3 <- tibble::tribble(
  ~scenario, ~n_firms_T, ~modularity_T,
  "1/F",     1.2,        0.325,
  "0.5",     2.2,        0.333,
  "0.7",     2.7,        0.315,
  "1.0",     4.4,        0.234
)

#' Design of the follow-up runs: one row per (setting, demand, noise, exit rule)
#'
#' setting: "exp1" (no entry, T = 30), "exp2" (shifting demand, entry, T = 120)
#' or "entry" (constant demand, entry, T = 120). `tie_probe` adds 1e-6 to the
#' favourite's weight under flat demand, which removes ties in the search target.
checks_grid <- function(n_reps) {
  settings <- dplyr::bind_rows(
    tibble::tibble(setting = "exp1", scenario = EXP1_SCENARIOS),
    tibble::tibble(setting = "exp2", scenario = EXP2_SCENARIOS),
    tibble::tibble(setting = "entry", scenario = EXP1_SCENARIOS)
  )
  flat_end <- dplyr::filter(settings, scenario %in% c("1/F", "30-60-90"))
  dplyr::bind_rows(
    tidyr::expand_grid(settings, exit_after = c(3L, SLOW_EXIT), tie_probe = FALSE),
    tidyr::expand_grid(dplyr::filter(settings, setting == "exp1"),
                       exit_after = NO_EXIT, tie_probe = FALSE),
    tidyr::expand_grid(flat_end, exit_after = 3L, tie_probe = TRUE)
  ) |>
    tidyr::expand_grid(delta = c(0, BASE_DELTA)) |>
    dplyr::mutate(n_reps = n_reps)
}

#' Configuration of one follow-up row
checks_config <- function(row) {
  t_n  <- if (row$setting == "exp1") 30L else 120L
  args <- list(
    T_periods = t_n, allow_entry = row$setting != "exp1", delta = row$delta,
    exit_threshold = row$exit_after, extra = list(fixed_p_c = 0)
  )
  if (row$setting == "exp2") {
    args$transitions <- as.integer(strsplit(row$scenario, "-")[[1]])
  } else {
    args$regime <- row$scenario
  }
  cfg <- do.call(make_sim_config, args)
  if (row$tie_probe) {
    flat <- abs(cfg$beta_schedule - 1 / cfg$F_chars) < 1e-12
    cfg$beta_schedule[flat] <- 1 / cfg$F_chars + TIE_EPS
  }
  cfg
}

#' Simulate one follow-up row and keep the outcomes at T
simulate_checks <- function(row, gate, engine_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  cfg    <- checks_config(row)
  symbol <- fast_engine_symbol(engine_lib)
  t_n    <- cfg$T_periods
  lapply(SEED_OFFSET + seq_len(row$n_reps), function(s) {
    run <- run_world_fast(s, cfg, symbol = symbol)
    fs  <- run$firms_summary
    tibble::tibble(
      seed              = s,
      leader_quality_T  = run$observer$period_df$leader_W_bar[t_n],
      final_hist_regret = run$observer$summary$final_hist_regret,
      n_firms_T         = run$period_metrics$n_firms[t_n],
      modularity_T      = run$period_metrics$modularity[t_n],
      # Firms that entered at the end of T have not been on the market yet
      n_sellers_T       = sum(fs$alive & fs$zero_streak == 0L & fs$birth_t < t_n)
    )
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(dplyr::select(row, !c(n_reps)), .before = 1)
}

#' Follow-up rows that repeat a stored factorial cell must reproduce it exactly
#'
#' The checks may use fewer worlds than the main runs; every check world must
#' then match its stored twin.
assert_matches_store <- function(checks, world) {
  ref <- world |>
    dplyr::filter(variant %in% c("000", "100"), seed %in% checks$seed) |>
    dplyr::mutate(delta = dplyr::if_else(variant == "100", BASE_DELTA, 0)) |>
    dplyr::select(scenario, delta, seed, q0 = leader_quality_T, r0 = final_hist_regret,
                  n0 = n_firms_T)
  both <- checks |>
    dplyr::filter(setting != "entry", exit_after == 3L, !tie_probe) |>
    dplyr::inner_join(ref, by = c("scenario", "delta", "seed"), relationship = "one-to-one")
  stopifnot(
    nrow(both) == nrow(ref),
    identical(both$leader_quality_T, both$q0),
    identical(both$final_hist_regret, both$r0),
    all(both$n_firms_T == both$n0)
  )
  checks
}

CHECK_OUTCOMES <- c("leader_quality_T", "final_hist_regret", "n_firms_T", "n_sellers_T",
                    "modularity_T")

#' Noise x exit rule, paired by world against no noise and the 3-period rule
#'
#' `both_minus_slow` is the effect of noise when firms are already kept longer.
survival_test <- function(checks, exit_alt) {
  checks |>
    dplyr::filter(!tie_probe, exit_after %in% c(3L, exit_alt)) |>
    dplyr::mutate(cell = paste0(dplyr::if_else(delta > 0, "noise", "none"), "_",
                                dplyr::if_else(exit_after == 3L, "base", "kept"))) |>
    dplyr::select(setting, scenario, seed, cell, dplyr::all_of(CHECK_OUTCOMES)) |>
    tidyr::pivot_longer(dplyr::all_of(CHECK_OUTCOMES), names_to = "metric") |>
    tidyr::pivot_wider(names_from = cell, values_from = value) |>
    # The no-exit rule exists for Experiment 1 only
    tidyr::drop_na(none_kept, noise_kept) |>
    dplyr::transmute(
      setting, scenario, metric,
      noise           = noise_base - none_base,
      kept            = none_kept - none_base,
      both            = noise_kept - none_base,
      both_minus_kept = noise_kept - none_kept,
      interaction     = noise_kept - none_kept - noise_base + none_base
    ) |>
    tidyr::pivot_longer(!c(setting, scenario, metric), names_to = "effect") |>
    dplyr::summarise(mean_ci(value), .by = c(setting, scenario, metric, effect))
}

#' Effect of noise with and without ties in the search target
tie_probe_test <- function(checks) {
  checks |>
    dplyr::filter(exit_after == 3L, scenario %in% c("1/F", "30-60-90")) |>
    dplyr::mutate(cell = dplyr::if_else(delta > 0, "on", "off")) |>
    dplyr::select(setting, scenario, tie_probe, seed, cell, dplyr::all_of(CHECK_OUTCOMES)) |>
    tidyr::pivot_longer(dplyr::all_of(CHECK_OUTCOMES), names_to = "metric") |>
    tidyr::pivot_wider(names_from = cell, values_from = value) |>
    dplyr::summarise(mean_ci(on - off), .by = c(setting, scenario, tie_probe, metric))
}

#' Superior status of every firm on the market at time t, from a run cut at t
firm_status_at <- function(seed, cfg, t, symbol) {
  cfg$T_periods     <- as.integer(t)
  cfg$beta_schedule <- cfg$beta_schedule[seq_len(t)]
  p_fix <- s3_fixed_p_c(cfg)
  raw   <- .Call(symbol, c(unclass(cfg), list(fixed_p_c = if (is.null(p_fix)) NA_real_ else p_fix)),
                 create_rng_streams(world_seed = seed)$streams)
  fs  <- raw$firms_summary
  ob  <- raw$observer
  on  <- fs$birth_t < t & (is.na(fs$exit_t) | fs$exit_t >= t)
  tibble::tibble(
    exits    = !is.na(fs$exit_t[on]),
    eligible = t - fs$birth_t[on] >= cfg$exit_threshold,
    superior = (ob$firm_ever_beat_leader | ob$firm_ever_top_quartile |
                  ob$firm_killed_sup_at_exit)[on]
  )
}

#' Killed-superior rate against random exit, for one design row
#'
#' Keeps the timing and the number of exits and every firm's history. The random
#' rate is the expected rate if each exiting firm were drawn at random among the
#' firms that could have exited then (on the market for at least three periods).
benchmark_exits <- function(row, gate, engine_lib) {
  stopifnot(isTRUE(gate), nrow(row) == 1L)
  cfg    <- row_config(row)
  symbol <- fast_engine_symbol(engine_lib)
  lapply(batch_seeds(row$batch, row$per_batch), function(s) {
    ob    <- run_world_fast(s, cfg, symbol = symbol)$observer
    gone  <- ob$firm_df[ob$firm_df$exited, ]
    times <- sort(unique(gone$exit_t))
    if (length(times) == 0L) {
      return(NULL)
    }
    by_t <- lapply(times, function(t) {
      st <- firm_status_at(s, cfg, t, symbol)
      stopifnot(all(st$eligible[st$exits]))
      c(n = sum(st$exits), obs = sum(st$superior[st$exits]),
        rnd = sum(st$exits) * mean(st$superior[st$eligible]))
    })
    tot <- Reduce(`+`, by_t)
    # The runs cut at t must reproduce the stored measure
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

#' Means of the benchmark table
summarise_benchmark <- function(bench) {
  bench |>
    dplyr::mutate(gap = observed - random) |>
    tidyr::pivot_longer(c(observed, random, gap, better_than_leader), names_to = "metric") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric))
}

#' Change in "observed minus random" when one mechanism is switched on
benchmark_effects <- function(bench) {
  long <- dplyr::transmute(bench, scenario, variant, seed, raw = observed, gap = observed - random)
  ref  <- long |>
    dplyr::filter(variant == "000") |>
    dplyr::select(scenario, seed, raw0 = raw, gap0 = gap)
  # Worlds without exits in either cell have no rate and drop out here
  long |>
    dplyr::filter(variant != "000") |>
    dplyr::inner_join(ref, by = c("scenario", "seed"), relationship = "many-to-one") |>
    dplyr::transmute(scenario, variant, raw = raw - raw0, gap = gap - gap0) |>
    tidyr::pivot_longer(c(raw, gap), names_to = "metric") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric))
}

#' M-3 replays with the hidden starting design frozen (R core, 10 worlds)
#'
#' The C++ engine has no freeze switch, so this uses the locked R function with
#' the same world and replay seeds as `simulate_m3()`.
simulate_m3_frozen <- function(row, gate, n_replays = 10L) {
  stopifnot(isTRUE(gate), nrow(row) == 1L, row$variant %in% c("000", "100"))
  cfg   <- row_config(row)
  hooks <- if (row$delta > 0) make_s1_hooks() else NULL
  lapply(SEED_OFFSET + (row$m3_batch - 1L) * 10L + seq_len(10L), function(s) {
    run_m3_replays(
      world_seed = s, config = cfg, hooks = hooks, freeze_init_1bit = TRUE,
      replay_seeds = 1000000L + (s - SEED_OFFSET) * 1000L + seq_len(n_replays)
    )$summary
  }) |>
    dplyr::bind_rows() |>
    dplyr::mutate(scenario = row$scenario, variant = row$variant, .before = 1)
}

#' Leader entropy with the hidden starting design redrawn or frozen
compare_frozen <- function(free, frozen) {
  dplyr::inner_join(
    dplyr::select(frozen, scenario, variant, world_seed, frozen = leader_entropy_norm),
    dplyr::select(free, scenario, variant, world_seed, redrawn = leader_entropy_norm),
    by = c("scenario", "variant", "world_seed"), relationship = "one-to-one"
  ) |>
    dplyr::mutate(change = frozen - redrawn) |>
    tidyr::pivot_longer(c(frozen, redrawn, change), names_to = "metric") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric))
}

#' Mean leader entropy when each replay's leader is a pure draw among seven firms
lottery_entropy <- function(n_replays = 10L, n_draws = 20000L) {
  mean(replicate(n_draws, {
    p <- tabulate(sample.int(7L, n_replays, replace = TRUE), 7L) / n_replays
    p <- p[p > 0]
    -sum(p * log(p)) / log(7)
  }))
}

#' Effect of each single mechanism in the last period of every demand phase
phase_end_effects <- function(period_diffs) {
  ends <- tibble::tibble(scenario = EXP2_SCENARIOS) |>
    dplyr::mutate(shift = strsplit(scenario, "-")) |>
    tidyr::unnest(shift) |>
    dplyr::transmute(scenario, t = as.integer(shift) - 1L) |>
    dplyr::bind_rows(tibble::tibble(scenario = EXP2_SCENARIOS, t = 120L)) |>
    dplyr::arrange(scenario, t) |>
    dplyr::mutate(phase = dplyr::row_number(), .by = scenario)
  dplyr::inner_join(
    dplyr::filter(period_diffs, variant %in% c("100", "010", "001")), ends,
    by = c("scenario", "t"), relationship = "many-to-one"
  )
}
