# ==============================================================================
# R/tar_simulation.R
# Shared-World Generation, Batched Execution, Pre-Run Validations, and
# World-Level Analysis Aggregations for the Experiment 1 Extension Pipeline
# ==============================================================================
# Purpose:
#   Provides pure, modular R functions invoked by `_targets.R` to orchestrate
#   the Experiment 1 continuous-tastes and investors extension (`docs/extension.md`)
#   backed by the compiled C++17 engine (`src/sim_engine.cpp`):
#     1. Shared starting-world chunk generation (`generate_worlds_cpp`) for
#        Common Random Numbers across Batches A, B, C, and D.
#     2. Batched dynamic-branch execution (`run_batch_ext_cpp`) across
#        10,000 worlds (Batches A, B, D) and 30,000 worlds (Batch C).
#     3. Three pre-run validation checks (`docs/extension.md` Section 7).
#     4. World-level band aggregations with 95% CIs, sales-weighted checks,
#        taste-strength contest curves, 2D interaction maps, early-loser /
#        early-winner fates, and architectural spillover summaries.
# ==============================================================================

# ------------------------------------------------------------------------------
# INTERNAL HELPERS: BINNING & WORLD-LEVEL SUMMARY STATISTICS
# ------------------------------------------------------------------------------

#' Internal helper: assign values to equal-width bins on a fixed domain [lo, hi]
#'
#' @param x Numeric vector to bin.
#' @param lo Numeric lower bound of the domain.
#' @param hi Numeric upper bound of the domain.
#' @param n_bins Positive integer number of equal-width bins.
#' @return A list with integer vector `bin_id` (`1..n_bins`), numeric vector
#'   `bin_mid` (exact bin midpoint), and character vector `bin_label`.
.make_equal_bins <- function(x, lo, hi, n_bins) {
  n_bins <- as.integer(n_bins)
  breaks <- seq(from = lo, to = hi, length.out = n_bins + 1L)
  mids   <- 0.5 * (breaks[-length(breaks)] + breaks[-1L])

  # Clamp tiny floating-point excursions to [lo, hi] before `findInterval`
  x_clamped <- pmin(pmax(x, lo), hi)
  bin_id <- findInterval(x_clamped, vec = breaks, rightmost.closed = TRUE, all.inside = TRUE)

  labels <- vapply(
    seq_len(n_bins),
    function(k) {
      left_br <- if (k == 1L) "[" else "("
      sprintf("%s%.2f, %.2f]", left_br, breaks[k], breaks[k + 1L])
    },
    character(1L)
  )

  list(
    bin_id    = as.integer(bin_id),
    bin_mid   = mids[bin_id],
    bin_label = factor(labels[bin_id], levels = labels)
  )
}

#' Internal helper: world-level mean, SE, and 95% normal CI (one world = 1 obs)
#'
#' @param x Numeric vector of world-level observations (may contain `NA`).
#' @return Named list with `n`, `mean`, `se`, `lo`, `hi`.
.mean_ci <- function(x) {
  x <- x[!is.na(x)]
  n <- length(x)
  if (n == 0L) {
    return(list(n = 0L, mean = NA_real_, se = NA_real_, lo = NA_real_, hi = NA_real_))
  }
  m  <- mean(x)
  se <- if (n > 1L) stats::sd(x) / sqrt(n) else NA_real_
  list(
    n    = n,
    mean = m,
    se   = se,
    lo   = m - 1.96 * se,
    hi   = m + 1.96 * se
  )
}

#' Internal helper: summarize multiple named world-level columns with mean & 95% CI
#'
#' @param df Data frame or tibble (already grouped or ungrouped; pass group cols).
#' @param group_cols Character vector of grouping column names.
#' @param metrics Character vector of numeric column names to summarize.
#' @return A tibble with `group_cols`, `n_worlds`, and `<m>_mean`, `<m>_se`,
#'   `<m>_lo`, `<m>_hi`, `<m>_n` for each metric `m`.
.summarize_metrics_by <- function(df, group_cols, metrics) {
  df |>
    dplyr::group_by(dplyr::across(dplyr::all_of(group_cols))) |>
    dplyr::summarise(
      n_worlds = dplyr::n(),
      dplyr::across(
        dplyr::all_of(metrics),
        list(
          mean = ~ {
            v <- .x[!is.na(.x)]
            if (length(v) > 0L) mean(v) else NA_real_
          },
          se   = ~ {
            v <- .x[!is.na(.x)]
            if (length(v) > 1L) stats::sd(v) / sqrt(length(v)) else NA_real_
          },
          lo   = ~ {
            v <- .x[!is.na(.x)]
            if (length(v) > 1L) mean(v) - 1.96 * stats::sd(v) / sqrt(length(v)) else NA_real_
          },
          hi   = ~ {
            v <- .x[!is.na(.x)]
            if (length(v) > 1L) mean(v) + 1.96 * stats::sd(v) / sqrt(length(v)) else NA_real_
          },
          n    = ~ sum(!is.na(.x))
        ),
        .names = "{.col}_{.fn}"
      ),
      .groups = "drop"
    )
}

# ==============================================================================
# 1. SHARED STARTING-WORLD GENERATION & BATCH EXECUTION
# ==============================================================================

#' Build a chunked world-generation grid for `{targets}` dynamic branching
#'
#' Partitions `n_worlds` into contiguous chunks of size `chunk_size` starting at
#' `world_start` so `worlds_shared` (`1..10,000`) and `worlds_extra_c`
#' (`10,001..30,000`) can be generated in parallel on `{crew}` workers and
#' reused identically across Batches A, B, C, and D (Common Random Numbers).
#'
#' @param n_worlds Non-negative integer total number of worlds in this grid.
#' @param chunk_size Positive integer number of worlds per chunk (default `1000L`).
#' @param world_start Positive integer 1-based `world_id` of the first world.
#' @param chunk_id_start Positive integer starting `chunk_id`.
#' @return A tibble with columns `chunk_id`, `world_start`, and `n_worlds`.
build_world_grid <- function(n_worlds,
                             chunk_size = 1000L,
                             world_start = 1L,
                             chunk_id_start = 1L) {
  n_worlds       <- as.integer(n_worlds)
  chunk_size     <- as.integer(chunk_size)
  world_start    <- as.integer(world_start)
  chunk_id_start <- as.integer(chunk_id_start)

  if (is.na(n_worlds) || n_worlds < 0L) {
    stop("`n_worlds` must be a non-negative integer.")
  }
  if (is.na(chunk_size) || chunk_size < 1L) {
    stop("`chunk_size` must be a positive integer.")
  }
  if (n_worlds == 0L) {
    return(tibble::tibble(
      chunk_id    = integer(0L),
      world_start = integer(0L),
      n_worlds    = integer(0L)
    ))
  }

  n_full <- n_worlds %/% chunk_size
  rem    <- n_worlds %% chunk_size
  sizes  <- c(rep(chunk_size, n_full), if (rem > 0L) rem else integer(0L))
  k      <- length(sizes)
  starts <- world_start + cumsum(c(0L, utils::head(sizes, -1L)))

  tibble::tibble(
    chunk_id    = seq.int(from = chunk_id_start, length.out = k),
    world_start = as.integer(starts),
    n_worlds    = as.integer(sizes)
  )
}

#' Generate one chunk of shared starting worlds in C++17
#'
#' Called by dynamic-branch targets `worlds_shared` and `worlds_extra_c` (both
#' configured with `iteration = "list"` so each branch's raw `Rcpp::List` is
#' passed directly to downstream `map(worlds_shared)` / `map(worlds_extra_c)`
#' batch runners without row-binding or list mangling).
#'
#' @param engine_spec Serializable list returned by `compile_sim_engine()`.
#' @param grid_row A 1-row tibble slice from `build_world_grid()`.
#' @param F_chars Integer features per block (default `7L`).
#' @param I_cons Integer number of customers (default `70L`).
#' @param K_inv Integer number of investors (default `70L`).
#' @param ext_config Named list of extension edge-case configuration settings.
#' @return Named `Rcpp::List` produced by `generate_worlds_cpp()`.
generate_world_chunk <- function(engine_spec,
                                 grid_row,
                                 F_chars = 7L,
                                 I_cons = 70L,
                                 K_inv = 70L,
                                 ext_config) {
  eng <- load_sim_engine(engine_spec)

  n_worlds    <- as.integer(grid_row$n_worlds[[1L]])
  world_start <- as.integer(grid_row$world_start[[1L]])

  eng$generate_worlds_cpp(
    n_worlds          = n_worlds,
    world_start       = world_start,
    F_chars           = as.integer(F_chars),
    I_cons            = as.integer(I_cons),
    K_inv             = as.integer(K_inv),
    random_favourites = isTRUE(ext_config$random_favourites),
    cohort_mode       = as.character(ext_config$cohort_mode)
  )
}

#' Run one dynamic-branch simulation chunk for Batch A, B, C, or D in C++17
#'
#' Executes `run_batch_ext_cpp()` on a single chunk of pre-generated starting
#' worlds (`worlds_chunk`, unwrapped directly by `{targets}` via
#' `iteration = "list"`).
#'
#' @param engine_spec Serializable list returned by `compile_sim_engine()`.
#' @param worlds_chunk Raw `Rcpp::List` for one chunk of worlds.
#' @param batch_mode Character scalar: `"A"`, `"B"`, `"C"`, or `"D"`.
#' @param T_periods Integer simulation horizon (default `120L`).
#' @param record_periods Integer vector of snapshot periods (default
#'   `c(15L, 30L, 60L, 120L)`).
#' @param commitment_periods Integer investor commitment length (`3L` for C,
#'   `1L` for D; ignored by A and B).
#' @param ext_config Named list of extension edge-case configuration settings.
#' @param override_beta Optional numeric vector overriding world `beta`.
#' @param override_alpha Optional numeric vector overriding world `alpha`.
#' @param override_p Optional numeric vector overriding world `p`.
#' @return A 31-column tibble (30 locked C++ columns plus `batch`).
run_batch_chunk <- function(engine_spec,
                            worlds_chunk,
                            batch_mode,
                            T_periods = 120L,
                            record_periods = c(15L, 30L, 60L, 120L),
                            commitment_periods = 3L,
                            ext_config,
                            override_beta = NULL,
                            override_alpha = NULL,
                            override_p = NULL) {
  eng <- load_sim_engine(engine_spec)

  df <- eng$run_batch_ext_cpp(
    worlds             = worlds_chunk,
    batch_mode         = as.character(batch_mode),
    T_periods          = as.integer(T_periods),
    record_periods     = as.integer(record_periods),
    commitment_periods = as.integer(commitment_periods),
    reset_lock_on_exit = isTRUE(ext_config$reset_lock_on_exit),
    prior_omega_mode   = as.character(ext_config$prior_omega_mode),
    override_beta      = override_beta,
    override_alpha     = override_alpha,
    override_p         = override_p
  )

  df$batch <- as.character(batch_mode)
  tibble::as_tibble(df)
}

# ==============================================================================
# 2. THREE PRE-RUN VALIDATION CHECKS (`docs/extension.md` SECTION 7)
# ==============================================================================

#' Validation Test 1: Batch A at the paper's four discrete beta values (t = 30)
#'
#' Runs Batch A at `beta in {1/F, 0.5, 0.7, 1.0}` for `T = 30` under BOTH:
#'   1. `"random_favourites"` (`[NEW 1]`, Multinomial niche sizes, compared
#'      against `docs/extension.md` Section 7: ~1.0, 1.4, 2.3, 4.8 firms and
#'      0.38, 0.39, 0.35, 0.25 modularity), and
#'   2. `"deterministic_favourites"` (cyclic 10-per-feature favourites,
#'      compared against Frenken & Romagnoli 2026 Fig 3: ~1.25, 2.25, 2.75,
#'      4.4 firms and 0.325, 0.335, 0.315, 0.235 modularity).
#'
#' @param engine_spec Serializable list from `compile_sim_engine()`.
#' @param worlds_list List of shared starting-world chunks (`worlds_shared`).
#' @param F_chars Integer features per block (default `7L`).
#' @param I_cons Integer number of customers (default `70L`).
#' @param K_inv Integer number of investors (default `70L`).
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble comparing simulated means & 95% CIs against benchmarks.
run_validation_test1 <- function(engine_spec,
                                 worlds_list,
                                 F_chars = 7L,
                                 I_cons = 70L,
                                 K_inv = 70L,
                                 ext_config) {
  eng <- load_sim_engine(engine_spec)

  n_use <- min(length(worlds_list), as.integer(ext_config$val_n_chunks))
  shared_chunks <- worlds_list[seq_len(n_use)]

  # Generate matched deterministic-favourite chunks for paper Fig 3 comparison
  det_chunks <- lapply(seq_len(n_use), function(idx) {
    w_chunk <- shared_chunks[[idx]]
    eng$generate_worlds_cpp(
      n_worlds          = as.integer(w_chunk$n_worlds),
      world_start       = as.integer(w_chunk$world_id[[1L]]),
      F_chars           = as.integer(F_chars),
      I_cons            = as.integer(I_cons),
      K_inv             = as.integer(K_inv),
      random_favourites = FALSE,
      cohort_mode       = as.character(ext_config$cohort_mode)
    )
  })

  beta_tbl <- tibble::tibble(
    beta_label      = factor(
      c("1/7 (Diffuse)", "0.5 (Moderate)", "0.7 (High)", "1.0 (Polarized)"),
      levels = c("1/7 (Diffuse)", "0.5 (Moderate)", "0.7 (High)", "1.0 (Polarized)")
    ),
    beta            = c(1 / F_chars, 0.5, 0.7, 1.0),
    bench_nf_rand   = c(1.0, 1.4, 2.3, 4.8),
    bench_mod_rand  = c(0.38, 0.39, 0.35, 0.25),
    bench_nf_det    = c(1.25, 2.25, 2.75, 4.40),
    bench_mod_det   = c(0.325, 0.335, 0.315, 0.235)
  )

  run_mode <- function(chunks, mode_name, bench_nf, bench_mod) {
    dplyr::bind_rows(lapply(seq_len(nrow(beta_tbl)), function(i) {
      b_val <- beta_tbl$beta[[i]]
      raw_i <- dplyr::bind_rows(lapply(chunks, function(wc) {
        n_w <- as.integer(wc$n_worlds)
        tibble::as_tibble(eng$run_batch_ext_cpp(
          worlds             = wc,
          batch_mode         = "A",
          T_periods          = 30L,
          record_periods     = 30L,
          commitment_periods = as.integer(ext_config$commitment_c),
          reset_lock_on_exit = isTRUE(ext_config$reset_lock_on_exit),
          prior_omega_mode   = as.character(ext_config$prior_omega_mode),
          override_beta      = rep(b_val, n_w),
          override_alpha     = NULL,
          override_p         = NULL
        ))
      }))

      nf  <- .mean_ci(raw_i$n_firms)
      mc  <- .mean_ci(raw_i$mod_cust)
      msw <- .mean_ci(raw_i$mod_cust_sw)
      csh <- .mean_ci(raw_i$cash)
      cmp <- .mean_ci(raw_i$components)

      tibble::tibble(
        favourite_mode = mode_name,
        beta_label     = beta_tbl$beta_label[[i]],
        beta           = b_val,
        t              = 30L,
        n_worlds       = nrow(raw_i),
        n_firms_mean   = nf$mean,
        n_firms_se     = nf$se,
        n_firms_lo     = nf$lo,
        n_firms_hi     = nf$hi,
        mod_cust_mean  = mc$mean,
        mod_cust_se    = mc$se,
        mod_cust_lo    = mc$lo,
        mod_cust_hi    = mc$hi,
        mod_cust_sw_mean = msw$mean,
        cash_mean      = csh$mean,
        components_mean = cmp$mean,
        bench_n_firms  = bench_nf[[i]],
        bench_mod_cust = bench_mod[[i]],
        diff_n_firms   = nf$mean - bench_nf[[i]],
        diff_mod_cust  = mc$mean - bench_mod[[i]]
      )
    }))
  }

  dplyr::bind_rows(
    run_mode(shared_chunks, "random_favourites", beta_tbl$bench_nf_rand, beta_tbl$bench_mod_rand),
    run_mode(det_chunks, "deterministic_favourites", beta_tbl$bench_nf_det, beta_tbl$bench_mod_det)
  )
}

#' Validation Test 2: Batch C with p = 0 matches Batch A on shared worlds
#'
#' Runs Batch A and Batch C (`override_p = 0.0`) on the exact same starting
#' worlds across all recorded periods and checks distributional equivalence
#' of `n_firms`, `mod_cust`, `mod_cust_sw`, `cash`, and `components`.
#'
#' @param engine_spec Serializable list from `compile_sim_engine()`.
#' @param worlds_list List of shared starting-world chunks (`worlds_shared`).
#' @param T_periods Integer simulation horizon (default `120L`).
#' @param record_periods Integer vector of snapshot periods.
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble comparing Batch A vs Batch C (`p = 0`) by `(t, metric)`.
run_validation_test2 <- function(engine_spec,
                                 worlds_list,
                                 T_periods = 120L,
                                 record_periods = c(15L, 30L, 60L, 120L),
                                 ext_config) {
  eng <- load_sim_engine(engine_spec)

  n_use <- min(length(worlds_list), as.integer(ext_config$val_n_chunks))
  shared_chunks <- worlds_list[seq_len(n_use)]

  run_all <- function(mode, p_override = NULL) {
    dplyr::bind_rows(lapply(shared_chunks, function(wc) {
      n_w <- as.integer(wc$n_worlds)
      ov_p <- if (is.null(p_override)) NULL else rep(p_override, n_w)
      tibble::as_tibble(eng$run_batch_ext_cpp(
        worlds             = wc,
        batch_mode         = mode,
        T_periods          = as.integer(T_periods),
        record_periods     = as.integer(record_periods),
        commitment_periods = as.integer(ext_config$commitment_c),
        reset_lock_on_exit = isTRUE(ext_config$reset_lock_on_exit),
        prior_omega_mode   = as.character(ext_config$prior_omega_mode),
        override_beta      = NULL,
        override_alpha     = NULL,
        override_p         = ov_p
      ))
    }))
  }

  raw_a    <- run_all("A", NULL)
  raw_c_p0 <- run_all("C", 0.0)

  metrics <- c("n_firms", "mod_cust", "mod_cust_sw", "cash", "components")

  joined <- dplyr::inner_join(
    raw_a |> dplyr::select(world_id, t, dplyr::all_of(metrics)),
    raw_c_p0 |> dplyr::select(world_id, t, dplyr::all_of(metrics)),
    by     = c("world_id", "t"),
    suffix = c("_A", "_C0")
  )

  dplyr::bind_rows(lapply(sort(unique(joined$t)), function(tt) {
    sub_t <- joined |> dplyr::filter(t == tt)
    dplyr::bind_rows(lapply(metrics, function(m) {
      va <- sub_t[[paste0(m, "_A")]]
      vc <- sub_t[[paste0(m, "_C0")]]
      d  <- vc - va
      st <- .mean_ci(d)
      tibble::tibble(
        t         = as.integer(tt),
        metric    = m,
        mean_A    = mean(va, na.rm = TRUE),
        mean_C_p0 = mean(vc, na.rm = TRUE),
        diff_mean = st$mean,
        diff_se   = st$se,
        diff_lo   = st$lo,
        diff_hi   = st$hi,
        n_worlds  = st$n
      )
    }))
  }))
}

#' Validation Test 3: Batch D with p = 1 is symmetric in beta and alpha
#'
#' Runs Batch D (`commitment_periods = 1`, `override_p = 1.0`) where customers
#' and investors have identical payment (`1`) and identical 1-period horizons,
#' and verifies symmetry between `beta`-binned and `alpha`-binned curves for
#' `n_firms`, `mod_whole`, `mod_whole_sw`, and own-block modularity
#' (`mod_cust` vs `beta` compared with `mod_inv` vs `alpha`).
#'
#' @param engine_spec Serializable list from `compile_sim_engine()`.
#' @param worlds_list List of shared starting-world chunks (`worlds_shared`).
#' @param F_chars Integer features per block (default `7L`).
#' @param T_periods Integer simulation horizon (default `120L`).
#' @param record_periods Integer vector of snapshot periods.
#' @param ext_config Named list of extension configuration settings.
#' @return A list with `binned` (bin-by-bin comparison tibble) and `summary`
#'   (max/mean absolute symmetry gap across bins by `t` and `metric`).
run_validation_test3 <- function(engine_spec,
                                 worlds_list,
                                 F_chars = 7L,
                                 T_periods = 120L,
                                 record_periods = c(15L, 30L, 60L, 120L),
                                 ext_config) {
  eng <- load_sim_engine(engine_spec)

  n_use <- min(length(worlds_list), as.integer(ext_config$val_n_chunks))
  shared_chunks <- worlds_list[seq_len(n_use)]

  raw_d1 <- dplyr::bind_rows(lapply(shared_chunks, function(wc) {
    n_w <- as.integer(wc$n_worlds)
    tibble::as_tibble(eng$run_batch_ext_cpp(
      worlds             = wc,
      batch_mode         = "D",
      T_periods          = as.integer(T_periods),
      record_periods     = as.integer(record_periods),
      commitment_periods = as.integer(ext_config$commitment_d),
      reset_lock_on_exit = isTRUE(ext_config$reset_lock_on_exit),
      prior_omega_mode   = as.character(ext_config$prior_omega_mode),
      override_beta      = NULL,
      override_alpha     = NULL,
      override_p         = rep(1.0, n_w)
    ))
  }))

  lo <- 1 / F_chars
  hi <- 1.0
  n_bins <- 10L

  b_bins <- .make_equal_bins(raw_d1$beta, lo, hi, n_bins)
  a_bins <- .make_equal_bins(raw_d1$alpha, lo, hi, n_bins)

  df_beta <- raw_d1 |>
    dplyr::mutate(
      taste_bin     = b_bins$bin_id,
      taste_mid     = b_bins$bin_mid,
      mod_own_block = mod_cust
    )

  df_alpha <- raw_d1 |>
    dplyr::mutate(
      taste_bin     = a_bins$bin_id,
      taste_mid     = a_bins$bin_mid,
      mod_own_block = mod_inv
    )

  metrics <- c("n_firms", "mod_whole", "mod_whole_sw", "mod_own_block")
  sum_b <- .summarize_metrics_by(df_beta, c("t", "taste_bin", "taste_mid"), metrics)
  sum_a <- .summarize_metrics_by(df_alpha, c("t", "taste_bin", "taste_mid"), metrics)

  binned <- dplyr::inner_join(
    sum_b, sum_a,
    by     = c("t", "taste_bin", "taste_mid"),
    suffix = c("_beta", "_alpha")
  )

  summary_tbl <- dplyr::bind_rows(lapply(sort(unique(binned$t)), function(tt) {
    sub_t <- binned |> dplyr::filter(t == tt)
    dplyr::bind_rows(lapply(metrics, function(m) {
      diff_vec <- sub_t[[paste0(m, "_mean_alpha")]] - sub_t[[paste0(m, "_mean_beta")]]
      se_comb  <- sqrt(
        sub_t[[paste0(m, "_se_alpha")]]^2 + sub_t[[paste0(m, "_se_beta")]]^2
      )
      tibble::tibble(
        t            = as.integer(tt),
        metric       = m,
        mean_abs_gap = mean(abs(diff_vec), na.rm = TRUE),
        max_abs_gap  = max(abs(diff_vec), na.rm = TRUE),
        max_z_score  = max(abs(diff_vec) / se_comb, na.rm = TRUE)
      )
    }))
  }))

  list(
    binned  = binned,
    summary = summary_tbl
  )
}

#' Combine compact diagnostics from Validation Tests 1, 2, and 3
#'
#' @param val_test1 Tibble from `run_validation_test1()`.
#' @param val_test2 Tibble from `run_validation_test2()`.
#' @param val_test3 List from `run_validation_test3()`.
#' @return A concise diagnostic summary tibble across all three pre-run tests.
summarize_validations <- function(val_test1, val_test2, val_test3) {
  t1_rand <- val_test1 |>
    dplyr::filter(favourite_mode == "random_favourites")
  t1_det <- val_test1 |>
    dplyr::filter(favourite_mode == "deterministic_favourites")

  t2_max <- val_test2 |>
    dplyr::summarise(
      max_abs_nf  = max(abs(diff_mean[metric == "n_firms"]), na.rm = TRUE),
      max_abs_mod = max(abs(diff_mean[metric == "mod_cust"]), na.rm = TRUE)
    )

  t3_120 <- val_test3$summary |>
    dplyr::filter(t == max(t))

  tibble::tibble(
    test = c(
      "Test 1 (Batch A, random favourites, t=30)",
      "Test 1 (Batch A, deterministic favourites, t=30)",
      "Test 2 (Batch C p=0 vs Batch A, all t)",
      "Test 3 (Batch D p=1 beta vs alpha symmetry, t=120)"
    ),
    max_abs_n_firms_gap = c(
      max(abs(t1_rand$diff_n_firms), na.rm = TRUE),
      max(abs(t1_det$diff_n_firms), na.rm = TRUE),
      t2_max$max_abs_nf,
      t3_120$max_abs_gap[t3_120$metric == "n_firms"][[1L]]
    ),
    max_abs_mod_gap = c(
      max(abs(t1_rand$diff_mod_cust), na.rm = TRUE),
      max(abs(t1_det$diff_mod_cust), na.rm = TRUE),
      t2_max$max_abs_mod,
      t3_120$max_abs_gap[t3_120$metric == "mod_whole"][[1L]]
    ),
    note = c(
      "Compared vs docs/extension.md Sec 7 benchmarks (~1.0, 1.4, 2.3, 4.8; 0.38, 0.39, 0.35, 0.25)",
      "Compared vs Frenken & Romagnoli (2026) Fig 3 (~1.25, 2.25, 2.75, 4.4; 0.325, 0.335, 0.315, 0.235)",
      "Max |mean(C, p=0) - mean(A)| across t in record_periods; should be ~0 within MC noise",
      "Max bin-by-bin |E[Y|alpha] - E[Y|beta]| at p=1, commitment=1; should be ~0 within MC noise"
    )
  )
}

# ==============================================================================
# 3. ANALYSIS SUMMARIES FOR FIGURES 1-10 (`docs/extension.md` SECTIONS 5-7)
# ==============================================================================

#' Summarize Batch A (Part I: Continuous Paper, Figures 1, 2, 3)
#'
#' Bins `beta` into `ext_config$n_bins_1d` equal-width bands on `[1/F_chars, 1]`
#' and computes world-level means & 95% CIs across all recorded periods, plus
#' empirical modularity peaks `beta_star` for both unweighted (`mod_cust`) and
#' sales-weighted (`mod_cust_sw`) customer-block modularity.
#'
#' @param batch_a_raw Combined Batch A raw tibble (10,000 worlds x 4 periods).
#' @param F_chars Integer features per block (default `7L`).
#' @param ext_config Named list of extension configuration settings.
#' @return A list with `binned` (band summary tibble) and `peaks` (per-period
#'   empirical peak `beta_star` for `mod_cust` and `mod_cust_sw`).
summarize_batch_a <- function(batch_a_raw, F_chars = 7L, ext_config) {
  bins <- .make_equal_bins(
    batch_a_raw$beta,
    lo     = 1 / F_chars,
    hi     = 1.0,
    n_bins = ext_config$n_bins_1d
  )

  metrics <- c(
    "n_firms", "mod_cust", "mod_cust_sw", "mod_whole",
    "cash", "cash_sw", "components", "components_sw",
    "tries_uncensored", "tries_within_period",
    "new_pleio_cust", "new_pleio_whole"
  )

  binned <- batch_a_raw |>
    dplyr::mutate(
      beta_bin = bins$bin_id,
      beta_mid = bins$bin_mid
    ) |>
    .summarize_metrics_by(c("t", "beta_bin", "beta_mid"), metrics)

  peaks <- binned |>
    dplyr::group_by(t) |>
    dplyr::summarise(
      beta_star_mod    = if (all(is.na(mod_cust_mean))) NA_real_ else beta_mid[which.max(mod_cust_mean)],
      peak_mod_cust    = if (all(is.na(mod_cust_mean))) NA_real_ else max(mod_cust_mean, na.rm = TRUE),
      beta_star_mod_sw = if (all(is.na(mod_cust_sw_mean))) NA_real_ else beta_mid[which.max(mod_cust_sw_mean)],
      peak_mod_cust_sw = if (all(is.na(mod_cust_sw_mean))) NA_real_ else max(mod_cust_sw_mean, na.rm = TRUE),
      .groups          = "drop"
    )

  list(
    binned = binned,
    peaks  = peaks
  )
}

#' Summarize Batch C across bands of p for both beta and alpha (Figure 4)
#'
#' Computes world-level means & 95% CIs of `n_firms`, `mod_whole`,
#' `mod_whole_sw`, `mod_cust`, and `mod_inv` against `beta` and against `alpha`
#' within `ext_config$n_bins_p_bands` equal-width bands of `p` on `[0, 2]`.
#'
#' @param batch_c_raw Combined Batch C raw tibble (30,000 worlds x 4 periods).
#' @param F_chars Integer features per block (default `7L`).
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble with `taste_type` (`"Customer focus (beta)"` vs
#'   `"Investor focus (alpha)"`), `p_band`, `t`, `taste_mid`, and metric summaries.
summarize_two_tastes <- function(batch_c_raw, F_chars = 7L, ext_config) {
  p_bins <- .make_equal_bins(batch_c_raw$p, lo = 0.0, hi = 2.0, n_bins = ext_config$n_bins_p_bands)
  b_bins <- .make_equal_bins(batch_c_raw$beta, lo = 1 / F_chars, hi = 1.0, n_bins = ext_config$n_bins_1d)
  a_bins <- .make_equal_bins(batch_c_raw$alpha, lo = 1 / F_chars, hi = 1.0, n_bins = ext_config$n_bins_1d)

  metrics <- c("n_firms", "mod_whole", "mod_whole_sw", "mod_cust", "mod_inv")

  sum_beta <- batch_c_raw |>
    dplyr::mutate(
      p_band    = p_bins$bin_label,
      taste_bin = b_bins$bin_id,
      taste_mid = b_bins$bin_mid
    ) |>
    .summarize_metrics_by(c("t", "p_band", "taste_bin", "taste_mid"), metrics) |>
    dplyr::mutate(taste_type = "Customer focus (beta)")

  sum_alpha <- batch_c_raw |>
    dplyr::mutate(
      p_band    = p_bins$bin_label,
      taste_bin = a_bins$bin_id,
      taste_mid = a_bins$bin_mid
    ) |>
    .summarize_metrics_by(c("t", "p_band", "taste_bin", "taste_mid"), metrics) |>
    dplyr::mutate(taste_type = "Investor focus (alpha)")

  dplyr::bind_rows(sum_beta, sum_alpha) |>
    dplyr::mutate(
      taste_type = factor(
        taste_type,
        levels = c("Customer focus (beta)", "Investor focus (alpha)")
      )
    )
}

#' Internal helper: compute Strength(p) = sd_taste(E[Y | taste, p]) with
#' ANOVA finite-sample bias correction and percentile bootstrap 95% CI
#'
#' @param y Numeric vector of world-level outcome values within one `(t, p_bin)`.
#' @param taste_bin Integer vector of taste bin IDs (`1..n_bins`).
#' @param n_bins Integer number of taste bins.
#' @param n_boot Integer number of nonparametric bootstrap resamples.
#' @return Named list with `strength` (bias-corrected), `strength_raw`, `lo`,
#'   `hi`, and `n_worlds`.
.compute_strength_with_boot <- function(y, taste_bin, n_bins, n_boot = 200L) {
  ok <- !is.na(y) & !is.na(taste_bin)
  y  <- y[ok]
  b  <- as.integer(taste_bin[ok])
  n  <- length(y)

  if (n < 4L) {
    return(list(
      strength     = NA_real_,
      strength_raw = NA_real_,
      lo           = NA_real_,
      hi           = NA_real_,
      n_worlds     = n
    ))
  }

  calc_once <- function(y_vec, b_vec) {
    counts <- tabulate(b_vec, nbins = n_bins)
    keep   <- which(counts > 0L)
    if (length(keep) < 2L) {
      return(c(bc = NA_real_, raw = NA_real_))
    }
    sums   <- rowsum(cbind(y_vec, y_vec * y_vec), b_vec, reorder = TRUE)
    n_k    <- counts[keep]
    mu_k   <- sums[, 1L] / n_k
    ss_k   <- pmax(0.0, sums[, 2L] - n_k * mu_k * mu_k)
    s2_k   <- ifelse(n_k > 1L, ss_k / (n_k - 1L), 0.0)
    var_mu <- stats::var(mu_k)
    noise  <- mean(s2_k / n_k)
    c(
      bc  = sqrt(max(0.0, var_mu - noise)),
      raw = sqrt(max(0.0, var_mu))
    )
  }

  est <- calc_once(y, b)

  n_boot <- as.integer(n_boot)
  if (n_boot > 0L) {
    boot_bc <- numeric(n_boot)
    for (r in seq_len(n_boot)) {
      idx <- sample.int(n, size = n, replace = TRUE)
      boot_bc[[r]] <- calc_once(y[idx], b[idx])[["bc"]]
    }
    lo <- unname(stats::quantile(boot_bc, probs = 0.025, na.rm = TRUE, names = FALSE))
    hi <- unname(stats::quantile(boot_bc, probs = 0.975, na.rm = TRUE, names = FALSE))
  } else {
    lo <- NA_real_
    hi <- NA_real_
  }

  list(
    strength     = est[["bc"]],
    strength_raw = est[["raw"]],
    lo           = lo,
    hi           = hi,
    n_worlds     = n
  )
}

#' Summarize taste-strength contest curves Strength_beta(p) & Strength_alpha(p)
#'
#' Computes `Strength_beta(p) = sd_beta(E[Y | beta, p])` and
#' `Strength_alpha(p) = sd_alpha(E[Y | alpha, p])` across `p` bins for
#' `n_firms`, `mod_whole`, and sales-weighted `mod_whole_sw` (Figures 5 & 10).
#' Uses ANOVA finite-sample bias correction so comparisons across unequal batch
#' sizes (Batch C: 30,000 worlds vs Batch D: 10,000 worlds) are unbiased, while
#' also retaining `strength_raw`.
#'
#' @param batch_raw Raw tibble for Batch C or Batch D.
#' @param batch_label Character display label (e.g. `"C. Investors (3-period)"`).
#' @param F_chars Integer features per block (default `7L`).
#' @param ext_config Named list of extension configuration settings.
#' @param n_boot Integer bootstrap replicates per `(t, p_bin, outcome, taste)`.
#' @return A tidy tibble with columns `batch`, `t`, `p_bin`, `p_mid`, `outcome`,
#'   `taste`, `strength`, `strength_raw`, `lo`, `hi`, `n_worlds`.
summarize_contest <- function(batch_raw,
                              batch_label,
                              F_chars = 7L,
                              ext_config,
                              n_boot = 200L) {
  n_p_bins     <- as.integer(ext_config$contest_p_bins)
  n_taste_bins <- as.integer(ext_config$contest_taste_bins)

  p_bins <- .make_equal_bins(batch_raw$p, lo = 0.0, hi = 2.0, n_bins = n_p_bins)
  b_bins <- .make_equal_bins(batch_raw$beta, lo = 1 / F_chars, hi = 1.0, n_bins = n_taste_bins)
  a_bins <- .make_equal_bins(batch_raw$alpha, lo = 1 / F_chars, hi = 1.0, n_bins = n_taste_bins)

  df <- batch_raw |>
    dplyr::mutate(
      p_bin     = p_bins$bin_id,
      p_mid     = p_bins$bin_mid,
      beta_bin  = b_bins$bin_id,
      alpha_bin = a_bins$bin_id
    )

  outcomes <- c("n_firms", "mod_whole", "mod_whole_sw")
  t_vals   <- sort(unique(df$t))
  p_lookup <- df |>
    dplyr::distinct(p_bin, p_mid) |>
    dplyr::arrange(p_bin)

  rows <- list()
  k_row <- 0L

  for (tt in t_vals) {
    df_t <- df[df$t == tt, , drop = FALSE]
    for (pb_idx in seq_len(nrow(p_lookup))) {
      pb   <- p_lookup$p_bin[[pb_idx]]
      pmid <- p_lookup$p_mid[[pb_idx]]
      sub  <- df_t[df_t$p_bin == pb, , drop = FALSE]

      for (out_name in outcomes) {
        y_vec <- sub[[out_name]]

        st_b <- .compute_strength_with_boot(y_vec, sub$beta_bin, n_taste_bins, n_boot)
        st_a <- .compute_strength_with_boot(y_vec, sub$alpha_bin, n_taste_bins, n_boot)

        k_row <- k_row + 1L
        rows[[k_row]] <- tibble::tibble(
          batch        = batch_label,
          t            = as.integer(tt),
          p_bin        = as.integer(pb),
          p_mid        = pmid,
          outcome      = out_name,
          taste        = "Customer focus (beta)",
          strength     = st_b$strength,
          strength_raw = st_b$strength_raw,
          lo           = st_b$lo,
          hi           = st_b$hi,
          n_worlds     = st_b$n_worlds
        )

        k_row <- k_row + 1L
        rows[[k_row]] <- tibble::tibble(
          batch        = batch_label,
          t            = as.integer(tt),
          p_bin        = as.integer(pb),
          p_mid        = pmid,
          outcome      = out_name,
          taste        = "Investor focus (alpha)",
          strength     = st_a$strength,
          strength_raw = st_a$strength_raw,
          lo           = st_a$lo,
          hi           = st_a$hi,
          n_worlds     = st_a$n_worlds
        )
      }
    }
  }

  dplyr::bind_rows(rows) |>
    dplyr::mutate(
      taste = factor(
        taste,
        levels = c("Customer focus (beta)", "Investor focus (alpha)")
      )
    )
}

#' Summarize 2D (beta x alpha) interaction map near p = 1 in Batch C (Figure 6)
#'
#' Filters Batch C to `p` inside `ext_config$map_p_window` (default `[0.8, 1.2]`)
#' and bins `(beta, alpha)` into an `n_bins_2d x n_bins_2d` grid on `[1/F, 1]^2`.
#'
#' @param batch_c_raw Combined Batch C raw tibble.
#' @param F_chars Integer features per block (default `7L`).
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble of 2D cell means and counts across `t`.
summarize_map_2d <- function(batch_c_raw, F_chars = 7L, ext_config) {
  p_win <- ext_config$map_p_window
  sub_c <- batch_c_raw |>
    dplyr::filter(p >= p_win[[1L]], p <= p_win[[2L]])

  b_bins <- .make_equal_bins(sub_c$beta, lo = 1 / F_chars, hi = 1.0, n_bins = ext_config$n_bins_2d)
  a_bins <- .make_equal_bins(sub_c$alpha, lo = 1 / F_chars, hi = 1.0, n_bins = ext_config$n_bins_2d)

  metrics <- c("n_firms", "mod_whole", "mod_whole_sw", "mod_cust", "mod_inv")

  sub_c |>
    dplyr::mutate(
      beta_bin  = b_bins$bin_id,
      beta_mid  = b_bins$bin_mid,
      alpha_bin = a_bins$bin_id,
      alpha_mid = a_bins$bin_mid
    ) |>
    .summarize_metrics_by(
      c("t", "beta_bin", "beta_mid", "alpha_bin", "alpha_mid"),
      metrics
    )
}

#' Summarize "More money or different money?" across Batches A, B, C (Figure 7)
#'
#' Bins `p` into `ext_config$contest_p_bins` equal-width bands on `[0, 2]` for
#' Batches A, B, and C. Batch A uses the shared starting worlds' `p` as a direct
#' counterfactual baseline (`B - A` isolates extra money; `C - B` isolates
#' investor governance vs self-funding).
#'
#' @param batch_a_raw Batch A raw tibble.
#' @param batch_b_raw Batch B raw tibble.
#' @param batch_c_raw Batch C raw tibble.
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble with world-level means & 95% CIs by `(batch_label, t, p_mid)`.
summarize_money_comparison <- function(batch_a_raw,
                                       batch_b_raw,
                                       batch_c_raw,
                                       ext_config) {
  batch_levels <- c(
    "A. Original (cust = 1)",
    "B. Self-funded (cust = 1 + p)",
    "C. Investors (cust = 1, inv = p)"
  )

  combined <- dplyr::bind_rows(
    batch_a_raw |> dplyr::mutate(batch_label = batch_levels[[1L]]),
    batch_b_raw |> dplyr::mutate(batch_label = batch_levels[[2L]]),
    batch_c_raw |> dplyr::mutate(batch_label = batch_levels[[3L]])
  ) |>
    dplyr::mutate(batch_label = factor(batch_label, levels = batch_levels))

  p_bins <- .make_equal_bins(combined$p, lo = 0.0, hi = 2.0, n_bins = ext_config$contest_p_bins)

  metrics <- c("n_firms", "mod_cust", "mod_cust_sw", "mod_whole", "cash", "components")

  combined |>
    dplyr::mutate(
      p_bin = p_bins$bin_id,
      p_mid = p_bins$bin_mid
    ) |>
    .summarize_metrics_by(c("batch_label", "t", "p_bin", "p_mid"), metrics)
}

#' Summarize period-1 early losers' 3 fates & early winners' survival (Figure 8)
#'
#' Computes world-level proportions (one world = one observation) of period-1
#' early losers (`S_{j,1} == 0`) ending up *Dead*, *Alive without customers*,
#' or *Alive with customers*, alongside period-1 early winners' (`S_{j,1} > 0`)
#' survival rate across Batches A, B, and C.
#'
#' @param batch_a_raw Batch A raw tibble.
#' @param batch_b_raw Batch B raw tibble.
#' @param batch_c_raw Batch C raw tibble.
#' @return A list with two tidy tibbles: `losers` (long format for stacked bars)
#'   and `winners` (survival rate & 95% CI).
summarize_early_fates <- function(batch_a_raw, batch_b_raw, batch_c_raw) {
  batch_levels <- c(
    "A. Original",
    "B. Self-funded",
    "C. Investors"
  )

  combined <- dplyr::bind_rows(
    batch_a_raw |> dplyr::mutate(batch_label = batch_levels[[1L]]),
    batch_b_raw |> dplyr::mutate(batch_label = batch_levels[[2L]]),
    batch_c_raw |> dplyr::mutate(batch_label = batch_levels[[3L]])
  ) |>
    dplyr::mutate(
      batch_label     = factor(batch_label, levels = batch_levels),
      n_early_winners = winner_dead + winner_alive_no_cust + winner_alive_with_cust,
      p_loser_dead    = dplyr::if_else(n_early_losers > 0L, loser_dead / n_early_losers, NA_real_),
      p_loser_no_cust = dplyr::if_else(n_early_losers > 0L, loser_alive_no_cust / n_early_losers, NA_real_),
      p_loser_w_cust  = dplyr::if_else(n_early_losers > 0L, loser_alive_with_cust / n_early_losers, NA_real_),
      p_win_survived  = dplyr::if_else(
        n_early_winners > 0L,
        (winner_alive_no_cust + winner_alive_with_cust) / n_early_winners,
        NA_real_
      ),
      p_win_w_cust    = dplyr::if_else(
        n_early_winners > 0L,
        winner_alive_with_cust / n_early_winners,
        NA_real_
      )
    )

  fate_metrics <- c(
    "p_loser_dead", "p_loser_no_cust", "p_loser_w_cust",
    "p_win_survived", "p_win_w_cust"
  )
  wide <- .summarize_metrics_by(combined, c("batch_label", "t"), fate_metrics)

  fate_levels <- c("Dead", "Alive without customers", "Alive with customers")

  losers <- dplyr::bind_rows(
    wide |>
      dplyr::transmute(
        batch_label, t,
        fate = fate_levels[[1L]],
        prop = p_loser_dead_mean,
        se   = p_loser_dead_se,
        lo   = p_loser_dead_lo,
        hi   = p_loser_dead_hi,
        n    = p_loser_dead_n
      ),
    wide |>
      dplyr::transmute(
        batch_label, t,
        fate = fate_levels[[2L]],
        prop = p_loser_no_cust_mean,
        se   = p_loser_no_cust_se,
        lo   = p_loser_no_cust_lo,
        hi   = p_loser_no_cust_hi,
        n    = p_loser_no_cust_n
      ),
    wide |>
      dplyr::transmute(
        batch_label, t,
        fate = fate_levels[[3L]],
        prop = p_loser_w_cust_mean,
        se   = p_loser_w_cust_se,
        lo   = p_loser_w_cust_lo,
        hi   = p_loser_w_cust_hi,
        n    = p_loser_w_cust_n
      )
  ) |>
    dplyr::mutate(fate = factor(fate, levels = fate_levels))

  winners <- wide |>
    dplyr::transmute(
      batch_label, t,
      surv_mean       = p_win_survived_mean,
      surv_se         = p_win_survived_se,
      surv_lo         = p_win_survived_lo,
      surv_hi         = p_win_survived_hi,
      with_cust_mean  = p_win_w_cust_mean,
      with_cust_se    = p_win_w_cust_se,
      with_cust_lo    = p_win_w_cust_lo,
      with_cust_hi    = p_win_w_cust_hi,
      n               = p_win_survived_n
    )

  list(
    losers  = losers,
    winners = winners
  )
}

#' Summarize cross-block architectural spillover vs p in Batch C (Figure 9)
#'
#' Bins `p` into `ext_config$n_bins_1d` equal-width bands on `[0, 2]` and
#' computes world-level means & 95% CIs of `spillover` (pure-chance baseline =
#' 3.5), `new_pleio_cust`, `new_pleio_whole`, and `n_arch_success`.
#'
#' @param batch_c_raw Combined Batch C raw tibble.
#' @param ext_config Named list of extension configuration settings.
#' @return A tidy tibble grouped by `(t, p_bin, p_mid)`.
summarize_spillover <- function(batch_c_raw, ext_config) {
  p_bins <- .make_equal_bins(batch_c_raw$p, lo = 0.0, hi = 2.0, n_bins = ext_config$n_bins_1d)

  metrics <- c("spillover", "new_pleio_cust", "new_pleio_whole", "n_arch_success")

  batch_c_raw |>
    dplyr::mutate(
      p_bin = p_bins$bin_id,
      p_mid = p_bins$bin_mid
    ) |>
    .summarize_metrics_by(c("t", "p_bin", "p_mid"), metrics)
}
