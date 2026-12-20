# ==============================================================================
# R/core_landscape.R
# Generalized NK Product Landscapes, Lazy Memoized Hash Tables, Copy-on-Write
# Table Helpers, Frenken (2006) Modularity, and 5-Regime Consumer Preferences
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# ==============================================================================

#' Compute Frenken (2006) modularity index M_j in [0, 1]
#'
#' Formula:
#'   M_j = 1 - (1 / N_j) * sum_{n=1}^{N_j} log_F(P_n),   P_n = sum_{f=1}^F A_{j,fn}
#'
#' @param A Binary integer/numeric matrix of dimension F x N_j.
#' @param F_chars Integer number of product characteristics F (defaults to nrow(A)).
#' @return Numeric scalar in [0, 1].
calc_modularity <- function(A, F_chars = nrow(A)) {
  N_comp <- ncol(A)
  if (N_comp == 0L) {
    return(NA_real_)
  }
  P_n <- colSums(A)
  if (any(P_n <= 0)) {
    stop("Invalid architecture matrix `A`: every component must affect at least 1 characteristic (P_n >= 1).")
  }
  1.0 - sum(log(P_n, base = F_chars)) / N_comp
}

#' Allocate a fresh lazy memoization hash table for one characteristic row
make_char_table <- function() {
  new.env(hash = TRUE, parent = emptyenv())
}

#' Format the polygeny bitstring hash key for characteristic f
make_polygeny_key <- function(A, f, x_vec) {
  poly_idx <- which(A[f, ] == 1L)
  if (length(poly_idx) == 0L) {
    return("_empty_")
  }
  paste0(x_vec[poly_idx], collapse = "")
}

#' Lazy lookup / Uniform(0,1) draw of performance w_{j,f} given bitstring x_vec
#'
#' NOTE: Must be invoked inside the caller's designated CRN RNG stream
#' (`"init"` at t=0, `"search_add"` during innovation search, `"entry"` at Exp 2
#' entry) if the key may be unvisited.
eval_char_perf <- function(firm, f, x_vec = firm$x) {
  key   <- make_polygeny_key(firm$A, f, x_vec)
  env_f <- firm$tables[[f]]
  val   <- env_f[[key]]
  if (is.null(val)) {
    val <- stats::runif(1L)
    env_f[[key]] <- val
  }
  val
}

#' Evaluate all F characteristic performances for bitstring x_vec
eval_all_perf <- function(firm, x_vec = firm$x) {
  F_chars <- nrow(firm$A)
  out <- numeric(F_chars)
  for (f in seq_len(F_chars)) {
    out[f] <- eval_char_perf(firm, f, x_vec)
  }
  out
}

#' Copy-on-write replacement of row f's hash environment after an accepted
#' architectural modification affecting row f (used by S0 addition and S3 co-option)
#'
#' Allocates a brand-new `new.env(hash = TRUE, parent = emptyenv())` so any
#' incumbent/entrant sharing the prior environment reference is never mutated,
#' seeds the current polygeny configuration with `w_val`, and updates `firm$w[f]`.
reset_char_table_cow <- function(firm, f, w_val) {
  env_f <- make_char_table()
  key_f <- make_polygeny_key(firm$A, f, firm$x)
  env_f[[key_f]] <- as.numeric(w_val)
  firm$tables[[f]] <- env_f
  firm$w[f]        <- as.numeric(w_val)
  firm
}

#' Initialize a new firm at t = 0 with N = 1 fully integrated component (P_1 = F)
#'
#' Runs initial x_j and w_{j,f} draws strictly on `"init"` stream; if an S3
#' `init_firm_propensity` hook is supplied, invokes it (which must draw strictly
#' on `"search_coopt"` when active).
init_firm <- function(firm_id, F_chars, rng, config = NULL, hooks = NULL) {
  A <- matrix(1L, nrow = F_chars, ncol = 1L)
  tables <- replicate(F_chars, make_char_table(), simplify = FALSE)

  firm <- list(
    id             = as.integer(firm_id),
    birth_t        = 0L,
    exit_t         = NA_integer_,
    parent_id      = NA_integer_,
    A              = A,
    x              = integer(1L),
    tables         = tables,
    w              = numeric(F_chars),
    resources      = 0L,
    min_resources  = 0L,
    zero_streak    = 0L,
    alive          = TRUE,
    ever_sold      = FALSE,
    last_beta      = rep(1.0 / F_chars, F_chars),
    p_c            = 0.0,
    attempts_cur   = 0L,
    cum_paid_tries = 0L,
    cum_sales      = 0L
  )

  firm <- with_rng_stream(rng, "init", {
    firm$x <- sample.int(2L, size = 1L) - 1L
    firm$w <- eval_all_perf(firm, firm$x)
    firm
  })

  if (!is.null(hooks) && !is.null(hooks$init_firm_propensity)) {
    p_val <- hooks$init_firm_propensity(
      firm    = firm,
      firm_id = firm$id,
      rng     = rng,
      config  = config
    )
    firm$p_c <- as.numeric(p_val)
  }

  firm
}

#' Imperfectly imitate an incumbent firm for Experiment 2 entry (Step 5)
#'
#' Shallow-copies `incumbent$A` and `incumbent$tables` for copy-on-write sharing,
#' draws random starting bitstring `x in {0,1}^{N_j}` and evaluates `w` strictly
#' on the `"entry"` stream, and sets R = 0, z = 0, uniform 1/F fallback `last_beta`.
#' If an S3 `entrant_firm_propensity` hook is supplied, invokes it for D-7
#' propensity assignment (`"search_coopt"` when redrawn, zero RNG when inherited).
imitate_firm <- function(firm_id, birth_t, incumbent, rng, config = NULL, hooks = NULL) {
  F_chars <- nrow(incumbent$A)
  N_comp  <- ncol(incumbent$A)

  entrant <- list(
    id             = as.integer(firm_id),
    birth_t        = as.integer(birth_t),
    exit_t         = NA_integer_,
    parent_id      = as.integer(incumbent$id),
    A              = incumbent$A,
    x              = integer(N_comp),
    tables         = incumbent$tables, # shallow list copy; rows replaced COW on arch accept
    w              = numeric(F_chars),
    resources      = 0L,
    min_resources  = 0L,
    zero_streak    = 0L,
    alive          = TRUE,
    ever_sold      = FALSE,
    last_beta      = rep(1.0 / F_chars, F_chars),
    p_c            = 0.0,
    attempts_cur   = 0L,
    cum_paid_tries = 0L,
    cum_sales      = 0L
  )

  entrant <- with_rng_stream(rng, "entry", {
    entrant$x <- sample.int(2L, size = N_comp, replace = TRUE) - 1L
    entrant$w <- eval_all_perf(entrant, entrant$x)
    entrant
  })

  if (!is.null(hooks) && !is.null(hooks$entrant_firm_propensity)) {
    p_val <- hooks$entrant_firm_propensity(
      entrant   = entrant,
      incumbent = incumbent,
      rng       = rng,
      config    = config
    )
    entrant$p_c <- as.numeric(p_val)
  }

  entrant
}

#' Build I x F consumer preference weight matrix B(t)
#'
#' Supports both common scalar `beta_mode` (Regimes 1-4 and Exp 2) and
#' consumer-level vector `beta_mode` of length I (Regime 5 / D-1: beta_i^mode ~ U(1/F, 1)).
#' Guarantees every row sums to 1:
#'   B_{i, f_i} = beta_i^mode,  B_{i, f} = (1 - beta_i^mode) / (F - 1) for f != f_i.
build_beta_matrix <- function(modal_chars, beta_mode, F_chars = 7L) {
  I_cons <- length(modal_chars)
  if (length(beta_mode) == 1L) {
    beta_vec <- rep(as.numeric(beta_mode), I_cons)
  } else if (length(beta_mode) == I_cons) {
    beta_vec <- as.numeric(beta_mode)
  } else {
    stop("`beta_mode` must have length 1 or `length(modal_chars)`.")
  }

  if (any(is.na(beta_vec)) || any(beta_vec < (1.0 / F_chars) - 1e-12) || any(beta_vec > 1.0 + 1e-12)) {
    stop("`beta_mode` values must lie inside [1 / F_chars, 1].")
  }

  other_w <- (1.0 - beta_vec) / (F_chars - 1L)
  B <- matrix(other_w, nrow = I_cons, ncol = F_chars)
  B[cbind(seq_len(I_cons), modal_chars)] <- beta_vec
  B
}

#' Build Experiment 2 beta^mode transition schedule (1.0 -> 0.7 -> 0.5 -> 1/F)
#'
#' Step 1 of period t updates beta^mode AT transition periods `transitions`
#' (e.g. c(30, 60, 90), c(15, 60, 105), or c(45, 60, 75)):
#'   - t in 1:(t1 - 1)   : 1.0
#'   - t in t1:(t2 - 1)  : 0.7
#'   - t in t2:(t3 - 1)  : 0.5
#'   - t in t3:T_periods : 1 / F_chars
#' Pre-shift periods are therefore t_pre = transitions - 1 (e.g., 29, 59, 89),
#' matching Section 2.1 Step 1, M-4, and Figure 6 of Frenken & Romagnoli (2026).
make_exp2_schedule <- function(transitions = c(30L, 60L, 90L),
                               T_periods = 120L,
                               F_chars = 7L) {
  transitions <- as.integer(transitions)
  T_periods   <- as.integer(T_periods)
  F_chars     <- as.integer(F_chars)

  if (length(transitions) != 3L || any(is.na(transitions)) ||
      is.unsorted(transitions, strictly = TRUE) ||
      transitions[1L] < 2L || transitions[3L] > T_periods) {
    stop("`transitions` must be a strictly increasing integer vector of length 3 in [2, T_periods].")
  }

  t1 <- transitions[1L]
  t2 <- transitions[2L]
  t3 <- transitions[3L]

  sched <- numeric(T_periods)
  sched[1:(t1 - 1L)]      <- 1.0
  sched[t1:(t2 - 1L)]     <- 0.7
  sched[t2:(t3 - 1L)]     <- 0.5
  sched[t3:T_periods]     <- 1.0 / F_chars
  sched
}

#' Canonical named Experiment 1 regimes (including 5th Demand Regime D-1)
get_exp1_regimes <- function(F_chars = 7L) {
  list(
    diffuse   = list(id = "diffuse",   label = "1/F (Diffuse)",      beta_mode = 1.0 / F_chars, is_mixed = FALSE),
    moderate  = list(id = "moderate",  label = "0.5 (Moderate)",     beta_mode = 0.5,           is_mixed = FALSE),
    high      = list(id = "high",      label = "0.7 (High)",         beta_mode = 0.7,           is_mixed = FALSE),
    polarized = list(id = "polarized", label = "1.0 (Polarized)",    beta_mode = 1.0,           is_mixed = FALSE),
    mixed     = list(id = "mixed",     label = "U(1/F,1) (Mixed)",   beta_mode = NA_real_,      is_mixed = TRUE)
  )
}
