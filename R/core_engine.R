# ==============================================================================
# R/core_engine.R
# Pure S0 Baseline Simulation Engine + 5th Demand Regime (D-1) + Pluggable
# Stage 2 Extension Hook Registry (S1, S2, S3 — All OFF by Default)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_rng.R, R/core_landscape.R, R/core_observer.R
#
# ==============================================================================
# STAGE 2 HOOK INTERFACE CONTRACT (NO EDITS TO R/core_*.R REQUIRED)
# ==============================================================================
# Stage 2 builders (`R/ext_noise.R`, `R/ext_debt.R`, `R/ext_coopt.R`) register
# callbacks via `make_hooks(...)` and compose them across the 2x2x2 factorial
# via `merge_hooks(...)`:
#
# 1. `market_choice` (Owner: S1 / `R/ext_noise.R`):
#      Signature : function(W_mat, W_thresh, rng, config) -> integer(I_cons)
#      Inputs    :
#        - `W_mat`    : numeric matrix [I_cons x J_alive] of noiseless W_j^i(t)
#        - `W_thresh` : numeric vector [I_cons] of consumer thresholds W^i
#        - `rng`      : world `core_rng_streams` (MUST draw ONLY on `"choice_noise"`)
#        - `config`   : `co_evo_config` list (`config$delta`, `config$mu`)
#      Output    : integer vector of length `I_cons` with values in `0:J_alive`
#                  (`0L` = no purchase when A_i(t) is empty; `1..J_alive` = chosen
#                  column in `W_mat`). Note: when `mu == 0`, delegating to
#                  `core_market_choice_s0(W_mat, W_thresh, rng)` guarantees
#                  exact bit-for-bit nesting with S0.
#
# 2. `can_attempt_arch` (Owner: S2 / `R/ext_debt.R`):
#      Signature : function(firm, config) -> logical(1)
#      Output    : `TRUE` iff firm may spend 1 resource for a paid architectural
#                  attempt (S0 default: `firm$resources > 0L`; S2:
#                  `firm$resources > -as.integer(config$debt_limit)`).
#
# 3. `post_firm_innovate` (Optional audit callback, chainable across S2/S3):
#      Signature : function(firm, inno_res, resources_before, t, config) -> firm
#      Purpose   : Zero-RNG invariant checks / custom firm diagnostics after Step 4.
#
# 4. `init_firm_propensity` (Owner: S3 / `R/ext_coopt.R`):
#      Signature : function(firm, firm_id, rng, config) -> numeric(1)
#      Purpose   : Assigns `firm$p_c` at t = 0. MUST draw ONLY on `"search_coopt"`
#                  (or 0 draws when `p_c = 0` fixed), keeping `"init"` untouched.
#
# 5. `entrant_firm_propensity` (Owner: S3 / `R/ext_coopt.R`, D-7 open switch):
#      Signature : function(entrant, incumbent, rng, config) -> numeric(1)
#      Purpose   : Assigns `entrant$p_c` on Exp 2 entry. Respects
#                  `config$inherit_propensity` (`FALSE` = redraw on `"search_coopt"`;
#                  `TRUE` = inherit `incumbent$p_c` with zero RNG), keeping
#                  `"entry"` stream untouched.
#
# 6. `attempt_arch_step` (Owner: S3 / `R/ext_coopt.R`):
#      Signature : function(firm, f_star, beta_bar, rng, config, fallback_addition_fn)
#                  -> list(firm, accepted, action_type, new_pleio)
#      Purpose   : Executes ONE paid architectural attempt (after `firm$resources`
#                  has already been decremented by 1). When co-option is not taken
#                  (e.g. C_j is empty or Bernoulli(p_{c,j}) on `"search_coopt"`
#                  selects addition), call `fallback_addition_fn(firm, f_star, beta_bar, rng)`
#                  which executes standard component addition strictly on `"search_add"`.
# ==============================================================================

CORE_HOOK_SLOTS <- c(
  "market_choice",
  "can_attempt_arch",
  "post_firm_innovate",
  "init_firm_propensity",
  "entrant_firm_propensity",
  "attempt_arch_step"
)

#' Construct a validated simulation configuration (`co_evo_config`)
#'
#' @param F_chars Integer number of product characteristics (default 7L).
#' @param I_cons Integer number of consumers (default `10L * F_chars` = 70L).
#' @param J0_firms Integer number of initial firms at t=0 (default `F_chars` = 7L).
#' @param T_periods Integer simulation horizon (Exp 1: 30L; Exp 2: 120L).
#' @param regime Demand regime identifier (`"diffuse"`/`"1/F"`, `"moderate"`/`"0.5"`,
#'   `"high"`/`"0.7"`, `"polarized"`/`"1.0"`, `"mixed"`/`"D-1"`, `"evolving"`,
#'   or numeric scalar in `[1/F, 1]`).
#' @param beta_schedule Optional explicit numeric vector of length `T_periods`.
#' @param transitions Optional length-3 integer transition vector for Exp 2
#'   (e.g., `c(30L, 60L, 90L)`, `c(15L, 60L, 105L)`, `c(45L, 60L, 75L)`).
#' @param allow_entry Logical; `FALSE` for Exp 1, `TRUE` for Exp 2.
#' @param n_entrants Integer entrants per period when `allow_entry = TRUE` (default 3L).
#' @param exit_threshold Integer consecutive zero-sales streak causing exit (default 3L).
#' @param observer Logical; when `TRUE` (default), computes Pillar 0 Observer metrics.
#' @param delta Numeric S1 calibration gap parameter (default 0.0 = OFF).
#' @param mu Numeric S1 Gumbel scale parameter (default `delta / log(9)` = 0.0 = OFF).
#' @param debt_limit Integer S2 search debt ceiling D (default 0L = OFF).
#' @param theta Numeric S3 redundancy threshold (default `1 / F_chars`).
#' @param inherit_propensity Logical D-7 open switch for Exp 2 entrant propensity
#'   (`FALSE` = redraw fresh per entrant [default]; `TRUE` = inherit from parent).
#' @param entrant_propensity_mode Optional alias `c("redraw", "inherit")` synced
#'   with `inherit_propensity`.
#' @param renewal_horizon Integer post-shift horizon for M-4 renewal (default 10L).
#' @param extra Named list for any custom extension metadata.
make_sim_config <- function(F_chars = 7L,
                            I_cons = 10L * as.integer(F_chars),
                            J0_firms = as.integer(F_chars),
                            T_periods = 30L,
                            regime = "0.5",
                            beta_schedule = NULL,
                            transitions = NULL,
                            allow_entry = FALSE,
                            n_entrants = 3L,
                            exit_threshold = 3L,
                            observer = TRUE,
                            delta = 0.0,
                            mu = if (delta > 0) delta / log(9.0) else 0.0,
                            debt_limit = 0L,
                            theta = 1.0 / as.integer(F_chars),
                            inherit_propensity = FALSE,
                            entrant_propensity_mode = NULL,
                            renewal_horizon = 10L,
                            extra = list()) {
  F_chars        <- as.integer(F_chars)
  I_cons         <- as.integer(I_cons)
  J0_firms       <- as.integer(J0_firms)
  T_periods      <- as.integer(T_periods)
  n_entrants     <- as.integer(n_entrants)
  exit_threshold <- as.integer(exit_threshold)
  debt_limit     <- as.integer(debt_limit)
  renewal_horizon <- as.integer(renewal_horizon)

  if (F_chars < 2L || I_cons < 1L || J0_firms < 1L || T_periods < 1L) {
    stop("Invalid model scale parameters in `make_sim_config()`.")
  }

  # Synchronize D-7 `inherit_propensity` and `entrant_propensity_mode`
  if (!is.null(entrant_propensity_mode)) {
    entrant_propensity_mode <- match.arg(entrant_propensity_mode, c("redraw", "inherit"))
    inherit_propensity <- identical(entrant_propensity_mode, "inherit")
  } else {
    inherit_propensity <- isTRUE(inherit_propensity)
    entrant_propensity_mode <- if (inherit_propensity) "inherit" else "redraw"
  }

  # Resolve demand regime / schedule
  is_mixed <- FALSE
  if (!is.null(transitions)) {
    transitions   <- as.integer(transitions)
    beta_schedule <- make_exp2_schedule(transitions = transitions, T_periods = T_periods, F_chars = F_chars)
    regime_label  <- sprintf("Exp2 (%s)", paste(transitions, collapse = "-"))
  } else if (!is.null(beta_schedule)) {
    beta_schedule <- as.numeric(beta_schedule)
    if (length(beta_schedule) != T_periods) {
      stop("`beta_schedule` must have length equal to `T_periods`.")
    }
    regime_label <- "custom_schedule"
  } else if (is.numeric(regime) && length(regime) == 1L) {
    b_val <- as.numeric(regime)
    beta_schedule <- rep(b_val, T_periods)
    regime_label  <- sprintf("%.4f", b_val)
  } else if (is.character(regime) && length(regime) == 1L) {
    reg_key <- tolower(trimws(regime))
    if (reg_key %in% c("1/f", "1/7", "diffuse", "flat")) {
      beta_schedule <- rep(1.0 / F_chars, T_periods)
      regime_label  <- "1/F (Diffuse)"
    } else if (reg_key %in% c("0.5", "moderate")) {
      beta_schedule <- rep(0.5, T_periods)
      regime_label  <- "0.5 (Moderate)"
    } else if (reg_key %in% c("0.7", "high")) {
      beta_schedule <- rep(0.7, T_periods)
      regime_label  <- "0.7 (High)"
    } else if (reg_key %in% c("1", "1.0", "polarized")) {
      beta_schedule <- rep(1.0, T_periods)
      regime_label  <- "1.0 (Polarized)"
    } else if (reg_key %in% c("mixed", "uniform", "d-1", "d1", "u(1/f,1)")) {
      is_mixed      <- TRUE
      beta_schedule <- rep(NA_real_, T_periods)
      regime_label  <- "U(1/F,1) (Mixed)"
    } else {
      stop(sprintf("Unrecognized `regime`: '%s'.", regime))
    }
  } else {
    stop("Invalid `regime` specification in `make_sim_config()`.")
  }

  cfg <- list(
    F_chars                 = F_chars,
    I_cons                  = I_cons,
    J0_firms                = J0_firms,
    T_periods               = T_periods,
    regime                  = regime,
    regime_label            = regime_label,
    is_mixed_regime         = is_mixed,
    beta_schedule           = beta_schedule,
    transitions             = transitions,
    allow_entry             = isTRUE(allow_entry),
    n_entrants              = n_entrants,
    exit_threshold          = exit_threshold,
    observer                = isTRUE(observer),
    delta                   = as.numeric(delta),
    mu                      = as.numeric(mu),
    debt_limit              = debt_limit,
    theta                   = as.numeric(theta),
    inherit_propensity      = inherit_propensity,
    entrant_propensity_mode = entrant_propensity_mode,
    renewal_horizon         = renewal_horizon,
    m3_freeze_init_1bit     = FALSE,
    extra                   = extra
  )
  class(cfg) <- c("co_evo_config", "list")
  cfg
}

#' Construct a Stage 2 extension hook registry (`co_evo_hooks`)
make_hooks <- function(market_choice = NULL,
                       can_attempt_arch = NULL,
                       post_firm_innovate = NULL,
                       init_firm_propensity = NULL,
                       entrant_firm_propensity = NULL,
                       attempt_arch_step = NULL) {
  hooks <- list(
    market_choice           = market_choice,
    can_attempt_arch        = can_attempt_arch,
    post_firm_innovate      = post_firm_innovate,
    init_firm_propensity    = init_firm_propensity,
    entrant_firm_propensity = entrant_firm_propensity,
    attempt_arch_step       = attempt_arch_step
  )
  for (nm in CORE_HOOK_SLOTS) {
    fn <- hooks[[nm]]
    if (!is.null(fn) && !is.function(fn)) {
      stop(sprintf("Hook slot '%s' must be NULL or a function.", nm))
    }
  }
  class(hooks) <- c("co_evo_hooks", "list")
  hooks
}

#' Compose multiple orthogonal Stage 2 hook registries (e.g. S1 + S2 + S3)
#'
#' Single-owner slots (`market_choice`, `can_attempt_arch`, `init_firm_propensity`,
#' `entrant_firm_propensity`, `attempt_arch_step`) raise an error on duplicate
#' registration; `post_firm_innovate` callbacks are chained in registration order.
merge_hooks <- function(...) {
  hook_lists <- list(...)
  hook_lists <- hook_lists[!vapply(hook_lists, is.null, logical(1L))]
  if (length(hook_lists) == 0L) {
    return(make_hooks())
  }

  merged <- make_hooks()
  post_fns <- list()

  for (hl in hook_lists) {
    if (!inherits(hl, "co_evo_hooks")) {
      stop("All arguments to `merge_hooks()` must be `co_evo_hooks` objects or NULL.")
    }
    for (nm in setdiff(CORE_HOOK_SLOTS, "post_firm_innovate")) {
      if (!is.null(hl[[nm]])) {
        if (!is.null(merged[[nm]])) {
          stop(sprintf("Conflicting hook registrations on single-owner slot '%s'.", nm))
        }
        merged[[nm]] <- hl[[nm]]
      }
    }
    if (!is.null(hl$post_firm_innovate)) {
      post_fns[[length(post_fns) + 1L]] <- hl$post_firm_innovate
    }
  }

  if (length(post_fns) == 1L) {
    merged$post_firm_innovate <- post_fns[[1L]]
  } else if (length(post_fns) > 1L) {
    merged$post_firm_innovate <- function(firm, inno_res, resources_before, t, config) {
      cur <- firm
      for (fn in post_fns) {
        cur <- fn(cur, inno_res, resources_before, t, config)
      }
      cur
    }
  }

  merged
}

#' Core S0 Market Selection (Step 2)
#'
#' Filters acceptable set A_i(t) = {k in 1..J_alive : W_mat[i, k] >= W_thresh[i]}
#' FIRST. If A_i(t) is empty, returns `0L`. Otherwise picks argmax_{k in A_i(t)} W_mat[i, k],
#' breaking exact ties (within 1e-12) uniformly on the `"choice_noise"` stream.
#' Exported so S1 (`mu == 0`) can delegate directly for exact bit-for-bit S0 nesting.
core_market_choice_s0 <- function(W_mat, W_thresh, rng, tie_tol = 1e-12) {
  I_cons  <- nrow(W_mat)
  J_alive <- ncol(W_mat)
  choices <- integer(I_cons)

  if (J_alive == 0L) {
    return(choices)
  }

  for (i in seq_len(I_cons)) {
    row_w <- W_mat[i, ]
    acc_k <- which(row_w >= W_thresh[i])
    n_acc <- length(acc_k)
    if (n_acc == 0L) {
      choices[i] <- 0L
    } else if (n_acc == 1L) {
      choices[i] <- acc_k[1L]
    } else {
      acc_vals <- row_w[acc_k]
      max_val  <- max(acc_vals)
      tied_k   <- acc_k[acc_vals >= (max_val - tie_tol)]
      if (length(tied_k) == 1L) {
        choices[i] <- tied_k[1L]
      } else {
        choices[i] <- with_rng_stream(rng, "choice_noise", {
          tied_k[sample.int(length(tied_k), size = 1L)]
        })
      }
    }
  }

  choices
}

#' Core S0 Paid Architectural Budget Gate (`R_j > 0`)
core_can_attempt_arch_s0 <- function(firm, config = NULL) {
  firm$resources > 0L
}

#' Core S0 Architectural Component Addition Step (Altenberg Constructional Selection)
#'
#' Runs strictly inside `"search_add"` stream:
#'   1. Draws `a_new` in {0,1}^F with `a_new[f_star] = 1` and `a_new[f] ~ Bernoulli(0.5)` for f != f_star.
#'   2. Redraws `w_new[f] ~ Uniform(0,1)` for affected traits (`a_new[f] == 1`).
#'   3. Accepts strictly iff `sum(beta_bar * w_new) > sum(beta_bar * firm$w)`.
#'   4. On acceptance: appends `a_new` to `firm$A`, draws `new_bit in {0,1}` appended
#'      to `firm$x`, and replaces affected row hash environments copy-on-write via
#'      `reset_char_table_cow()`.
#' Exported as `fallback_addition_fn` for Stage 2 S3 (`attempt_arch_step`).
core_attempt_addition <- function(firm, f_star, beta_bar, rng) {
  F_chars   <- nrow(firm$A)
  old_score <- sum(beta_bar * firm$w)

  with_rng_stream(rng, "search_add", {
    a_new <- integer(F_chars)
    a_new[f_star] <- 1L
    other_f <- seq_len(F_chars)[-f_star]
    if (length(other_f) > 0L) {
      a_new[other_f] <- stats::rbinom(length(other_f), size = 1L, prob = 0.5)
    }
    affected <- which(a_new == 1L)

    w_new <- firm$w
    w_new[affected] <- stats::runif(length(affected))
    new_score <- sum(beta_bar * w_new)

    if (new_score > old_score) {
      new_bit <- sample.int(2L, size = 1L) - 1L
      firm$A  <- cbind(firm$A, a_new, deparse.level = 0L)
      storage.mode(firm$A) <- "integer"
      firm$x  <- c(firm$x, new_bit)

      for (f in affected) {
        firm <- reset_char_table_cow(firm, f, w_new[f])
      }
      firm$w <- w_new

      list(
        firm        = firm,
        accepted    = TRUE,
        action_type = "addition",
        new_pleio   = as.integer(sum(a_new))
      )
    } else {
      list(
        firm        = firm,
        accepted    = FALSE,
        action_type = "addition",
        new_pleio   = NA_integer_
      )
    }
  })
}

#' Execute Step 4 Innovation Search for One Surviving Firm (at most 1 accepted change)
innovate_firm_step <- function(firm, rng, config, hooks = NULL, t = 1L) {
  beta_bar         <- firm$last_beta
  resources_before <- firm$resources

  # 1. Target characteristic f* = argmax_f \bar{\beta}_{j,f} (random tie-break on "search_add")
  max_b <- max(beta_bar)
  top_f <- which(beta_bar >= (max_b - 1e-12))
  if (length(top_f) == 1L) {
    f_star <- top_f[1L]
  } else {
    f_star <- with_rng_stream(rng, "search_add", {
      top_f[sample.int(length(top_f), size = 1L)]
    })
  }

  # 2. Free greedy 1-bit component search over {n : A_{j, f* n} = 1}
  poly_idx <- which(firm$A[f_star, ] == 1L)
  comp_res <- with_rng_stream(rng, "search_add", {
    n_poly  <- length(poly_idx)
    w_cands <- numeric(n_poly)
    for (m in seq_len(n_poly)) {
      n_bit <- poly_idx[m]
      x_cand <- firm$x
      x_cand[n_bit] <- 1L - x_cand[n_bit]
      w_cands[m] <- eval_char_perf(firm, f_star, x_cand)
    }

    # Strict improvement over current w_{j, f*}
    imp <- which(w_cands > firm$w[f_star])
    if (length(imp) > 0L) {
      max_w    <- max(w_cands[imp])
      best_set <- imp[w_cands[imp] >= (max_w - 1e-12)]
      chosen_m <- if (length(best_set) == 1L) {
        best_set[1L]
      } else {
        best_set[sample.int(length(best_set), size = 1L)]
      }

      chosen_bit <- poly_idx[chosen_m]
      firm$x[chosen_bit] <- 1L - firm$x[chosen_bit]

      # Update all characteristics affected by flipped component `chosen_bit`
      affected_rows <- which(firm$A[, chosen_bit] == 1L)
      for (f_row in affected_rows) {
        firm$w[f_row] <- eval_char_perf(firm, f_row, firm$x)
      }
      list(firm = firm, improved = TRUE)
    } else {
      list(firm = firm, improved = FALSE)
    }
  })

  firm <- comp_res$firm
  if (comp_res$improved) {
    out <- list(
      firm                   = firm,
      f_star                 = f_star,
      comp_accepted          = 1L,
      paid_tries             = 0L,
      add_tries              = 0L,
      add_accepted           = 0L,
      coopt_tries            = 0L,
      coopt_accepted         = 0L,
      arch_accepted          = FALSE,
      attempts_uncensored    = NA_integer_,
      attempts_within_period = NA_integer_,
      new_pleio              = NA_integer_
    )
    if (!is.null(hooks) && !is.null(hooks$post_firm_innovate)) {
      out$firm <- hooks$post_firm_innovate(out$firm, out, resources_before, t, config)
    }
    return(out)
  }

  # 3. Paid architectural search loop (runs ONLY when component search found no strict improvement)
  can_try_fn <- if (!is.null(hooks) && !is.null(hooks$can_attempt_arch)) {
    hooks$can_attempt_arch
  } else {
    core_can_attempt_arch_s0
  }
  arch_step_fn <- if (!is.null(hooks) && !is.null(hooks$attempt_arch_step)) {
    hooks$attempt_arch_step
  } else {
    NULL
  }

  paid_tries     <- 0L
  add_tries      <- 0L
  add_accepted   <- 0L
  coopt_tries    <- 0L
  coopt_accepted <- 0L
  arch_accepted  <- FALSE
  att_uncensored <- NA_integer_
  att_within     <- NA_integer_
  new_pleio      <- NA_integer_

  if (isTRUE(can_try_fn(firm, config))) {
    run_paid_loop <- function() {
      fm_cur <- firm
      pt_cur <- 0L
      at_cur <- 0L
      aa_cur <- 0L
      ct_cur <- 0L
      ca_cur <- 0L
      ac_cur <- FALSE
      au_cur <- NA_integer_
      aw_cur <- NA_integer_
      np_cur <- NA_integer_

      while (isTRUE(can_try_fn(fm_cur, config))) {
        # Spend 1 resource per attempt
        fm_cur$resources <- fm_cur$resources - 1L
        if (fm_cur$resources < fm_cur$min_resources) {
          fm_cur$min_resources <- fm_cur$resources
        }
        fm_cur$attempts_cur   <- fm_cur$attempts_cur + 1L
        fm_cur$cum_paid_tries <- fm_cur$cum_paid_tries + 1L
        pt_cur                <- pt_cur + 1L

        step_res <- if (is.null(arch_step_fn)) {
          core_attempt_addition(fm_cur, f_star, beta_bar, rng)
        } else {
          arch_step_fn(
            firm                 = fm_cur,
            f_star               = f_star,
            beta_bar             = beta_bar,
            rng                  = rng,
            config               = config,
            fallback_addition_fn = core_attempt_addition
          )
        }

        fm_cur <- step_res$firm
        act    <- step_res$action_type
        acc    <- isTRUE(step_res$accepted)

        if (identical(act, "coopt")) {
          ct_cur <- ct_cur + 1L
          if (acc) ca_cur <- 1L
        } else {
          at_cur <- at_cur + 1L
          if (acc) aa_cur <- 1L
        }

        # Stop immediately on the FIRST accepted architectural change in period t
        if (acc) {
          ac_cur              <- TRUE
          au_cur              <- fm_cur$attempts_cur
          aw_cur              <- pt_cur
          np_cur              <- as.integer(step_res$new_pleio)
          fm_cur$attempts_cur <- 0L
          break
        }
      }

      list(
        firm           = fm_cur,
        paid_tries     = pt_cur,
        add_tries      = at_cur,
        add_accepted   = aa_cur,
        coopt_tries    = ct_cur,
        coopt_accepted = ca_cur,
        arch_accepted  = ac_cur,
        att_uncensored = au_cur,
        att_within     = aw_cur,
        new_pleio      = np_cur
      )
    }

    # In pure S0 (no custom arch_step_fn), open `"search_add"` once across the
    # paid loop to avoid repeated .Random.seed save/restore overhead across 100+
    # tries. When a Stage 2 hook (e.g. S3) is registered, let each hook /
    # fallback_addition_fn enter its own stream so `"search_add"` is never
    # activated or counted on co-option-only turns.
    arch_loop_res <- if (is.null(arch_step_fn)) {
      with_rng_stream(rng, "search_add", run_paid_loop())
    } else {
      run_paid_loop()
    }

    firm           <- arch_loop_res$firm
    paid_tries     <- arch_loop_res$paid_tries
    add_tries      <- arch_loop_res$add_tries
    add_accepted   <- arch_loop_res$add_accepted
    coopt_tries    <- arch_loop_res$coopt_tries
    coopt_accepted <- arch_loop_res$coopt_accepted
    arch_accepted  <- arch_loop_res$arch_accepted
    att_uncensored <- arch_loop_res$att_uncensored
    att_within     <- arch_loop_res$att_within
    new_pleio      <- arch_loop_res$new_pleio
  }

  out <- list(
    firm                   = firm,
    f_star                 = f_star,
    comp_accepted          = 0L,
    paid_tries             = paid_tries,
    add_tries              = add_tries,
    add_accepted           = add_accepted,
    coopt_tries            = coopt_tries,
    coopt_accepted         = coopt_accepted,
    arch_accepted          = arch_accepted,
    attempts_uncensored    = att_uncensored,
    attempts_within_period = att_within,
    new_pleio              = new_pleio
  )

  if (!is.null(hooks) && !is.null(hooks$post_firm_innovate)) {
    out$firm <- hooks$post_firm_innovate(out$firm, out, resources_before, t, config)
  }
  out
}

#' Run One Complete World Simulation (`S0` + Configured Regime + Optional Hooks & Observer)
#'
#' @param world_seed Integer scalar world seed.
#' @param config A `co_evo_config` list created by `make_sim_config()`.
#' @param hooks Optional `co_evo_hooks` list created by `make_hooks()` / `merge_hooks()`.
#' @param replay_seed Optional integer scalar seed for M-3 Fixed-I replays.
#' @return A list of class `"co_evo_run"` containing `world_seed`, `replay_seed`,
#'   `config`, `period_metrics`, `firms_summary`, `consumers`, `rng_snapshot`,
#'   and `observer` (`NULL` when `config$observer = FALSE`).
run_world <- function(world_seed,
                      config = make_sim_config(),
                      hooks = NULL,
                      replay_seed = NULL) {
  if (!inherits(config, "co_evo_config")) {
    stop("`config` must be created via `make_sim_config()`.")
  }
  if (!is.null(hooks) && !inherits(hooks, "co_evo_hooks")) {
    stop("`hooks` must be NULL or created via `make_hooks()` / `merge_hooks()`.")
  }

  F_chars   <- config$F_chars
  I_cons    <- config$I_cons
  J0_firms  <- config$J0_firms
  T_periods <- config$T_periods

  # 1. Create 5 isolated per-world CRN RNG streams
  rng <- create_rng_streams(world_seed = world_seed, replay_seed = replay_seed)

  # 2. Initialize consumers strictly on `"init"` stream in fixed CRN order:
  #    (W^i, f_i, beta_i^mode) so all 5 demand regimes share identical worlds!
  consumers <- with_rng_stream(rng, "init", {
    W_thresh         <- stats::runif(I_cons)
    modal_chars      <- sample.int(F_chars, size = I_cons, replace = TRUE)
    beta_mode_mixed  <- stats::runif(I_cons, min = 1.0 / F_chars, max = 1.0)
    list(
      W_thresh        = W_thresh,
      modal_chars     = modal_chars,
      beta_mode_mixed = beta_mode_mixed
    )
  })

  # 3. Initialize J0_firms at t = 0 (`"init"` stream for x_j & w_j; `"search_coopt"` only if S3 hook active)
  firms <- vector("list", J0_firms)
  for (j in seq_len(J0_firms)) {
    firms[[j]] <- init_firm(
      firm_id = j,
      F_chars = F_chars,
      rng     = rng,
      config  = config,
      hooks   = hooks
    )
  }

  # Optional M-3 configurable switch: pre-populate 1-bit flipped initial neighbor on `"init"`
  if (isTRUE(config$m3_freeze_init_1bit)) {
    firms <- with_rng_stream(rng, "init", {
      for (j in seq_len(J0_firms)) {
        x_alt <- 1L - firms[[j]]$x
        invisible(eval_all_perf(firms[[j]], x_alt))
      }
      firms
    })
  }

  # Precompute constant B matrix if regime is Mixed (D-1)
  B_mixed <- if (config$is_mixed_regime) {
    build_beta_matrix(
      modal_chars = consumers$modal_chars,
      beta_mode   = consumers$beta_mode_mixed,
      F_chars     = F_chars
    )
  } else {
    NULL
  }

  # Initialize Pillar 0 Observer if enabled (zero RNG consumption)
  obs <- if (config$observer) {
    observer_init(
      T_periods       = T_periods,
      n_initial_firms = J0_firms,
      beta_schedule   = if (config$is_mixed_regime) NULL else config$beta_schedule,
      renewal_horizon = config$renewal_horizon
    )
  } else {
    NULL
  }

  market_choice_fn <- if (!is.null(hooks) && !is.null(hooks$market_choice)) {
    hooks$market_choice
  } else {
    NULL
  }

  # Pre-allocate period-level core metrics vectors
  out_beta_mode        <- numeric(T_periods)
  out_n_firms          <- integer(T_periods)
  out_total_sales      <- integer(T_periods)
  out_modularity       <- rep(NA_real_, T_periods)
  out_resources        <- rep(NA_real_, T_periods)
  out_components       <- rep(NA_real_, T_periods)
  out_leader_share     <- numeric(T_periods)
  out_comp_inno        <- integer(T_periods)
  out_paid_tries       <- integer(T_periods)
  out_add_tries        <- integer(T_periods)
  out_add_accepted     <- integer(T_periods)
  out_coopt_tries      <- integer(T_periods)
  out_coopt_accepted   <- integer(T_periods)
  out_att_uncensored   <- rep(NA_real_, T_periods)
  out_att_within       <- rep(NA_real_, T_periods)
  out_new_pleio        <- rep(NA_real_, T_periods)

  for (t in seq_len(T_periods)) {
    # ---- Step 1: Demand Regime Update ----
    if (config$is_mixed_regime) {
      B <- B_mixed
      out_beta_mode[t] <- mean(consumers$beta_mode_mixed)
    } else {
      bm <- config$beta_schedule[t]
      B  <- build_beta_matrix(
        modal_chars = consumers$modal_chars,
        beta_mode   = bm,
        F_chars     = F_chars
      )
      out_beta_mode[t] <- bm
    }

    alive_idx <- which(vapply(firms, `[[`, logical(1L), "alive"))
    J_alive   <- length(alive_idx)

    if (J_alive == 0L) {
      out_n_firms[t]      <- 0L
      out_total_sales[t]  <- 0L
      out_leader_share[t] <- 0.0
      if (!is.null(obs)) {
        observer_step(
          obs         = obs,
          t           = t,
          firms       = firms,
          alive_idx   = integer(0L),
          surv_idx    = integer(0L),
          exited_idx  = integer(0L),
          sales_alive = integer(0L),
          W_mat       = matrix(0.0, nrow = I_cons, ncol = 0L),
          W_prod      = matrix(0.0, nrow = F_chars, ncol = 0L),
          modal_chars = consumers$modal_chars,
          B           = B
        )
      }
      next
    }

    # ---- Step 2: Market Selection ----
    # Build F x J_alive characteristic performance matrix and I x J_alive noiseless W_j^i(t)
    W_prod <- matrix(0.0, nrow = F_chars, ncol = J_alive)
    for (k in seq_len(J_alive)) {
      W_prod[, k] <- firms[[alive_idx[k]]]$w
    }
    W_mat <- B %*% W_prod

    choice_pos <- if (is.null(market_choice_fn)) {
      core_market_choice_s0(W_mat = W_mat, W_thresh = consumers$W_thresh, rng = rng)
    } else {
      market_choice_fn(W_mat = W_mat, W_thresh = consumers$W_thresh, rng = rng, config = config)
    }

    buyers <- which(choice_pos > 0L)
    sales_alive <- if (length(buyers) > 0L) {
      tabulate(choice_pos[buyers], nbins = J_alive)
    } else {
      integer(J_alive)
    }

    # ---- Step 3: Accounting & Exit ----
    exited_idx <- integer(0L)
    for (k in seq_len(J_alive)) {
      idx <- alive_idx[k]
      s_k <- sales_alive[k]
      fm  <- firms[[idx]]

      fm$resources <- fm$resources + s_k
      fm$cum_sales <- fm$cum_sales + s_k

      if (s_k > 0L) {
        fm$zero_streak <- 0L
        fm$ever_sold   <- TRUE
        cust_k         <- buyers[choice_pos[buyers] == k]
        fm$last_beta   <- colMeans(B[cust_k, , drop = FALSE])
      } else {
        fm$zero_streak <- fm$zero_streak + 1L
        if (fm$zero_streak >= config$exit_threshold) {
          fm$alive  <- FALSE
          fm$exit_t <- as.integer(t)
          exited_idx <- c(exited_idx, idx)
        }
      }
      firms[[idx]] <- fm
    }

    surv_idx <- which(vapply(firms, `[[`, logical(1L), "alive"))
    n_surv   <- length(surv_idx)
    tot_s    <- sum(sales_alive)

    out_n_firms[t]      <- n_surv
    out_total_sales[t]  <- tot_s
    out_leader_share[t] <- if (tot_s > 0L) 100.0 * max(sales_alive) / tot_s else 0.0

    if (n_surv > 0L) {
      out_modularity[t] <- mean(vapply(
        firms[surv_idx],
        function(fm) calc_modularity(fm$A, F_chars),
        numeric(1L)
      ))
      out_resources[t]  <- mean(vapply(firms[surv_idx], `[[`, numeric(1L), "resources"))
      out_components[t] <- mean(vapply(firms[surv_idx], function(fm) ncol(fm$A), numeric(1L)))
    }

    # ---- Pillar 0 Observer Snapshot (Noiseless W_mat, Zero RNG) ----
    if (!is.null(obs)) {
      observer_step(
        obs         = obs,
        t           = t,
        firms       = firms,
        alive_idx   = alive_idx,
        surv_idx    = surv_idx,
        exited_idx  = exited_idx,
        sales_alive = sales_alive,
        W_mat       = W_mat,
        W_prod      = W_prod,
        modal_chars = consumers$modal_chars,
        B           = B
      )
    }

    # ---- Step 4: Innovation Search (each surviving firm, <= 1 accepted innovation/period) ----
    att_unc_vec   <- integer(0L)
    att_win_vec   <- integer(0L)
    pleio_vec     <- integer(0L)
    comp_cnt      <- 0L
    paid_cnt      <- 0L
    add_try_cnt   <- 0L
    add_acc_cnt   <- 0L
    coopt_try_cnt <- 0L
    coopt_acc_cnt <- 0L

    for (idx in surv_idx) {
      res <- innovate_firm_step(
        firm   = firms[[idx]],
        rng    = rng,
        config = config,
        hooks  = hooks,
        t      = t
      )
      firms[[idx]]  <- res$firm
      comp_cnt      <- comp_cnt + res$comp_accepted
      paid_cnt      <- paid_cnt + res$paid_tries
      add_try_cnt   <- add_try_cnt + res$add_tries
      add_acc_cnt   <- add_acc_cnt + res$add_accepted
      coopt_try_cnt <- coopt_try_cnt + res$coopt_tries
      coopt_acc_cnt <- coopt_acc_cnt + res$coopt_accepted

      if (res$arch_accepted) {
        att_unc_vec <- c(att_unc_vec, res$attempts_uncensored)
        att_win_vec <- c(att_win_vec, res$attempts_within_period)
        if (!is.na(res$new_pleio)) {
          pleio_vec <- c(pleio_vec, res$new_pleio)
        }
      }
    }

    out_comp_inno[t]      <- comp_cnt
    out_paid_tries[t]     <- paid_cnt
    out_add_tries[t]      <- add_try_cnt
    out_add_accepted[t]   <- add_acc_cnt
    out_coopt_tries[t]    <- coopt_try_cnt
    out_coopt_accepted[t] <- coopt_acc_cnt

    if (length(att_unc_vec) > 0L) {
      out_att_uncensored[t] <- mean(att_unc_vec)
      out_att_within[t]     <- mean(att_win_vec)
    }
    if (length(pleio_vec) > 0L) {
      out_new_pleio[t] <- mean(pleio_vec)
    }

    # ---- Step 5: Entry via Imperfect Imitation (Experiment 2 only) ----
    if (config$allow_entry && config$n_entrants > 0L && tot_s > 0L) {
      probs <- as.numeric(sales_alive) / as.numeric(tot_s)
      for (e in seq_len(config$n_entrants)) {
        parent_pos <- with_rng_stream(rng, "entry", {
          sample.int(J_alive, size = 1L, replace = TRUE, prob = probs)
        })
        parent_idx <- alive_idx[parent_pos]
        new_id     <- length(firms) + 1L
        firms[[new_id]] <- imitate_firm(
          firm_id   = new_id,
          birth_t   = t,
          incumbent = firms[[parent_idx]],
          rng       = rng,
          config    = config,
          hooks     = hooks
        )
      }
    }
  }

  period_metrics <- data.frame(
    t                      = seq_len(T_periods),
    beta_mode              = out_beta_mode,
    n_firms                = out_n_firms,
    total_sales            = out_total_sales,
    modularity             = out_modularity,
    resources              = out_resources,
    components             = out_components,
    leader_share           = out_leader_share,
    comp_innovations       = out_comp_inno,
    paid_tries             = out_paid_tries,
    add_tries              = out_add_tries,
    add_accepted           = out_add_accepted,
    coopt_tries            = out_coopt_tries,
    coopt_accepted         = out_coopt_accepted,
    attempts_uncensored    = out_att_uncensored,
    attempts_within_period = out_att_within,
    new_pleio              = out_new_pleio,
    stringsAsFactors       = FALSE
  )

  n_tot <- length(firms)
  firms_summary <- data.frame(
    firm_id        = vapply(firms, `[[`, integer(1L), "id"),
    birth_t        = vapply(firms, `[[`, integer(1L), "birth_t"),
    exit_t         = vapply(firms, `[[`, integer(1L), "exit_t"),
    parent_id      = vapply(firms, `[[`, integer(1L), "parent_id"),
    alive          = vapply(firms, `[[`, logical(1L), "alive"),
    ever_sold      = vapply(firms, `[[`, logical(1L), "ever_sold"),
    resources      = vapply(firms, `[[`, integer(1L), "resources"),
    min_resources  = vapply(firms, `[[`, integer(1L), "min_resources"),
    zero_streak    = vapply(firms, `[[`, integer(1L), "zero_streak"),
    cum_sales      = vapply(firms, `[[`, integer(1L), "cum_sales"),
    cum_paid_tries = vapply(firms, `[[`, integer(1L), "cum_paid_tries"),
    n_components   = vapply(firms, function(fm) ncol(fm$A), integer(1L)),
    modularity     = vapply(firms, function(fm) calc_modularity(fm$A, F_chars), numeric(1L)),
    p_c            = vapply(firms, `[[`, numeric(1L), "p_c"),
    mean_w         = vapply(firms, function(fm) mean(fm$w), numeric(1L)),
    bitstring      = vapply(firms, function(fm) paste0(fm$x, collapse = ""), character(1L)),
    stringsAsFactors = FALSE
  )

  obs_out <- if (!is.null(obs)) {
    observer_finalize(obs, firms)
  } else {
    NULL
  }

  res <- list(
    world_seed     = as.integer(world_seed),
    replay_seed    = if (is.null(replay_seed)) NA_integer_ else as.integer(replay_seed),
    config         = config,
    period_metrics = period_metrics,
    firms_summary  = firms_summary,
    consumers      = consumers,
    rng_snapshot   = snapshot_rng_streams(rng),
    observer       = obs_out
  )
  class(res) <- c("co_evo_run", "list")
  res
}
