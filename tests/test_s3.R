# ==============================================================================
# tests/test_s3.R
# Verification Suite for Stage 2 Extension S3 (Task T-4): Component Co-option
#   1. Pure library load, registry & D-7 propensity checks
#   2. Dual nesting: (a) fixed p_c = 0, (b) full S3 under flat tastes
#   3. Unit tests: redundant set C_j, accepted & rejected co-option, COW tables
#   4. Calibration: acceptance rate 1 - w_old, Bernoulli(p_c), uniform g
#   5. In-run audit of every paid try, stream hygiene, S1 + S2 + S3 composition
#   6. Crowding-out diagnostic (Exp 2, paired with S0)
# Run from the project root: Rscript tests/test_s3.R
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

throws_error <- function(expr) {
  tryCatch({
    force(expr)
    FALSE
  }, error = function(e) TRUE)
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
P_C_FIELDS     <- c("p_c", "mean_p_c", "final_mean_p_c")

# Drop the one quantity that differs by core design: the number of times the
# "search_add" stream is OPENED. The core opens it once per paid loop without an
# arch hook and once per try with one. The stream STATE stays in the comparison.
drop_open_count <- function(run) {
  run$rng_snapshot$counts <- run$rng_snapshot$counts[
    names(run$rng_snapshot$counts) != "search_add"
  ]
  run
}

# For flat-taste nesting also drop the propensities and the search_coopt stream
drop_s3_labels <- function(run) {
  run <- drop_open_count(run)
  run$firms_summary$p_c <- NULL
  for (nm in names(run$observer)) {
    keep <- setdiff(names(run$observer[[nm]]), P_C_FIELDS)
    run$observer[[nm]] <- run$observer[[nm]][keep]
  }
  run$rng_snapshot$streams$search_coopt <- NULL
  run$rng_snapshot$counts <- run$rng_snapshot$counts[
    names(run$rng_snapshot$counts) != "search_coopt"
  ]
  run
}

cat("==============================================================================\n")
cat("S3 VERIFICATION SUITE (Task T-4: Component Co-option)\n")
cat("==============================================================================\n\n")

# ------------------------------------------------------------------------------
# SECTION 1: Library Load, Registry & D-7 Propensities
# ------------------------------------------------------------------------------
cat("[1/6] Library load, registry & propensities...\n")

source("R/core_rng.R")
source("R/core_landscape.R")
source("R/core_observer.R")
source("R/core_engine.R")
source("R/ext_noise.R")
source("R/ext_debt.R")

set.seed(98765, kind = "Mersenne-Twister")
seed_before <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
source("R/ext_coopt.R")
assert_identical(seed_before, get(".Random.seed", envir = .GlobalEnv, inherits = FALSE),
                 "Sourcing R/ext_coopt.R must not touch global .Random.seed")

s3_hooks <- make_s3_hooks()
assert_true(inherits(s3_hooks, "co_evo_hooks"), "make_s3_hooks() returns co_evo_hooks")
assert_identical(names(Filter(Negate(is.null), unclass(s3_hooks))),
                 c("init_firm_propensity", "entrant_firm_propensity", "attempt_arch_step"),
                 "S3 registers its three slots only")
for (bad in list(-0.1, 1.1, NA_real_, c(0, 1), "0")) {
  assert_true(throws_error(s3_fixed_p_c(make_sim_config(extra = list(fixed_p_c = bad)))),
              "Invalid fixed_p_c rejected")
}

# D-7: redraw vs inherit
for (mode in c("redraw", "inherit")) {
  cfg_d7 <- make_sim_config(T_periods = 40L, transitions = c(15L, 25L, 35L), allow_entry = TRUE,
                            entrant_propensity_mode = mode)
  r_d7   <- run_world(2001L, cfg_d7, hooks = s3_hooks)
  fs     <- r_d7$firms_summary
  entr   <- which(!is.na(fs$parent_id))
  same   <- fs$p_c[entr] == fs$p_c[match(fs$parent_id[entr], fs$firm_id)]
  assert_true(length(entr) > 0L, sprintf("Run has entrants (%s)", mode))
  assert_true(all(fs$p_c > 0 & fs$p_c < 1), sprintf("All p_c in (0, 1) (%s)", mode))
  assert_true(if (mode == "inherit") all(same) else !any(same),
              sprintf("D-7 entrant propensity rule (%s)", mode))
}
cat("  [PASS] Registry, fixed_p_c validation, and D-7 redraw / inherit verified.\n\n")

# ------------------------------------------------------------------------------
# SECTION 2: Dual Nesting
# ------------------------------------------------------------------------------
cat("[2/6] Dual nesting...\n")

nest_seeds_e1 <- 3001:3020
nest_seeds_e2 <- 4001:4005

# 2a. Fixed p_c = 0: the whole run object, all five streams included
check_p0 <- function(it) {
  assert_identical(drop_open_count(run_world(it$s, it$cfg)),
                   drop_open_count(run_world(it$s, it$cfg, hooks = s3_hooks)),
                   sprintf("p_c = 0 nesting (%s, seed %d)", it$cfg$regime_label, it$s))
}
cfgs_a1 <- lapply(EXP1_REGIMES, function(reg) {
  make_sim_config(T_periods = 30L, regime = reg, extra = list(fixed_p_c = 0))
})
cfgs_a2 <- lapply(EXP2_SCHEDULES, function(tr) {
  make_sim_config(T_periods = 120L, transitions = tr, allow_entry = TRUE,
                  extra = list(fixed_p_c = 0))
})
n_a1 <- length(run_checks(cross_items(cfgs_a1, nest_seeds_e1), check_p0))
n_a2 <- length(run_checks(cross_items(cfgs_a2, nest_seeds_e2), check_p0))

# 2b. Full S3 with p_c ~ U(0,1) under flat tastes, without and with entry
check_flat <- function(s, cfg, label) {
  r_s0 <- run_world(s, cfg)
  r_s3 <- run_world(s, cfg, hooks = s3_hooks)
  assert_identical(drop_s3_labels(r_s0), drop_s3_labels(r_s3), sprintf("Flat nesting (%s)", label))
  assert_true(all(r_s3$period_metrics$coopt_tries == 0L), sprintf("No co-option tries (%s)", label))
  assert_true(all(r_s3$firms_summary$p_c > 0), sprintf("S3 is on: p_c > 0 (%s)", label))
  # One opening per propensity drawn and nothing else
  n_draws <- if (cfg$inherit_propensity) cfg$J0_firms else nrow(r_s3$firms_summary)
  assert_identical(r_s3$rng_snapshot$counts[["search_coopt"]], n_draws,
                   sprintf("search_coopt used for propensities only (%s)", label))
}
check_flat_item <- function(it) {
  check_flat(it$s, it$cfg, sprintf("theta = %.4f, entry = %s, %s, seed %d", it$cfg$theta,
                                   it$cfg$allow_entry, it$cfg$entrant_propensity_mode, it$s))
}
cfgs_b1 <- lapply(c(1 / 7, 1 / 14), function(th) {
  make_sim_config(T_periods = 30L, regime = "1/F", theta = th)
})
cfgs_b2 <- lapply(c("redraw", "inherit"), function(mode) {
  make_sim_config(T_periods = 60L, regime = "1/F", allow_entry = TRUE,
                  entrant_propensity_mode = mode)
})
n_b1 <- length(run_checks(cross_items(cfgs_b1, 3001:3050), check_flat_item))
n_b2 <- length(run_checks(cross_items(cfgs_b2, nest_seeds_e2), check_flat_item))
cat(sprintf("  [PASS] (a) p_c = 0: identical() in Exp 1 %d/%d, Exp 2 %d/%d.\n",
            n_a1, length(EXP1_REGIMES) * length(nest_seeds_e1),
            n_a2, length(EXP2_SCHEDULES) * length(nest_seeds_e2)))
cat(sprintf("         (b) flat tastes, p_c ~ U(0,1): identical() in %d/100 no-entry, %d/10 entry.\n\n",
            n_b1, n_b2))

# ------------------------------------------------------------------------------
# SECTION 3: Unit Tests
# ------------------------------------------------------------------------------
cat("[3/6] Unit tests: C_j, accepted and rejected co-option...\n")

# 3a. Hand-built architecture, F = 7, f* = 1, beta_bar = (.40,.20,.15,.10,.08,.05,.02)
beta_h <- c(0.40, 0.20, 0.15, 0.10, 0.08, 0.05, 0.02)
A_h <- cbind(
  # g1: fully integrated, contains f*                   -> not redundant
  c(1L, 1L, 1L, 1L, 1L, 1L, 1L),
  # g2: {4, 5}, max beta .10 < 1/7, but not < 1/14      -> redundant at 1/F only
  c(0L, 0L, 0L, 1L, 1L, 0L, 0L),
  # g3: {3, 7}, max beta .15 > 1/7                      -> not redundant
  c(0L, 0L, 1L, 0L, 0L, 0L, 1L),
  # g4: {6, 7}, max beta .05 < 1/14                     -> redundant at both
  c(0L, 0L, 0L, 0L, 0L, 1L, 1L),
  # g5: {1, 7}, contains f*                             -> not redundant
  c(1L, 0L, 0L, 0L, 0L, 0L, 1L)
)
assert_identical(s3_redundant_set(A_h, 1L, beta_h, 1 / 7), c(2L, 4L), "C_j at theta = 1/F")
assert_identical(s3_redundant_set(A_h, 1L, beta_h, 1 / 14), 4L, "C_j at theta = 1/(2F)")
assert_identical(s3_redundant_set(A_h, 7L, beta_h, 1 / 7), 2L, "C_j for another target f* = 7")
assert_identical(s3_redundant_set(A_h[, 1L, drop = FALSE], 1L, beta_h, 1 / 7), integer(0L),
                 "Single integrated component is never redundant")
assert_identical(s3_redundant_set(A_h, 1L, rep(1 / 7, 7L), 1 / 7), integer(0L),
                 "Flat beta_bar gives an empty C_j")
assert_identical(s3_redundant_set(A_h, 1L, rep(1 / 7, 7L) - 1e-16, 1 / 7), integer(0L),
                 "Rounding below 1/F does not create redundancy")

# Build a firm around A_h with full control of w_{f*} and p_c
make_firm_h <- function(rng, w_star, p_c) {
  firm        <- init_firm(1L, 7L, rng)
  firm$A      <- A_h
  firm$x      <- c(0L, 1L, 1L, 0L, 1L)
  firm$tables <- replicate(7L, make_char_table(), simplify = FALSE)
  for (f in 1:7) {
    firm <- reset_char_table_cow(firm, f, if (f == 1L) w_star else 0.5)
  }
  firm$last_beta <- beta_h
  firm$p_c       <- p_c
  firm$resources <- 5L
  firm
}
cfg_h <- make_sim_config()
no_fallback <- function(...) stop("Fallback addition must not be called here.")

# 3b. Accepted and rejected co-option on many seeds
n_acc <- 0L
n_rej <- 0L
for (s in 7001:7400) {
  rng  <- create_rng_streams(s)
  firm <- make_firm_h(rng, w_star = 0.5, p_c = 1)
  tab_before <- lapply(firm$tables, as.list)
  res  <- s3_attempt_arch_step(firm, 1L, beta_h, rng, cfg_h, no_fallback)
  new  <- res$firm
  assert_identical(res$action_type, "coopt", "p_c = 1 with non-empty C_j always co-opts")
  # The original firm object's tables are never mutated (copy-on-write)
  assert_identical(lapply(firm$tables, as.list), tab_before, "Shared tables not mutated")

  if (res$accepted) {
    n_acc <- n_acc + 1L
    diff_A <- which(new$A != firm$A, arr.ind = TRUE)
    g      <- diff_A[1L, "col"]
    assert_true(nrow(diff_A) == 1L && diff_A[1L, "row"] == 1L && g %in% c(2L, 4L),
                "Accepted: exactly one link (f*, g) added with g in C_j")
    assert_identical(sum(new$A[, g]), sum(firm$A[, g]) + 1L, "Accepted: P_g rises by 1")
    assert_identical(res$new_pleio, sum(new$A[, g]), "Accepted: new_pleio = P_g")
    assert_true(new$w[1L] > firm$w[1L], "Accepted: w_{f*} strictly higher")
    assert_identical(new$w[-1L], firm$w[-1L], "Accepted: other w unchanged")
    assert_identical(new$x, firm$x, "Accepted: x unchanged")
    assert_true(calc_modularity(new$A) < calc_modularity(firm$A), "Accepted: modularity falls")
    assert_true(!identical(new$tables[[1L]], firm$tables[[1L]]), "Accepted: row f* gets a new table")
    assert_identical(new$tables[-1L], firm$tables[-1L], "Accepted: other tables still shared")
    assert_true(length(ls(new$tables[[1L]])) == 1L &&
                  eval_char_perf(new, 1L) == new$w[1L], "Accepted: fresh table holds only new w_{f*}")
  } else {
    n_rej <- n_rej + 1L
    assert_identical(new, firm, "Rejected: firm unchanged")
    assert_identical(res$new_pleio, NA_integer_, "Rejected: new_pleio is NA")
  }
}
assert_true(n_acc > 0L && n_rej > 0L, "Both outcomes exercised")

# 3c. Through the core loop each co-option try costs exactly 1 resource. Every
# table entry that the free 1-bit search can reach is set to 0 so firms are stuck.
cfg_p1 <- make_sim_config(extra = list(fixed_p_c = 1))
for (s in 7501:7600) {
  rng  <- create_rng_streams(s)
  firm <- make_firm_h(rng, w_star = 0.9, p_c = 1)
  for (n_bit in which(firm$A[1L, ] == 1L)) {
    x_alt <- firm$x
    x_alt[n_bit] <- 1L - x_alt[n_bit]
    firm$tables[[1L]][[make_polygeny_key(firm$A, 1L, x_alt)]] <- 0
  }
  res <- innovate_firm_step(firm, rng, cfg_p1, hooks = s3_hooks)
  assert_identical(res$comp_accepted, 0L, "Firm is stuck in component search")
  assert_identical(res$coopt_tries, res$paid_tries, "All paid tries are co-option at p_c = 1")
  assert_identical(firm$resources - res$firm$resources, res$paid_tries, "Each try costs 1 resource")
  if (!res$arch_accepted) {
    assert_identical(res$firm[c("A", "x", "w", "tables")], firm[c("A", "x", "w", "tables")],
                     "All tries rejected: only resources change")
    assert_identical(res$firm$resources, 0L, "All tries rejected: budget used up")
  }
}

# 3d. Zero search_coopt draws when p_c = 0 or C_j is empty
for (case in c("p_c = 0", "C_j empty")) {
  rng  <- create_rng_streams(7700L)
  firm <- make_firm_h(rng, 0.5, p_c = if (case == "p_c = 0") 0 else 1)
  if (case == "C_j empty") {
    firm$A <- A_h[, c(1L, 3L, 5L)]
    firm$x <- firm$x[c(1L, 3L, 5L)]
  }
  ref_rng <- clone_rng_streams(rng)
  res     <- s3_attempt_arch_step(firm, 1L, beta_h, rng, cfg_h, core_attempt_addition)
  ref     <- core_attempt_addition(firm, 1L, beta_h, ref_rng)
  assert_identical(res$action_type, "addition", sprintf("%s falls back to addition", case))
  assert_identical(res$firm[c("A", "x", "w")], ref$firm[c("A", "x", "w")],
                   sprintf("%s equals core addition", case))
  assert_identical(snapshot_rng_streams(rng), snapshot_rng_streams(ref_rng),
                   sprintf("%s: streams equal core addition", case))
  assert_true(is_stream_untouched(rng, "search_coopt"), sprintf("%s: no search_coopt draw", case))
}
cat(sprintf("  [PASS] C_j matches hand-built cases; %d accepted and %d rejected co-options checked.\n\n",
            n_acc, n_rej))

# ------------------------------------------------------------------------------
# SECTION 4: Calibration
# ------------------------------------------------------------------------------
cat("[4/6] Calibration of acceptance, propensity and component choice...\n")

N_CAL  <- 50000L
rng_c  <- create_rng_streams(8001L)
firm_c <- make_firm_h(rng_c, 0.5, p_c = 1)
set.seed(8002L, kind = "Mersenne-Twister")
w_old  <- stats::runif(N_CAL)
acc    <- logical(N_CAL)
g_pick <- rep(NA_integer_, N_CAL)
for (k in seq_len(N_CAL)) {
  firm_c$w[1L] <- w_old[k]
  res    <- s3_attempt_arch_step(firm_c, 1L, beta_h, rng_c, cfg_h, no_fallback)
  acc[k] <- res$accepted
  if (acc[k]) {
    g_pick[k] <- which(res$firm$A[1L, ] != A_h[1L, ])
  }
}
bin    <- cut(w_old, breaks = seq(0, 1, by = 0.1), labels = FALSE)
p_th   <- 1 - w_old
obs_b  <- tapply(acc, bin, mean)
exp_b  <- tapply(p_th, bin, mean)
se_b   <- sqrt(tapply(p_th * (1 - p_th), bin, sum)) / tapply(acc, bin, length)
z_b    <- (obs_b - exp_b) / se_b
assert_true(max(abs(z_b)) <= 4, "Acceptance rate equals 1 - w_old in every bin")
cat("  Acceptance rate by w_old bin (empirical vs 1 - w_old):\n")
cat(sprintf("    (%.1f, %.1f]: %.4f vs %.4f  (z = %5.2f)\n",
            (0:9) / 10, (1:10) / 10, obs_b, exp_b, z_b), sep = "")

# g uniform on C_j = {2, 4}
share_g2 <- mean(g_pick[acc] == 2L)
assert_true(abs(share_g2 - 0.5) <= 4 * 0.5 / sqrt(sum(acc)), "g is uniform on C_j")

# Share of co-option tries equals p_c
p_test   <- c(0.1, 0.5, 0.9)
p_hat    <- vapply(p_test, function(p) {
  firm_c$p_c <- p
  mean(vapply(seq_len(10000L), function(k) {
    s3_attempt_arch_step(firm_c, 1L, beta_h, rng_c, cfg_h, core_attempt_addition)$action_type == "coopt"
  }, logical(1L)))
}, numeric(1L))
assert_true(all(abs(p_hat - p_test) <= 4 * sqrt(p_test * (1 - p_test) / 10000)),
            "Co-option is attempted with probability p_c")
cat(sprintf("  [PASS] max |z| = %.2f over %d draws; g = 2 chosen %.1f%% (target 50);\n",
            max(abs(z_b)), N_CAL, 100 * share_g2))
cat(sprintf("         co-option share %s for p_c = %s.\n\n",
            paste(sprintf("%.3f", p_hat), collapse = " / "), paste(p_test, collapse = " / ")))

# ------------------------------------------------------------------------------
# SECTION 5: In-Run Audit, Stream Hygiene & Composition
# ------------------------------------------------------------------------------
cat("[5/6] In-run audit of every paid try, stream hygiene & composition...\n")

audit <- new.env(parent = emptyenv())
audit$tries <- 0L
audit$coopt <- 0L

# Independent loop-based C_j, to cross-check the vectorised version
brute_redundant <- function(A, f_star, beta_bar, theta) {
  out <- integer(0L)
  for (g in seq_len(ncol(A))) {
    if (A[f_star, g] == 0L && max(beta_bar[A[, g] == 1L]) < theta - 1e-12) {
      out <- c(out, g)
    }
  }
  out
}

audited_step <- function(firm, f_star, beta_bar, rng, config, fallback_addition_fn) {
  before <- snapshot_rng_streams(rng)$streams
  res    <- s3_attempt_arch_step(firm, f_star, beta_bar, rng, config, fallback_addition_fn)
  after  <- snapshot_rng_streams(rng)$streams
  moved  <- names(before)[!mapply(identical, before, after)]
  C_j    <- brute_redundant(firm$A, f_star, beta_bar, config$theta)

  audit$tries <- audit$tries + 1L
  assert_identical(s3_redundant_set(firm$A, f_star, beta_bar, config$theta), C_j, "C_j in run")
  if (identical(res$action_type, "coopt")) {
    audit$coopt <- audit$coopt + 1L
    assert_true(length(C_j) > 0L, "Co-option only with non-empty C_j")
    assert_identical(moved, "search_coopt", "Co-option moves search_coopt only")
    if (res$accepted) {
      d <- which(res$firm$A != firm$A, arr.ind = TRUE)
      assert_true(nrow(d) == 1L && d[1L, 1L] == f_star && d[1L, 2L] %in% C_j, "One link added in run")
    } else {
      assert_identical(res$firm, firm, "Rejected co-option leaves firm unchanged in run")
    }
  } else {
    allowed <- if (length(C_j) > 0L) c("search_add", "search_coopt") else "search_add"
    assert_true(all(moved %in% allowed), "Addition draws on search_add (plus the p_c coin)")
  }
  res
}
audit_hooks <- make_hooks(
  init_firm_propensity    = s3_init_propensity,
  entrant_firm_propensity = s3_entrant_propensity,
  attempt_arch_step       = audited_step
)
cfgs_aud1 <- list()
cfgs_aud2 <- list()
for (th in c(1 / 7, 1 / 14)) {
  for (reg in EXP1_REGIMES) {
    cfgs_aud1[[length(cfgs_aud1) + 1L]] <- make_sim_config(T_periods = 30L, regime = reg, theta = th)
  }
  cfgs_aud2[[length(cfgs_aud2) + 1L]] <- make_sim_config(
    T_periods = 120L, transitions = EXP2_SCHEDULES[[1L]], allow_entry = TRUE, theta = th
  )
}
# Exp 2 items first: they are the longest
aud_items <- c(cross_items(cfgs_aud2, 5001L), cross_items(cfgs_aud1, 5001:5005))
aud_counts <- run_checks(aud_items, function(it) {
  audit$tries <- 0L
  audit$coopt <- 0L
  r_s3 <- run_world(it$s, it$cfg, hooks = audit_hooks)
  if (it$cfg$allow_entry) {
    pm <- r_s3$period_metrics
    assert_identical(pm$paid_tries, pm$add_tries + pm$coopt_tries, "Tries split into two types")
    assert_identical(r_s3, run_world(it$s, it$cfg, hooks = s3_hooks), "S3 runs are seed-deterministic")
  } else {
    r_s0 <- run_world(it$s, it$cfg)
    assert_identical(r_s0$consumers, r_s3$consumers, "Same consumers under S3")
    assert_identical(r_s0$rng_snapshot$streams$init, r_s3$rng_snapshot$streams$init,
                     "init stream identical to S0 under S3")
    assert_identical(r_s3$rng_snapshot$counts[["entry"]], 0L, "entry untouched in Exp 1")
  }
  c(audit$tries, audit$coopt)
})
audit$tries <- sum(vapply(aud_counts, `[`, integer(1L), 1L))
audit$coopt <- sum(vapply(aud_counts, `[`, integer(1L), 2L))
assert_true(audit$coopt > 0L, "Audit saw co-option tries")

# All three extensions loaded but switched off nest S0; all on runs and differs
hooks_111 <- merge_hooks(make_s1_hooks(), make_s2_hooks(), make_s3_hooks())
cfg_off   <- make_sim_config(T_periods = 120L, transitions = EXP2_SCHEDULES[[1L]],
                             allow_entry = TRUE, extra = list(fixed_p_c = 0))
cfg_all   <- make_sim_config(T_periods = 120L, transitions = EXP2_SCHEDULES[[1L]],
                             allow_entry = TRUE, delta = 0.1, debt_limit = 3L)
invisible(run_checks(nest_seeds_e2, function(s) {
  assert_identical(drop_open_count(run_world(s, cfg_off)),
                   drop_open_count(run_world(s, cfg_off, hooks = hooks_111)),
                   sprintf("S1 + S2 + S3 loaded but off nests S0 (seed %d)", s))
  r_111 <- run_world(s, cfg_all, hooks = hooks_111)
  assert_true(all(r_111$firms_summary$min_resources >= -3L), "Debt ceiling holds in cell 111")
  assert_true(sum(r_111$period_metrics$coopt_tries) > 0L, "Co-option active in cell 111")
}))
cat(sprintf("  [PASS] %d paid tries audited (%d co-option); S1 + S2 + S3 compose and nest.\n\n",
            audit$tries, audit$coopt))

# ------------------------------------------------------------------------------
# SECTION 6: Crowding-Out Diagnostic
# ------------------------------------------------------------------------------
cat("[6/6] Crowding-out diagnostic (Exp 2, S3 vs S0 on the same seeds)...\n")

crowd_seeds <- 9001:9040

for (tr in EXP2_SCHEDULES) {
  lab <- paste(tr, collapse = "-")
  cfg <- make_sim_config(T_periods = 120L, transitions = tr, allow_entry = TRUE, observer = FALSE)
  res <- run_checks(crowd_seeds, function(s) {
    list(s0 = run_world(s, cfg)$period_metrics,
         s3 = run_world(s, cfg, hooks = s3_hooks)$period_metrics)
  })

  pick  <- function(cell, col) vapply(res, function(r) as.numeric(r[[cell]][[col]]), numeric(120L))
  coopt <- pick("s3", "coopt_tries")
  paid  <- pick("s3", "paid_tries")
  # Pooled co-option share of paid tries over a window of periods
  share <- function(win) 100 * sum(coopt[win, ]) / sum(paid[win, ])

  # Flat phase: firms still holding a pre-shift beta_bar have exited by t3 + 2
  flat_win <- seq(tr[3L] + 2L, 120L)
  assert_identical(sum(coopt[flat_win, ]), 0, sprintf("No co-option once tastes are flat (%s)", lab))

  add_s0 <- colSums(pick("s0", "add_accepted"))
  add_s3 <- colSums(pick("s3", "add_accepted"))
  acc_s3 <- colSums(pick("s3", "coopt_accepted"))
  d_add  <- add_s3 - add_s0
  ci     <- stats::qt(0.975, length(d_add) - 1L) * stats::sd(d_add) / sqrt(length(d_add))

  cat(sprintf("  %s: co-option share of paid tries (%%), 5 periods before -> 5 periods from shift\n", lab))
  for (k in 1:3) {
    cat(sprintf("    shift %d (t = %3d): %5.1f -> %5.1f\n", k, tr[k],
                share(tr[k] - 5:1), share(tr[k] + 0:4)))
  }
  cat(sprintf("    flat phase (t >= %d): %.1f\n", tr[3L] + 2L, share(flat_win)))
  cat(sprintf("    accepted additions per world: S0 %.1f, S3 %.1f (diff %.1f +/- %.1f); accepted co-options %.1f\n",
              mean(add_s0), mean(add_s3), mean(d_add), ci, mean(acc_s3)))
}

elapsed_sec <- proc.time()[["elapsed"]] - test_start_time
cat("\n==============================================================================\n")
cat(sprintf("ALL S3 CHECKS PASSED (%d assertions, 0 failures, %.2f seconds)\n",
            .test_env$pass_count, elapsed_sec))
cat("==============================================================================\n")
