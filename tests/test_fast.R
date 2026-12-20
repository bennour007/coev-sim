# ==============================================================================
# tests/test_fast.R
# Equivalence Suite: C++ engine (run_world_fast) vs the locked R core (run_world)
#   1. Every design variant in every scenario
#   2. Edge cases: extinction, empty modal segments, single firm, replay seeds
#   3. Recorders (debt log, choice accuracy), M-3 replays, global RNG untouched
# Every comparison is identical() on the whole run object, RNG states included.
# Run from the project root: Rscript tests/test_fast.R
# ==============================================================================

test_start_time <- proc.time()[["elapsed"]]
n_pass <- 0L
assert_true <- function(cond, msg) {
  if (!isTRUE(cond)) stop(sprintf("Assertion failed: %s", msg), call. = FALSE)
  n_pass <<- n_pass + 1L
}

for (f in c("core_rng", "core_landscape", "core_observer", "core_engine",
            "ext_noise", "ext_debt", "ext_coopt", "fast_engine")) {
  source(sprintf("R/%s.R", f))
}
sym   <- fast_engine_symbol()
hooks <- merge_hooks(make_s1_hooks(), make_s2_hooks(), make_s3_hooks())

N_CORES <- max(1L, min(as.integer(Sys.getenv("TEST_CORES", unset = "4")),
                       parallel::detectCores(logical = TRUE) - 1L))
run_parallel <- function(items, fn) {
  res <- if (.Platform$OS.type == "unix" && N_CORES > 1L) {
    parallel::mclapply(items, function(it) tryCatch(fn(it), error = function(e) conditionMessage(e)),
                       mc.cores = N_CORES, mc.preschedule = FALSE)
  } else {
    lapply(items, fn)
  }
  if (length(res) != length(items)) stop("Missing parallel results.", call. = FALSE)
  res
}
same_run <- function(it) {
  r_slow <- run_world(it$s, it$cfg, hooks = hooks, replay_seed = it$replay)
  r_fast <- run_world_fast(it$s, it$cfg, replay_seed = it$replay, symbol = sym)
  list(same  = identical(r_slow, r_fast),
       label = sprintf("%s, seed %d", it$label, it$s),
       coopt = sum(r_slow$period_metrics$coopt_accepted),
       empty = any(r_slow$period_metrics$n_firms == 0L),
       seg   = length(unique(r_slow$consumers$modal_chars)) < it$cfg$F_chars)
}
check_all <- function(items) {
  res <- run_parallel(items, same_run)
  for (r in res) {
    assert_true(is.list(r) && isTRUE(r$same), if (is.list(r)) r$label else paste("worker:", r))
  }
  res
}

# ------------------------------------------------------------------------------
cat("[1/3] Design variants x scenarios...\n")
OFF <- list(fixed_p_c = 0)
variants <- list(
  `000` = list(extra = OFF),
  `100` = list(delta = 0.1, extra = OFF),
  `010` = list(debt_limit = 3L, extra = OFF),
  `001` = list(),
  `110` = list(delta = 0.1, debt_limit = 3L, extra = OFF),
  `101` = list(delta = 0.1),
  `011` = list(debt_limit = 3L),
  `111` = list(delta = 0.1, debt_limit = 3L),
  delta_0.05 = list(delta = 0.05, extra = OFF),
  delta_0.20 = list(delta = 0.2, extra = OFF),
  debt_1     = list(debt_limit = 1L, extra = OFF),
  debt_5     = list(debt_limit = 5L, extra = OFF),
  theta_half = list(theta = 1 / 14),
  inherit    = list(inherit_propensity = TRUE)
)
items <- list()
for (v in names(variants)) {
  for (tr in list(c(30L, 60L, 90L), c(15L, 60L, 105L), c(45L, 60L, 75L))) {
    cfg <- do.call(make_sim_config, c(list(T_periods = 120L, transitions = tr, allow_entry = TRUE),
                                      variants[[v]]))
    items[[length(items) + 1L]] <- list(s = 31000L + length(items), cfg = cfg,
                                        label = paste(v, cfg$regime_label))
  }
}
n_e2 <- length(items)
for (v in names(variants)) {
  for (reg in c("1/F", "0.5", "0.7", "1.0", "mixed")) {
    cfg <- do.call(make_sim_config, c(list(T_periods = 30L, regime = reg), variants[[v]]))
    for (k in 1:3) {
      items[[length(items) + 1L]] <- list(s = 31000L + length(items), cfg = cfg, label = paste(v, reg))
    }
  }
}
res_1 <- check_all(items)
assert_true(sum(vapply(res_1, `[[`, numeric(1L), "coopt")) > 0, "Co-options occurred")
cat(sprintf("  [PASS] identical() in %d Exp 2 and %d Exp 1 worlds.\n\n", n_e2, length(items) - n_e2))

# ------------------------------------------------------------------------------
cat("[2/3] Edge cases...\n")
edge <- list(
  tiny_market  = make_sim_config(I_cons = 3L, T_periods = 40L, regime = "1.0"),
  one_consumer = make_sim_config(I_cons = 1L, T_periods = 40L, regime = "0.5", delta = 0.1),
  tiny_entry   = make_sim_config(I_cons = 4L, T_periods = 60L, regime = "0.7", allow_entry = TRUE,
                                 debt_limit = 3L),
  single_firm  = make_sim_config(J0_firms = 1L, T_periods = 40L, regime = "0.5", debt_limit = 2L),
  three_traits = make_sim_config(F_chars = 3L, T_periods = 40L, regime = "mixed", delta = 0.2),
  no_observer  = make_sim_config(regime = "0.7", observer = FALSE),
  high_noise   = make_sim_config(regime = "0.5", delta = 10 * log(9), mu = 10, debt_limit = 5L),
  long_run     = make_sim_config(T_periods = 200L, regime = "0.5", debt_limit = 5L)
)
items <- list()
for (nm in names(edge)) {
  for (s in 32001:32008) {
    items[[length(items) + 1L]] <- list(s = s, cfg = edge[[nm]], label = nm)
  }
}
for (s in 1:8) {
  items[[length(items) + 1L]] <- list(s = 33000L, replay = 34000L + s, label = "replay",
                                      cfg = make_sim_config(regime = "0.7", delta = 0.1))
}
res_2   <- check_all(items)
n_empty <- sum(vapply(res_2, `[[`, logical(1L), "empty"))
n_seg   <- sum(vapply(res_2, `[[`, logical(1L), "seg"))
assert_true(n_empty > 0L, "Some markets died out")
assert_true(n_seg > 0L, "Some worlds had an empty modal segment")
cat(sprintf("  [PASS] identical() in %d worlds (%d extinct markets, %d with an empty segment).\n\n",
            length(items), n_empty, n_seg))

# ------------------------------------------------------------------------------
cat("[3/3] Recorders, M-3 replays & global RNG...\n")
set.seed(5L)
seed_before <- .Random.seed
for (s in 35001:35006) {
  cfg   <- make_sim_config(regime = "1.0", delta = 0.1, debt_limit = 3L)
  trk   <- new_debt_tracker()
  hit   <- 0
  n_buy <- 0
  spy   <- make_hooks(market_choice = function(W_mat, W_thresh, rng, config) {
    ch <- s1_market_choice(W_mat, W_thresh, rng, config)
    b  <- which(ch > 0L)
    hit   <<- hit + sum(W_mat[cbind(b, ch[b])] >= apply(W_mat[b, , drop = FALSE], 1L, max) - 1e-12)
    n_buy <<- n_buy + length(b)
    ch
  })
  r_slow <- run_world(s, cfg, hooks = merge_hooks(spy, make_s2_hooks(trk), make_s3_hooks()))
  r_fast <- run_world_fast(s, cfg, record = TRUE, symbol = sym)
  assert_true(identical(r_slow, r_fast$run), "Recorded run unchanged")
  assert_true(identical(debt_tracker_log(trk), debt_tracker_log(r_fast$debt_tracker)), "Debt log")
  assert_true(identical(debt_diagnostics(r_slow, trk),
                        debt_diagnostics(r_fast$run, r_fast$debt_tracker)), "Debt diagnostics")
  assert_true(identical(hit / n_buy, r_fast$accuracy), "Choice accuracy")
}
cfg_m3 <- make_sim_config(regime = "0.7", delta = 0.1)
assert_true(identical(run_m3_replays(201L, 5L, config = cfg_m3, hooks = hooks),
                      run_m3_replays_fast(201L, 5L, config = cfg_m3, symbol = sym)), "M-3 replays")
assert_true(identical(seed_before, .Random.seed), "Global RNG untouched")
cat("  [PASS] Debt log, accuracy, and M-3 statistics identical; global RNG untouched.\n")

cat(sprintf("\nALL FAST-ENGINE CHECKS PASSED (%d assertions, 0 failures, %.2f seconds)\n",
            n_pass, proc.time()[["elapsed"]] - test_start_time))
