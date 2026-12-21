# ==============================================================================
# R/ext_debt.R
# Stage 2 Extension S2: Search Debt Credit Line (D-4)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_rng.R, R/core_engine.R
#
# Rule (D-4, revised by the author on 2026-12-21):
#   1. A firm with R_j > 0 pays for paid architectural tries as in S0.
#   2. A firm with R_j <= 0 may make at most ONE try on credit per period
#      (R_j <- R_j - 1), and never below the floor -D (`config$debt_limit`).
#      A firm at R_j = -D cannot spend until sales bring R_j back above -D.
#   3. Sales repay automatically through the core accounting R_j <- R_j + q_j(t).
#   4. The exit rule z_j >= 3 is unchanged; exiting firms leave debt unpaid.
#
# The earlier rule let a firm keep trying in one period until R_j = -D. Because
# a single sale resets the exit counter, the floor -D is what bounds the debt.
#
# D = 0 reduces to the S0 gate R_j > 0. S2 itself draws no random numbers; the
# extra tries it allows draw on `"search_add"` inside the core addition step.
#
# "One credit try per period" needs the number of tries already made in the
# current period. The post-innovation hook stores `cum_paid_tries` at the end
# of every innovation step (`s2_paid_mark`), so the gate can count this
# period's tries without any change to the core.
# ==============================================================================

#' Paid tries the firm has made so far in the current period
s2_tries_this_period <- function(firm) {
  made <- if (is.null(firm$cum_paid_tries)) 0L else firm$cum_paid_tries
  mark <- if (is.null(firm$s2_paid_mark)) 0L else firm$s2_paid_mark
  made - mark
}

#' S2 paid-search budget gate
#'
#' TRUE if R_j > 0. Otherwise TRUE only for the first try on credit in this
#' period and only if R_j > -D. A firm at R_j = 0 may still have paid its
#' earlier tries this period from positive resources, so it has not used credit
#' yet; a firm below 0 after a try this period has.
s2_can_attempt_arch <- function(firm, config) {
  R <- firm$resources
  if (R > 0L) {
    return(TRUE)
  }
  R > -as.integer(config$debt_limit) && (R == 0L || s2_tries_this_period(firm) == 0L)
}

#' Largest number of paid tries allowed in one period, given R_j before the tries
s2_max_tries <- function(resources_before, D) {
  max(resources_before, 0L) + as.integer(resources_before > -D)
}

#' S2 period invariants after Step 4 (zero RNG)
#'
#' `resources_before` is R_j after this period's sales and before any paid try.
#' Returns `firm` with `s2_paid_mark` set, so the next period starts its count.
s2_check_invariants <- function(firm, inno_res, resources_before, t, config) {
  D <- as.integer(config$debt_limit)
  if (firm$resources < -D) {
    stop(sprintf("S2 invariant violated: firm %d at t = %d has R = %d < -D = %d.",
                 firm$id, as.integer(t), firm$resources, -D))
  }
  if (inno_res$paid_tries > s2_max_tries(resources_before, D)) {
    stop(sprintf("S2 invariant violated: firm %d at t = %d made %d paid tries from R = %d (D = %d).",
                 firm$id, as.integer(t), inno_res$paid_tries, resources_before, D))
  }
  firm$s2_paid_mark <- firm$cum_paid_tries
  firm
}

#' Create an empty debt tracker (one per world; pass to `make_s2_hooks()`)
new_debt_tracker <- function() {
  tracker      <- new.env(parent = emptyenv())
  tracker$rows <- list()
  class(tracker) <- c("s2_debt_tracker", "environment")
  tracker
}

#' Return the tracker log as a data frame, one row per surviving firm and period
#'
#' Firms that exit in period t skip Step 4, so they have no row for that period.
debt_tracker_log <- function(tracker) {
  cols <- c("t", "firm_id", "resources_before", "resources_after",
            "paid_tries", "comp_accepted", "arch_accepted")
  mat <- if (length(tracker$rows) > 0L) {
    do.call(rbind, tracker$rows)
  } else {
    matrix(integer(0L), nrow = 0L, ncol = length(cols))
  }
  colnames(mat) <- cols
  as.data.frame(mat)
}

#' Firm-level debt diagnostics for one world
#'
#' @param run A `co_evo_run` from `run_world()`.
#' @param tracker The `new_debt_tracker()` that was passed to that run's hooks.
#' @return Data frame, one row per firm:
#'   `used_debt`  : R_j < 0 at least once;
#'   `first_debt_t`: first period that ended with R_j < 0;
#'   `recovered`  : sales later brought R_j back to >= 0 at least once;
#'   `rescued`    : `used_debt` and still alive at the horizon T;
#'   `unpaid_debt`: debt outstanding at exit or at T.
debt_diagnostics <- function(run, tracker) {
  fs  <- run$firms_summary
  log <- debt_tracker_log(tracker)

  if (anyDuplicated(log[c("t", "firm_id")]) > 0L) {
    stop("Debt tracker holds more than one world; use a new tracker for each run.")
  }

  in_debt   <- log[log$resources_after < 0L, , drop = FALSE]
  first_t   <- tapply(in_debt$t, factor(in_debt$firm_id, levels = fs$firm_id), min)
  first_t   <- as.integer(first_t)
  log_first <- first_t[match(log$firm_id, fs$firm_id)]
  back      <- !is.na(log_first) & log$t > log_first & log$resources_before >= 0L

  used_debt <- fs$min_resources < 0L
  if (!identical(used_debt, !is.na(first_t))) {
    stop("Debt tracker does not belong to this run.")
  }

  data.frame(
    firm_id      = fs$firm_id,
    birth_t      = fs$birth_t,
    exit_t       = fs$exit_t,
    alive        = fs$alive,
    used_debt    = used_debt,
    first_debt_t = first_t,
    recovered    = fs$firm_id %in% log$firm_id[back],
    rescued      = used_debt & fs$alive,
    unpaid_debt  = pmax(0L, -fs$resources)
  )
}

#' Construct the S2 hook registry (composable via `merge_hooks()`)
#'
#' @param tracker Optional `new_debt_tracker()`. Recording never changes the run.
make_s2_hooks <- function(tracker = NULL) {
  if (!is.null(tracker) && !inherits(tracker, "s2_debt_tracker")) {
    stop("`tracker` must be NULL or created via `new_debt_tracker()`.")
  }

  post_fn <- if (is.null(tracker)) {
    s2_check_invariants
  } else {
    function(firm, inno_res, resources_before, t, config) {
      tracker$rows[[length(tracker$rows) + 1L]] <- c(
        as.integer(t), firm$id, resources_before, firm$resources,
        inno_res$paid_tries, inno_res$comp_accepted, as.integer(inno_res$arch_accepted)
      )
      s2_check_invariants(firm, inno_res, resources_before, t, config)
    }
  }

  make_hooks(
    can_attempt_arch   = s2_can_attempt_arch,
    post_firm_innovate = post_fn
  )
}
