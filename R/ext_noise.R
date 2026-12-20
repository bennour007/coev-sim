# ==============================================================================
# R/ext_noise.R
# Stage 2 Extension S1: Post-Threshold Gumbel Logit Choice Noise (D-2, D-3)
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_rng.R, R/core_engine.R
#
# Rule (locked D-2, D-3):
#   1. Filter A_i(t) = {j : W_j^i >= W^i} on the NOISELESS scores first, so noise
#      never creates or destroys a purchase (market size is preserved).
#   2. For A_i(t) non-empty, buy from argmax_{j in A_i} (W_j^i + mu * eps_j^i),
#      eps_j^i iid Gumbel(0,1), redrawn every period on `"choice_noise"`.
#   3. mu = delta / ln(9): two acceptable products separated by `delta` are
#      ranked correctly with probability 9 / (1 + 9) = 0.90.
#
# The switch is OFF when `config$mu <= 0` or `config$delta <= 0` (handover
# section 3), so a custom `mu` must be passed together with a positive `delta`.
# ==============================================================================

#' Convert the S1 calibration gap `delta` into the Gumbel scale `mu`
s1_mu_from_delta <- function(delta) {
  as.numeric(delta) / log(9.0)
}

#' Is S1 choice noise switched on in this configuration?
s1_is_active <- function(config) {
  config$mu > 0 && config$delta > 0
}

#' Exact multinomial logit choice probabilities over the acceptable set A_i
#'
#' @param w_row Numeric vector of noiseless scores W_j^i for one consumer.
#' @param w_thresh Numeric scalar threshold W^i.
#' @param mu Positive Gumbel scale.
#' @return Numeric vector summing to 1 (all zero when A_i is empty).
s1_logit_probs <- function(w_row, w_thresh, mu) {
  probs <- numeric(length(w_row))
  acc_k <- which(w_row >= w_thresh)
  if (length(acc_k) == 0L) {
    return(probs)
  }
  # Subtract the maximum before exponentiating to avoid overflow at small mu
  expo         <- exp((w_row[acc_k] - max(w_row[acc_k])) / mu)
  probs[acc_k] <- expo / sum(expo)
  probs
}

#' S1 Market Selection: threshold filter first, Gumbel logit choice second
#'
#' @return Integer vector of length `nrow(W_mat)` with values in `0:ncol(W_mat)`
#'   (`0L` = no purchase because A_i(t) is empty).
s1_market_choice <- function(W_mat, W_thresh, rng, config) {
  if (!s1_is_active(config)) {
    return(core_market_choice_s0(W_mat, W_thresh, rng))
  }

  I_cons  <- nrow(W_mat)
  choices <- integer(I_cons)

  # `W_thresh` (length I_cons) recycles down each column of `W_mat`
  acc   <- which(W_mat >= W_thresh)
  n_acc <- length(acc)
  if (n_acc == 0L) {
    return(choices)
  }

  # One shock per acceptable (i, j) pair, in column-major order
  eps <- with_rng_stream(rng, "choice_noise", {
    -log(-log(stats::runif(n_acc)))
  })

  U_mat      <- matrix(-Inf, nrow = I_cons, ncol = ncol(W_mat))
  U_mat[acc] <- W_mat[acc] + config$mu * eps

  buyers <- unique((acc - 1L) %% I_cons + 1L)
  for (i in buyers) {
    choices[i] <- which.max(U_mat[i, ])
  }

  choices
}

#' Construct the S1 hook registry (composable via `merge_hooks()`)
make_s1_hooks <- function() {
  make_hooks(market_choice = s1_market_choice)
}
