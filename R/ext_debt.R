# ==============================================================================
# R/ext_debt.R
# Stage 2 Extension S2: Search Debt Credit Line (D-4)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_rng.R, R/core_engine.R
#
# Rule (locked D-4):
#   1. Paid architectural tries continue while R_j > -D (`config$debt_limit`).
#   2. Sales repay automatically through the core accounting R_j <- R_j + q_j(t).
#   3. The exit rule z_j >= 3 is unchanged; exiting firms leave debt unpaid.
#
# D = 0 reduces to the S0 gate R_j > 0. S2 itself draws no random numbers; the
# extra tries it allows draw on `"search_add"` inside the core addition step.
# ==============================================================================

#' S2 paid-search budget gate (`R_j > -D`)
s2_can_attempt_arch <- function(firm, config) {
  firm$resources > -as.integer(config$debt_limit)
}

#' S2 period invariants after Step 4 (zero RNG, returns `firm` unchanged)
#'
#' `resources_before` is R_j after this period's sales and before any paid try.
s2_check_invariants <- function(firm, inno_res, resources_before, t, config) {
  D <- as.integer(config$debt_limit)
  if (firm$resources < -D) {
    stop(sprintf("S2 invariant violated: firm %d at t = %d has R = %d < -D = %d.",
                 firm$id, as.integer(t), firm$resources, -D))
  }
  if (inno_res$paid_tries > resources_before + D) {
    stop(sprintf("S2 invariant violated: firm %d at t = %d made %d paid tries > R + D = %d.",
                 firm$id, as.integer(t), inno_res$paid_tries, resources_before + D))
  }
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
