# ==============================================================================
# tests/test_s1.R
# Verification Suite for Stage 2 Extension S1 (Task T-2): Gumbel Choice Noise
#   1. Pure library load, configuration switch & hook registry checks
#   2. Nesting: mu = 0 is bit-for-bit identical() to S0 (Exp 1 & Exp 2)
#   3. Threshold invariance: never buy below W^i, market size equals S0
#   4. Logit calibration: two-product 90 % rule & multinomial logit shares
#   5. Stream hygiene: only "choice_noise" ever moves
# Run from the project root: Rscript tests/test_s1.R
# ==============================================================================

test_start_time <- proc.time()[["elapsed"]]

# Minimal self-contained assertion harness (zero external package dependencies)
.test_env <- new.env(parent = emptyenv())
.test_env$pass_count <- 0L

assert_true <- function(cond, msg) {
  if (!isTRUE(cond)) {
    cat(sprintf("  [FAIL] %s\n", msg))
    stop(sprintf("Assertion failed: %s", msg), call. = FALSE)
  }
  .test_env$pass_count <- .test_env$pass_count + 1L
}

assert_identical <- function(a, b, msg) {
  assert_true(identical(a, b), msg)
}

# Build a configuration with an arbitrary mu (delta and mu stay consistent)
make_mu_config <- function(mu, ...) {
  make_sim_config(delta = mu * log(9.0), mu = mu, ...)
}

# Run fn over independent items in parallel. Assertion counts are added up and
# any failure (or a worker that died) stops the suite.
N_CORES <- max(1L, min(as.integer(Sys.getenv("TEST_CORES", unset = "4")),
                       parallel::detectCores(logical = TRUE) - 1L))
run_checks <- function(items, fn) {
  n_before <- .test_env$pass_count
  worker <- function(item) {
    .test_env$pass_count <- 0L
    value <- tryCatch(fn(item), error = function(e) e)
    list(value = value, n_pass = .test_env$pass_count)
  }
  res <- if (.Platform$OS.type == "unix" && N_CORES > 1L) {
    parallel::mclapply(items, worker, mc.cores = N_CORES, mc.preschedule = FALSE)
  } else {
    lapply(items, worker)
  }
  for (r in res) {
    if (!is.list(r) || is.null(r$n_pass)) stop("A parallel worker died.", call. = FALSE)
    if (inherits(r$value, "error")) stop(conditionMessage(r$value), call. = FALSE)
  }
  if (length(res) != length(items)) stop("Missing parallel results.", call. = FALSE)
  .test_env$pass_count <- n_before + sum(vapply(res, `[[`, integer(1L), "n_pass"))
  lapply(res, `[[`, "value")
}

# One item per (configuration, seed) pair
cross_items <- function(cfgs, seeds) {
  unlist(lapply(cfgs, function(cfg) lapply(seeds, function(s) list(cfg = cfg, s = s))),
         recursive = FALSE)
}

EXP1_REGIMES   <- c("1/F", "0.5", "0.7", "1.0", "mixed")
EXP2_SCHEDULES <- list(c(30L, 60L, 90L), c(15L, 60L, 105L), c(45L, 60L, 75L))
OTHER_STREAMS  <- c("init", "search_add", "search_coopt", "entry")

cat("==============================================================================\n")
cat("S1 VERIFICATION SUITE (Task T-2: Post-Threshold Gumbel Choice Noise)\n")
cat("==============================================================================\n\n")

# ------------------------------------------------------------------------------
# SECTION 1: Library Load, Configuration Switch & Hook Registry
# ------------------------------------------------------------------------------
cat("[1/5] Library load, configuration switch & hook registry...\n")

source("R/core_rng.R")
source("R/core_landscape.R")
source("R/core_observer.R")
source("R/core_engine.R")

set.seed(98765, kind = "Mersenne-Twister")
seed_before <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
source("R/ext_noise.R")
assert_identical(seed_before, get(".Random.seed", envir = .GlobalEnv, inherits = FALSE),
                 "Sourcing R/ext_noise.R must not touch global .Random.seed")

s1_hooks <- make_s1_hooks()
assert_true(inherits(s1_hooks, "co_evo_hooks"), "make_s1_hooks() returns co_evo_hooks")
assert_identical(names(Filter(Negate(is.null), unclass(s1_hooks))), "market_choice",
                 "S1 registers the market_choice slot only")
assert_true(is.function(merge_hooks(s1_hooks)$market_choice), "S1 hooks compose via merge_hooks()")

for (d in c(0.05, 0.1, 0.2)) {
  cfg_d <- make_sim_config(delta = d)
  assert_identical(cfg_d$mu, s1_mu_from_delta(d), sprintf("mu = delta / ln 9 at delta = %.2f", d))
  assert_true(s1_is_active(cfg_d), sprintf("S1 active at delta = %.2f", d))
}
assert_true(!s1_is_active(make_sim_config()), "S1 off by default")
assert_true(!s1_is_active(make_sim_config(delta = 0.1, mu = 0)), "S1 off when mu = 0")
assert_true(!s1_is_active(make_sim_config(delta = 0, mu = 0.1)), "S1 off when delta = 0")
cat("  [PASS] Registry, mu = delta / ln 9, and on/off switch verified.\n\n")

# ------------------------------------------------------------------------------
# SECTION 2: Nesting (mu = 0 Bit-for-Bit Identical to S0)
# ------------------------------------------------------------------------------
cat("[2/5] Nesting: mu = 0 with S1 hooks loaded vs S0...\n")

nest_seeds_e1 <- 3001:3020
nest_seeds_e2 <- 4001:4005

check_nest <- function(it) {
  assert_identical(run_world(it$s, it$cfg), run_world(it$s, it$cfg, hooks = s1_hooks),
                   sprintf("Nesting (%s, seed %d)", it$cfg$regime_label, it$s))
}
cfgs_e1 <- lapply(EXP1_REGIMES, function(reg) make_sim_config(T_periods = 30L, regime = reg))
cfgs_e2 <- lapply(EXP2_SCHEDULES, function(tr) {
  make_sim_config(T_periods = 120L, transitions = tr, allow_entry = TRUE)
})
n_nest_e1 <- length(run_checks(cross_items(cfgs_e1, nest_seeds_e1), check_nest))
n_nest_e2 <- length(run_checks(cross_items(cfgs_e2, nest_seeds_e2), check_nest))

# Exact ties are the only S0 draws on "choice_noise": check they nest too
W_tie   <- matrix(0.5, nrow = 200L, ncol = 4L)
rng_t0  <- create_rng_streams(11L)
rng_t1  <- create_rng_streams(11L)
tie_s0  <- core_market_choice_s0(W_tie, rep(0.1, 200L), rng_t0)
tie_s1  <- s1_market_choice(W_tie, rep(0.1, 200L), rng_t1, make_sim_config())
assert_identical(tie_s0, tie_s1, "Tie-breaks nest at mu = 0")
assert_identical(snapshot_rng_streams(rng_t0), snapshot_rng_streams(rng_t1),
                 "Stream states nest at mu = 0 under ties")

# Guard against a vacuous nesting test: switching S1 on must change outcomes
cfg_on  <- make_sim_config(T_periods = 30L, regime = "0.5", delta = 0.1)
n_moved <- sum(unlist(run_checks(nest_seeds_e1, function(s) {
  !identical(run_world(s, cfg_on)$period_metrics,
             run_world(s, cfg_on, hooks = s1_hooks)$period_metrics)
})))
assert_true(n_moved > 0L, "S1 at delta = 0.1 changes at least one world")
cat(sprintf("  [PASS] identical() runs: Exp 1 %d/%d, Exp 2 %d/%d.\n",
            n_nest_e1, length(EXP1_REGIMES) * length(nest_seeds_e1),
            n_nest_e2, length(EXP2_SCHEDULES) * length(nest_seeds_e2)))
cat(sprintf("         Non-vacuous: delta = 0.1 changes %d/%d worlds (regime 0.5).\n\n",
            n_moved, length(nest_seeds_e1)))

# ------------------------------------------------------------------------------
# SECTION 3 & 5 SHARED AUDIT HOOK
# Wraps the S1 hook and checks every market period of a full run from inside:
#   - bought products satisfy W_j^i >= W^i
#   - buyers are exactly the consumers with a non-empty acceptable set
#   - the other four streams do not move during the call
# ------------------------------------------------------------------------------
AUDIT_FIELDS <- c("purchases", "violations", "size_gaps", "leaks", "periods", "non_argmax")
audit <- new.env(parent = emptyenv())
reset_audit <- function() {
  for (nm in AUDIT_FIELDS) audit[[nm]] <- 0L
}

audited_choice <- function(W_mat, W_thresh, rng, config) {
  before  <- snapshot_rng_streams(rng)
  choices <- s1_market_choice(W_mat, W_thresh, rng, config)
  after   <- snapshot_rng_streams(rng)

  buyers <- which(choices > 0L)
  bought <- W_mat[cbind(buyers, choices[buyers])]
  demand <- which(rowSums(W_mat >= W_thresh) > 0L)

  audit$periods    <- audit$periods + 1L
  audit$purchases  <- audit$purchases + length(buyers)
  audit$violations <- audit$violations + sum(bought < W_thresh[buyers])
  audit$size_gaps  <- audit$size_gaps + as.integer(!identical(buyers, demand))
  audit$non_argmax <- audit$non_argmax +
    sum(bought < apply(W_mat[buyers, , drop = FALSE], 1L, max))
  audit$leaks      <- audit$leaks +
    as.integer(!identical(before$streams[OTHER_STREAMS], after$streams[OTHER_STREAMS]) ||
                 !identical(before$counts[OTHER_STREAMS], after$counts[OTHER_STREAMS]))
  choices
}
audit_hooks <- make_hooks(market_choice = audited_choice)

# ------------------------------------------------------------------------------
# SECTION 3: Threshold Invariance
# ------------------------------------------------------------------------------
cat("[3/5] Threshold invariance at mu in {0.0455, 10}...\n")

thr_seeds <- 5001:5020
cfgs_thr  <- list()
for (mu in c(s1_mu_from_delta(0.1), 10)) {
  for (reg in EXP1_REGIMES) {
    cfgs_thr[[length(cfgs_thr) + 1L]] <- make_mu_config(mu, T_periods = 30L, regime = reg)
  }
}
cfgs_thr_e2 <- lapply(EXP2_SCHEDULES, function(tr) {
  make_mu_config(10, T_periods = 120L, transitions = tr, allow_entry = TRUE)
})
thr_items <- c(cross_items(cfgs_thr, thr_seeds), cross_items(cfgs_thr_e2, 5001L))
thr_audit <- run_checks(thr_items, function(it) {
  reset_audit()
  r_s0 <- run_world(it$s, it$cfg)
  r_s1 <- run_world(it$s, it$cfg, hooks = audit_hooks)
  assert_identical(r_s0$period_metrics$total_sales[1L], r_s1$period_metrics$total_sales[1L],
                   sprintf("t = 1 total sales match S0 (mu = %.4f, %s, seed %d)",
                           it$cfg$mu, it$cfg$regime_label, it$s))
  mget(AUDIT_FIELDS, envir = audit)
})
n_t1_worlds <- length(thr_audit)
for (nm in AUDIT_FIELDS) {
  audit[[nm]] <- sum(vapply(thr_audit, `[[`, integer(1L), nm))
}
assert_identical(audit$violations, 0L, "No purchase below W^i in any audited period")
assert_identical(audit$size_gaps, 0L, "Buyers equal consumers with non-empty A_i in every period")
assert_true(audit$non_argmax > 0L, "Noise is active: some purchases are not the noiseless argmax")

# Edge cases: empty market, empty acceptable sets, exact threshold equality
cfg_x  <- make_mu_config(10)
rng_x  <- create_rng_streams(21L)
snap_x <- snapshot_rng_streams(rng_x)
assert_identical(s1_market_choice(matrix(0, 5L, 0L), rep(0.5, 5L), rng_x, cfg_x), integer(5L),
                 "No alive firms: nobody buys")
assert_identical(s1_market_choice(matrix(0.2, 5L, 3L), rep(0.5, 5L), rng_x, cfg_x), integer(5L),
                 "All products below W^i: nobody buys")
assert_identical(snapshot_rng_streams(rng_x), snap_x, "Empty acceptable sets draw nothing")
assert_identical(s1_market_choice(cbind(rep(0.5, 50L), 0.4999), rep(0.5, 50L), rng_x, cfg_x),
                 rep(1L, 50L), "W_j^i = W^i is acceptable; just below it is not")
cat(sprintf("  [PASS] %d purchases over %d audited periods: %d below W^i, %d market-size gaps.\n",
            audit$purchases, audit$periods, audit$violations, audit$size_gaps))
cat(sprintf("         t = 1 total sales equal S0 in %d/%d worlds.\n", n_t1_worlds, n_t1_worlds))
cat(sprintf("         Purchases off the noiseless argmax: %.1f%%.\n\n",
            100 * audit$non_argmax / audit$purchases))

# ------------------------------------------------------------------------------
# SECTION 4: Logit Calibration
# ------------------------------------------------------------------------------
cat("[4/5] Logit calibration with 1e5 draws per check...\n")

N_DRAWS  <- 100000L
draw_shares <- function(w_row, w_thresh, config, seed) {
  W_big <- matrix(w_row, nrow = N_DRAWS, ncol = length(w_row), byrow = TRUE)
  pick  <- s1_market_choice(W_big, rep(w_thresh, N_DRAWS), create_rng_streams(seed), config)
  tabulate(pick, nbins = length(w_row)) / N_DRAWS
}

# 4a. Two acceptable products separated by delta, for each delta in the grid
for (d in c(0.05, 0.1, 0.2)) {
  # A separate seed per delta: choices are scale-invariant, so a shared seed
  # would repeat the same check three times
  sh <- draw_shares(c(0.6, 0.6 + d), 0.3, make_sim_config(delta = d),
                    seed = 6100L + as.integer(round(100 * d)))
  assert_true(abs(sh[2L] - 0.9) <= 0.005, sprintf("90%% rule at gap = delta = %.2f", d))
  cat(sprintf("  Two products, gap = delta = %.2f: better chosen %.3f%% (target 90.0 +/- 0.5)\n",
              d, 100 * sh[2L]))
}

# 4b. Fixed gap of 0.1 under the whole delta grid vs analytical logit (4 SE band)
for (d in c(0.05, 0.1, 0.2)) {
  cfg_d <- make_sim_config(delta = d)
  p_th  <- s1_logit_probs(c(0.6, 0.7), 0.3, cfg_d$mu)[2L]
  p_hat <- draw_shares(c(0.6, 0.7), 0.3, cfg_d, seed = 6002L)[2L]
  assert_true(abs(p_hat - p_th) <= 4 * sqrt(p_th * (1 - p_th) / N_DRAWS),
              sprintf("Gap 0.1 at delta = %.2f matches logit", d))
  cat(sprintf("  Gap 0.10 at delta = %.2f: empirical %.3f%%, logit %.3f%%\n",
              d, 100 * p_hat, 100 * p_th))
}

# 4c. Multi-firm market: five acceptable products and one just below W^i
w_multi <- c(0.62, 0.70, 0.55, 0.499, 0.68, 0.50)
cfg_m   <- make_sim_config(delta = 0.1)
p_multi <- s1_logit_probs(w_multi, 0.5, cfg_m$mu)
s_multi <- draw_shares(w_multi, 0.5, cfg_m, seed = 6003L)
acc_m   <- which(p_multi > 0)
assert_identical(acc_m, c(1L, 2L, 3L, 5L, 6L), "Logit support equals A_i")
assert_identical(s_multi[4L], 0, "Product below W^i has zero share")
z_multi <- (s_multi - p_multi)[acc_m] / sqrt(p_multi[acc_m] * (1 - p_multi[acc_m]) / N_DRAWS)
assert_true(max(abs(z_multi)) <= 4, "Multi-firm shares within binomial CIs of the logit")
chi_p <- stats::chisq.test(round(s_multi[acc_m] * N_DRAWS), p = p_multi[acc_m])$p.value
assert_true(chi_p > 0.001, "Multi-firm chi-square goodness of fit")
cat("  Multi-firm market (threshold 0.50, delta = 0.10):\n")
cat(sprintf("    W = %.3f: empirical %6.3f%%, logit %6.3f%%\n",
            w_multi, 100 * s_multi, 100 * p_multi), sep = "")
cat(sprintf("    max |z| = %.2f, chi-square p = %.3f\n", max(abs(z_multi)), chi_p))

# 4d. Shocks are redrawn each period
rng_r <- create_rng_streams(6004L)
W_r   <- matrix(0.6, nrow = 70L, ncol = 7L)
assert_true(!identical(s1_market_choice(W_r, rep(0.1, 70L), rng_r, cfg_m),
                       s1_market_choice(W_r, rep(0.1, 70L), rng_r, cfg_m)),
            "Shocks are redrawn on every call")
cat("  [PASS] 90% rule and multinomial logit shares verified.\n\n")

# ------------------------------------------------------------------------------
# SECTION 5: Stream Hygiene
# ------------------------------------------------------------------------------
cat("[5/5] Stream hygiene...\n")

# 5a. Every audited market call in Section 3 left the other four streams alone
assert_identical(audit$leaks, 0L, "S1 market choice moves no stream other than choice_noise")

# 5b. Exactly one choice_noise entry of n_acc uniforms; global RNG untouched
set.seed(31L, kind = "Mersenne-Twister")
seed_glob <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
rng_a <- create_rng_streams(32L)
rng_b <- create_rng_streams(32L)
invisible(s1_market_choice(cbind(rep(0.6, 10L), 0.2), rep(0.3, 10L), rng_a, cfg_m))
invisible(with_rng_stream(rng_b, "choice_noise", stats::runif(10L)))
assert_identical(snapshot_rng_streams(rng_a), snapshot_rng_streams(rng_b),
                 "One uniform per acceptable pair, on choice_noise only")
assert_identical(get(".Random.seed", envir = .GlobalEnv, inherits = FALSE), seed_glob,
                 "Global RNG untouched by S1")

# 5c. Whole runs: same initial world, no search_coopt draws, no entry draws in Exp 1
invisible(run_checks(thr_seeds, function(s) {
  r_s0 <- run_world(s, cfg_on)
  r_s1 <- run_world(s, cfg_on, hooks = s1_hooks)
  assert_identical(r_s0$consumers, r_s1$consumers, "Same consumers under S1")
  assert_identical(r_s0$rng_snapshot$streams$init, r_s1$rng_snapshot$streams$init,
                   "init stream identical to S0 under S1")
  assert_identical(r_s1$rng_snapshot$counts[["search_coopt"]], 0L, "search_coopt untouched under S1")
  assert_identical(r_s1$rng_snapshot$counts[["entry"]], 0L, "entry untouched under S1 in Exp 1")
}))
cfg_e2 <- make_sim_config(T_periods = 120L, transitions = EXP2_SCHEDULES[[1L]],
                          allow_entry = TRUE, delta = 0.1)
r_e2   <- run_world(5001L, cfg_e2, hooks = s1_hooks)
assert_identical(r_e2$rng_snapshot$counts[["search_coopt"]], 0L, "search_coopt untouched in Exp 2")
assert_identical(r_e2, run_world(5001L, cfg_e2, hooks = s1_hooks), "S1 runs are seed-deterministic")
cat(sprintf("  [PASS] %d audited market calls, %d stream leaks; global RNG untouched.\n",
            audit$periods, audit$leaks))

elapsed_sec <- proc.time()[["elapsed"]] - test_start_time
cat("\n==============================================================================\n")
cat(sprintf("ALL S1 CHECKS PASSED (%d assertions, 0 failures, %.2f seconds)\n",
            .test_env$pass_count, elapsed_sec))
cat("==============================================================================\n")
