# ==============================================================================
# R/pipe_aggregate.R
# Pipeline Aggregation: Cell Means, World-Paired Differences, Factorial Contrasts
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Every comparison is computed within a world first and averaged afterwards.

AUDIT_PREFIX <- "audit_"

#' Mean, standard error and 95% t-interval of a vector (NA dropped, N reported)
mean_ci <- function(x) {
  x    <- x[!is.na(x)]
  n    <- length(x)
  m    <- if (n > 0L) mean(x) else NA_real_
  se   <- if (n > 1L) stats::sd(x) / sqrt(n) else NA_real_
  half <- if (n > 1L) stats::qt(0.975, df = n - 1L) * se else NA_real_
  tibble::tibble(n = n, mean = m, se = se, lo = m - half, hi = m + half)
}

#' World table in long form: one row per scenario, variant, seed and metric
world_long <- function(world) {
  world |>
    dplyr::select(!dplyr::starts_with(AUDIT_PREFIX)) |>
    tidyr::pivot_longer(!c(scenario, variant, seed), names_to = "metric", values_to = "value")
}

#' Cell means with 95% CIs
summarise_cells <- function(world) {
  world_long(world) |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric)) |>
    dplyr::filter(n > 0L)
}

#' Attach the reference variant's value, matched strictly on `keys`
attach_reference <- function(long, ref, keys) {
  ref_tbl <- long |>
    dplyr::filter(variant == ref) |>
    dplyr::select(dplyr::all_of(keys), ref_value = value)
  # Every variant must cover exactly the reference's rows; a missing or
  # duplicated world stops here instead of shrinking N silently
  n_rows <- dplyr::count(long, scenario, variant)
  if (any(table(n_rows$variant) != dplyr::n_distinct(long$scenario)) ||
      any(tapply(n_rows$n, n_rows$scenario, dplyr::n_distinct) != 1L)) {
    stop("Unbalanced variants: some worlds are missing or duplicated.")
  }
  long |>
    dplyr::filter(variant != ref) |>
    dplyr::inner_join(ref_tbl, by = keys, relationship = "many-to-one",
                      unmatched = c("error", "drop"))
}

#' Paired differences (variant - ref) by world: mean, SE, 95% CI
paired_diffs <- function(world, ref = "000") {
  world_long(world) |>
    attach_reference(ref, c("scenario", "seed", "metric")) |>
    dplyr::summarise(mean_ci(value - ref_value), .by = c(scenario, variant, metric)) |>
    dplyr::filter(n > 0L)
}

#' Paired differences per period, matched on (scenario, seed, t)
paired_diffs_period <- function(period, metrics, ref = "000") {
  period |>
    dplyr::select(scenario, variant, seed, t, dplyr::all_of(metrics)) |>
    tidyr::pivot_longer(dplyr::all_of(metrics), names_to = "metric", values_to = "value") |>
    attach_reference(ref, c("scenario", "seed", "t", "metric")) |>
    dplyr::summarise(mean_ci(value - ref_value), .by = c(scenario, variant, metric, t)) |>
    dplyr::filter(n > 0L)
}

#' Means and 95% CIs from combined sufficient statistics (n, s, ss)
#'
#' Same result as `mean_ci()` on the raw values, without holding them.
stats_to_ci <- function(stats, keys = c("scenario", "variant", "metric", "t")) {
  stats |>
    dplyr::summarise(n = sum(n), s = sum(s), ss = sum(ss), .by = dplyr::all_of(keys)) |>
    dplyr::filter(n > 0L) |>
    dplyr::mutate(
      mean = s / n,
      se   = dplyr::if_else(n > 1L, sqrt(pmax(ss - s^2 / n, 0) / (n - 1L)) / sqrt(n), NA_real_),
      half = dplyr::if_else(n > 1L, stats::qt(0.975, df = pmax(n - 1L, 1L)) * se, NA_real_),
      lo   = mean - half,
      hi   = mean + half
    ) |>
    dplyr::select(dplyr::all_of(keys), n, mean, se, lo, hi)
}

#' Co-option share of paid tries per period, from period statistics
coopt_share_from_stats <- function(pstats) {
  pstats |>
    dplyr::filter(metric %in% c("coopt_tries", "paid_tries")) |>
    dplyr::summarise(s = sum(s), .by = c(scenario, variant, metric, t)) |>
    tidyr::pivot_wider(names_from = metric, values_from = s) |>
    dplyr::mutate(share = dplyr::if_else(paid_tries > 0, coopt_tries / paid_tries, NA_real_))
}

#' Period means with 95% CIs
summarise_periods <- function(period) {
  period |>
    tidyr::pivot_longer(!c(scenario, variant, seed, t), names_to = "metric", values_to = "value") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric, t)) |>
    dplyr::filter(n > 0L)
}

#' Factorial contrasts computed within each world, then averaged
#'
#' Main effect S_a : mean over the other two switches of y(a on) - y(a off).
#' Two-way S_a:S_b : mean over the third switch of
#'                   [y(1,1) - y(0,1)] - [y(1,0) - y(0,0)] (not halved).
#' Three-way       : difference of the S1:S2 two-way effect between S3 on and off.
#' Worlds with a missing value in any of the 8 cells are dropped for that metric.
factorial_contrasts <- function(world) {
  wide <- world_long(world) |>
    tidyr::pivot_wider(names_from = variant, values_from = value, names_prefix = "c") |>
    tidyr::drop_na()

  wide |>
    dplyr::transmute(
      scenario, seed, metric,
      S1 = ((c100 - c000) + (c110 - c010) + (c101 - c001) + (c111 - c011)) / 4,
      S2 = ((c010 - c000) + (c110 - c100) + (c011 - c001) + (c111 - c101)) / 4,
      S3 = ((c001 - c000) + (c101 - c100) + (c011 - c010) + (c111 - c110)) / 4,
      `S1:S2` = ((c110 - c100 - c010 + c000) + (c111 - c101 - c011 + c001)) / 2,
      `S1:S3` = ((c101 - c100 - c001 + c000) + (c111 - c110 - c011 + c010)) / 2,
      `S2:S3` = ((c011 - c010 - c001 + c000) + (c111 - c110 - c101 + c100)) / 2,
      `S1:S2:S3` = (c111 - c101 - c011 + c001) - (c110 - c100 - c010 + c000)
    ) |>
    tidyr::pivot_longer(!c(scenario, seed, metric), names_to = "effect", values_to = "value") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, metric, effect))
}

#' Co-option share of paid tries per period, pooled over worlds
coopt_share_by_period <- function(period) {
  period |>
    dplyr::summarise(
      coopt_tries = sum(coopt_tries),
      paid_tries  = sum(paid_tries),
      .by = c(scenario, variant, t)
    ) |>
    dplyr::mutate(share = dplyr::if_else(paid_tries > 0, coopt_tries / paid_tries, NA_real_))
}

#' M-3 summary per variant and regime
summarise_m3 <- function(m3) {
  m3 |>
    dplyr::select(scenario, variant, world_seed, leader_entropy_norm, max_leader_prob,
                  mean_survivor_jaccard, mean_init_final_rank_cor,
                  mean_pairwise_final_rank_cor) |>
    tidyr::pivot_longer(!c(scenario, variant, world_seed), names_to = "metric", values_to = "value") |>
    dplyr::summarise(mean_ci(value), .by = c(scenario, variant, metric))
}

#' Integrity checks on the simulated worlds; stops on any violation
audit_worlds <- function(world, design, n_reps) {
  # Scenario and variant identify the switches
  joined <- world |>
    dplyr::left_join(dplyr::distinct(design, variant, scenario, debt_limit, s3_on),
                     by = c("variant", "scenario"), relationship = "many-to-one")
  counts <- dplyr::count(world, scenario, variant, seed)
  per_cell <- dplyr::count(world, scenario, variant)
  crn <- world |>
    dplyr::summarise(
      same_world = dplyr::n_distinct(audit_consumers) == 1L,
      same_size  = dplyr::n_distinct(audit_sales_t1) == 1L,
      .by = c(scenario, seed)
    )
  is_exp1 <- joined$scenario %in% EXP1_SCENARIOS
  core_cols <- c("n_firms_T", "leader_share_T", "killed_superior_rate", "best_ever_killed",
                 "choice_accuracy", "paid_tries")

  checks <- tibble::tribble(
    ~check, ~ok,
    "One run per scenario, variant and seed", all(counts$n == 1L),
    "Same number of worlds in every cell", all(per_cell$n == n_reps),
    "Same consumers in every cell of a world", all(crn$same_world),
    "Same t = 1 market size in every cell of a world", all(crn$same_size),
    "search_coopt stream unused when S3 is off", all(joined$audit_coopt_stream[!joined$s3_on] == 0L),
    "entry stream unused in Exp 1", all(joined$audit_entry_stream[is_exp1] == 0L),
    "Debt never exceeds D", all(joined$audit_min_resources >= -joined$debt_limit),
    "No co-option tries when S3 is off", all(joined$coopt_tries[!joined$s3_on] == 0),
    "No co-option under flat tastes (Exp 1, 1/F)",
    all(joined$coopt_tries[joined$scenario == "1/F"] == 0),
    "No missing values in core metrics", !anyNA(world[core_cols])
  )
  if (!isTRUE(all(checks$ok))) {
    stop("World audit failed: ", paste(checks$check[!checks$ok], collapse = "; "))
  }
  checks
}

#' Count missing values per metric, so that dropped worlds are visible
count_missing <- function(world) {
  world_long(world) |>
    dplyr::summarise(n_missing = sum(is.na(value)), n = dplyr::n(),
                     .by = c(scenario, variant, metric)) |>
    dplyr::filter(n_missing > 0L)
}

#' Killed-superior rate where it is defined: worlds with at least one exit
#'
#' The observer sets the rate to 0 when no firm exits. This table reports the
#' share of such worlds and the paired difference from S0 among worlds with an
#' exit in both cells.
killed_rate_given_exits <- function(world) {
  ref <- world |>
    dplyr::filter(variant == "000") |>
    dplyr::select(scenario, seed, ref_rate = killed_superior_rate, ref_exits = n_exited)
  world |>
    dplyr::inner_join(ref, by = c("scenario", "seed"), relationship = "many-to-one") |>
    dplyr::summarise(
      no_exit_share = mean(n_exited == 0),
      mean_ci((killed_superior_rate - ref_rate)[n_exited > 0 & ref_exits > 0]),
      .by = c(scenario, variant)
    )
}
