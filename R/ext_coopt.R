# ==============================================================================
# R/ext_coopt.R
# Stage 2 Extension S3: Component Co-option / Bricolage (D-5, D-6, D-7)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_rng.R, R/core_landscape.R, R/core_engine.R
#
# Rule (locked D-5, D-6):
#   1. Redundant components of firm j for its target characteristic f*:
#      C_j = {g : A_j(f*, g) = 0 and max_{f : A_j(f, g) = 1} beta_bar_{j,f} < theta}.
#   2. Each initial firm draws a fixed propensity p_c ~ U(0,1) at t = 0.
#   3. On each paid try with C_j non-empty, attempt co-option with probability
#      p_c, otherwise standard addition. With C_j empty, always addition.
#   4. Co-option picks g in C_j uniformly, sets A_j(f*, g) = 1, redraws only
#      w_{f*} ~ U(0,1), and is accepted iff the new w_{f*} is strictly higher.
#
# Open switch D-7 (Exp 2 entrants): `config$inherit_propensity` FALSE = redraw
# p_c ~ U(0,1) (default), TRUE = inherit the incumbent's p_c.
#
# All S3 draws are on `"search_coopt"`. Loading these hooks switches S3 ON; set
# `extra = list(fixed_p_c = 0)` in `make_sim_config()` for the OFF configuration.
# A fixed p_c applies to initial firms and entrants and draws nothing.
# ==============================================================================

# Same tolerance as the core's f* tie-break: beta_bar = 1/F up to rounding must
# count as 1/F, so that C_j is empty under flat tastes
S3_BETA_TOL <- 1e-12

#' Return the configured fixed propensity, or NULL when p_c ~ U(0,1) is drawn
s3_fixed_p_c <- function(config) {
  p_fix <- config$extra[["fixed_p_c"]]
  if (is.null(p_fix)) {
    return(NULL)
  }
  if (!is.numeric(p_fix) || length(p_fix) != 1L || is.na(p_fix) || p_fix < 0 || p_fix > 1) {
    stop("`config$extra$fixed_p_c` must be NULL or a single number in [0, 1].")
  }
  as.numeric(p_fix)
}

# Fixed propensity if configured, else one U(0,1) draw on `"search_coopt"`
.s3_new_propensity <- function(rng, config) {
  p_fix <- s3_fixed_p_c(config)
  if (!is.null(p_fix)) {
    return(p_fix)
  }
  with_rng_stream(rng, "search_coopt", stats::runif(1L))
}

#' S3 propensity of an initial firm (t = 0)
s3_init_propensity <- function(firm, firm_id, rng, config) {
  .s3_new_propensity(rng, config)
}

#' S3 propensity of an Exp 2 entrant (open switch D-7)
s3_entrant_propensity <- function(entrant, incumbent, rng, config) {
  if (isTRUE(config$inherit_propensity)) {
    return(incumbent$p_c)
  }
  .s3_new_propensity(rng, config)
}

#' Redundant component set C_j for target characteristic `f_star`
#'
#' @return Integer vector of component (column) indices, possibly empty.
s3_redundant_set <- function(A, f_star, beta_bar, theta) {
  # beta_bar recycles down each column of A, so column g keeps beta_bar only
  # on the characteristics that component g affects
  max_beta <- apply(A * beta_bar, 2L, max)
  which(A[f_star, ] == 0L & max_beta < theta - S3_BETA_TOL)
}

#' S3 paid architectural attempt: co-option with probability p_c, else addition
#'
#' `firm$resources` has already been reduced by 1 by the core loop.
s3_attempt_arch_step <- function(firm, f_star, beta_bar, rng, config, fallback_addition_fn) {
  if (firm$p_c <= 0) {
    return(fallback_addition_fn(firm, f_star, beta_bar, rng))
  }
  C_j <- s3_redundant_set(firm$A, f_star, beta_bar, config$theta)
  if (length(C_j) == 0L) {
    return(fallback_addition_fn(firm, f_star, beta_bar, rng))
  }

  draw <- with_rng_stream(rng, "search_coopt", {
    if (stats::runif(1L) < firm$p_c) {
      g     <- C_j[sample.int(length(C_j), size = 1L)]
      w_new <- stats::runif(1L)
      list(g = g, w_new = w_new)
    } else {
      NULL
    }
  })
  if (is.null(draw)) {
    return(fallback_addition_fn(firm, f_star, beta_bar, rng))
  }

  accepted  <- draw$w_new > firm$w[f_star]
  new_pleio <- NA_integer_
  if (accepted) {
    firm$A[f_star, draw$g] <- 1L
    # Row f* now depends on one more component: start a fresh lookup table
    firm      <- reset_char_table_cow(firm, f_star, draw$w_new)
    new_pleio <- as.integer(sum(firm$A[, draw$g]))
  }

  list(
    firm        = firm,
    accepted    = accepted,
    action_type = "coopt",
    new_pleio   = new_pleio
  )
}

#' Construct the S3 hook registry (composable via `merge_hooks()`)
make_s3_hooks <- function() {
  make_hooks(
    init_firm_propensity    = s3_init_propensity,
    entrant_firm_propensity = s3_entrant_propensity,
    attempt_arch_step       = s3_attempt_arch_step
  )
}
