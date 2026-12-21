# ==============================================================================
# tests/test_s2.R
# Verification Suite for Stage 2 Extension S2 (Task T-3): Search Debt
#   1. Pure library load, budget gate & hook registry checks
#   2. Nesting: D = 0 is bit-for-bit identical() to S0 (Exp 1 & Exp 2)
#   3. Period invariants for every firm and period, D in {1, 3, 5}
#   4. Unit tests: exit with unpaid debt, one credit try per period, floor -D
#   5. Stream hygiene & debt diagnostics
# Run from the project root: Rscript tests/test_s2.R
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

cat("==============================================================================\n")
cat("S2 VERIFICATION SUITE (Task T-3: Search Debt Credit Line)\n")
cat("==============================================================================\n\n")

# ------------------------------------------------------------------------------
# SECTION 1: Library Load, Budget Gate & Hook Registry
# ------------------------------------------------------------------------------
cat("[1/5] Library load, budget gate & hook registry...\n")

source("R/core_rng.R")
source("R/core_landscape.R")
source("R/core_observer.R")
source("R/core_engine.R")

set.seed(98765, kind = "Mersenne-Twister")
seed_before <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
source("R/ext_debt.R")
assert_identical(seed_before, get(".Random.seed", envir = .GlobalEnv, inherits = FALSE),
                 "Sourcing R/ext_debt.R must not touch global .Random.seed")

s2_hooks <- make_s2_hooks()
assert_true(inherits(s2_hooks, "co_evo_hooks"), "make_s2_hooks() returns co_evo_hooks")
assert_identical(names(Filter(Negate(is.null), unclass(s2_hooks))),
                 c("can_attempt_arch", "post_firm_innovate"),
                 "S2 registers the can_attempt_arch and post_firm_innovate slots only")

# Gate: paid while R > 0; at R <= 0 one try on credit per period, never below -D.
# `k` is the number of paid tries already made this period.
for (D in c(0L, 1L, 3L, 5L)) {
  cfg_d <- make_sim_config(debt_limit = D)
  for (R in -6:3) {
    for (k in 0:2) {
      firm_k <- list(resources = R, cum_paid_tries = 10L + k, s2_paid_mark = 10L)
      want   <- R > 0L || (R > -D && (R == 0L || k == 0L))
      assert_identical(s2_can_attempt_arch(firm_k, cfg_d), want,
                       sprintf("Gate at R = %d, D = %d, %d tries this period", R, D, k))
    }
  }
}
assert_identical(s2_can_attempt_arch(list(resources = -1L), make_sim_config(debt_limit = 3L)), TRUE,
                 "A firm with no recorded tries counts as zero tries this period")

# The invariant hook must reject broken states, not only accept valid ones
cfg_3 <- make_sim_config(debt_limit = 3L)
assert_true(throws_error(s2_check_invariants(list(id = 1L, resources = -4L),
                                             list(paid_tries = 1L), -3L, 1L, cfg_3)),
            "Invariant hook rejects R < -D")
assert_true(throws_error(s2_check_invariants(list(id = 1L, resources = -1L),
                                             list(paid_tries = 3L), 1L, 1L, cfg_3)),
            "Invariant hook rejects more than one credit try in a period")
assert_identical(s2_check_invariants(list(id = 1L, resources = -1L, cum_paid_tries = 7L),
                                     list(paid_tries = 2L), 1L, 1L, cfg_3)$s2_paid_mark, 7L,
                 "Invariant hook stores this period's try count")
assert_true(throws_error(make_s2_hooks(tracker = list())), "Invalid tracker rejected")
cat("  [PASS] Gate truth table, registry, and invariant hook verified.\n\n")

# ------------------------------------------------------------------------------
# SECTION 2: Nesting (D = 0 Bit-for-Bit Identical to S0)
# ------------------------------------------------------------------------------
cat("[2/5] Nesting: D = 0 with S2 hooks loaded vs S0...\n")

nest_seeds_e1 <- 3001:3020
nest_seeds_e2 <- 4001:4005

cfgs_e1 <- lapply(EXP1_REGIMES, function(reg) {
  make_sim_config(T_periods = 30L, regime = reg, debt_limit = 0L)
})
cfgs_e2 <- lapply(EXP2_SCHEDULES, function(tr) {
  make_sim_config(T_periods = 120L, transitions = tr, allow_entry = TRUE, debt_limit = 0L)
})
n_nest_e1 <- length(run_checks(cross_items(cfgs_e1, nest_seeds_e1), function(it) {
  assert_identical(run_world(it$s, it$cfg),
                   run_world(it$s, it$cfg, hooks = make_s2_hooks(new_debt_tracker())),
                   sprintf("Exp 1 nesting (%s, seed %d)", it$cfg$regime_label, it$s))
}))
n_nest_e2 <- length(run_checks(cross_items(cfgs_e2, nest_seeds_e2), function(it) {
  assert_identical(run_world(it$s, it$cfg), run_world(it$s, it$cfg, hooks = s2_hooks),
                   sprintf("Exp 2 nesting (%s, seed %d)", it$cfg$regime_label, it$s))
}))

# Guard against a vacuous nesting test, and check the tracker is a pure observer
cfg_on  <- make_sim_config(T_periods = 30L, regime = "0.5", debt_limit = 3L)
n_moved <- sum(unlist(run_checks(nest_seeds_e1, function(s) {
  r_on <- run_world(s, cfg_on, hooks = s2_hooks)
  assert_identical(r_on, run_world(s, cfg_on, hooks = make_s2_hooks(new_debt_tracker())),
                   "Tracker does not change the run")
  !identical(r_on$period_metrics, run_world(s, cfg_on)$period_metrics)
})))
assert_true(n_moved > 0L, "S2 at D = 3 changes at least one world")
cat(sprintf("  [PASS] identical() runs: Exp 1 %d/%d, Exp 2 %d/%d.\n",
            n_nest_e1, length(EXP1_REGIMES) * length(nest_seeds_e1),
            n_nest_e2, length(EXP2_SCHEDULES) * length(nest_seeds_e2)))
cat(sprintf("         Non-vacuous: D = 3 changes %d/%d worlds (regime 0.5).\n\n",
            n_moved, length(nest_seeds_e1)))

# ------------------------------------------------------------------------------
# SECTION 3: Period Invariants (Every Firm & Period)
# ------------------------------------------------------------------------------
cat("[3/5] Period invariants for D in {1, 3, 5}...\n")

# Run one tracked world, check every firm-period, and return its diagnostics
check_world <- function(seed, cfg, label) {
  tracker <- new_debt_tracker()
  run     <- run_world(seed, cfg, hooks = make_s2_hooks(tracker))
  log     <- debt_tracker_log(tracker)
  D       <- cfg$debt_limit
  fs      <- run$firms_summary

  assert_true(all(log$resources_after >= -D), sprintf("R >= -D every period (%s)", label))
  assert_true(all(fs$min_resources >= -D), sprintf("min_resources >= -D (%s)", label))
  max_tries <- pmax(log$resources_before, 0L) + as.integer(log$resources_before > -D)
  assert_true(all(log$paid_tries <= max_tries),
              sprintf("Paid tries <= max(R, 0) + one credit try (%s)", label))
  credit <- log$paid_tries - pmin(log$paid_tries, pmax(log$resources_before, 0L))
  assert_true(all(credit <= 1L), sprintf("At most one credit try per period (%s)", label))
  assert_identical(log$resources_after, log$resources_before - log$paid_tries,
                   sprintf("Each paid try costs exactly 1 (%s)", label))

  # A firm that found nothing used all it was allowed: its positive resources
  # and then one credit try, unless it already stood at the floor
  stuck <- log$comp_accepted == 0L & log$arch_accepted == 0L
  floor_after <- ifelse(log$resources_before > -D, pmin(log$resources_before, 0L) - 1L,
                        log$resources_before)
  assert_identical(log$resources_after[stuck], as.integer(floor_after[stuck]),
                   sprintf("Unsuccessful search uses every allowed try (%s)", label))

  # Repayment: R = cumulative sales - cumulative paid tries at all times
  assert_identical(fs$resources, fs$cum_sales - fs$cum_paid_tries,
                   sprintf("Sales repay debt one for one (%s)", label))

  list(n_rows = nrow(log), n_ceiling = sum(log$resources_after == -D),
       diag = debt_diagnostics(run, tracker))
}

inv_seeds  <- 5001:5010
diag_table <- list()
tot_rows   <- 0L
for (D in c(1L, 3L, 5L)) {
  cfgs_d1 <- lapply(EXP1_REGIMES, function(reg) {
    make_sim_config(T_periods = 30L, regime = reg, debt_limit = D)
  })
  cfgs_d2 <- lapply(EXP2_SCHEDULES, function(tr) {
    make_sim_config(T_periods = 120L, transitions = tr, allow_entry = TRUE, debt_limit = D)
  })
  check_item <- function(it) {
    check_world(it$s, it$cfg, sprintf("D = %d, %s, seed %d", D, it$cfg$regime_label, it$s))
  }
  res_e1 <- run_checks(cross_items(cfgs_d1, inv_seeds), check_item)
  res_e2 <- run_checks(cross_items(cfgs_d2, inv_seeds[1:2]), check_item)
  for (ex in c("Exp 1", "Exp 2")) {
    res  <- if (ex == "Exp 1") res_e1 else res_e2
    dg   <- do.call(rbind, lapply(res, `[[`, "diag"))
    rows <- sum(vapply(res, `[[`, integer(1L), "n_rows"))
    ceil <- sum(vapply(res, `[[`, integer(1L), "n_ceiling"))
    if (D == 1L) {
      assert_true(ceil > 0L, sprintf("Debt floor is reached (%s, D = %d)", ex, D))
    }
    tot_rows <- tot_rows + rows
    diag_table[[length(diag_table) + 1L]] <- data.frame(
      experiment   = ex,
      D            = D,
      firm_periods = rows,
      at_ceiling   = ceil,
      firms        = nrow(dg),
      used_debt    = sum(dg$used_debt),
      recovered    = sum(dg$recovered),
      rescued      = sum(dg$rescued)
    )
  }
}
cat(sprintf("  [PASS] R >= -D and at most one credit try per period in all %d firm-periods.\n\n", tot_rows))

# ------------------------------------------------------------------------------
# SECTION 4: Unit Tests
# ------------------------------------------------------------------------------
cat("[4/5] Unit tests: exit with unpaid debt, one credit try per period, floor -D...\n")

# Scripted market: firm 2 sells `first_sales` units at t = 1 and nothing after;
# firm 1 takes every other consumer, so firm 1 is always column 1.
scripted_market <- function(first_sales) {
  period <- 0L
  make_hooks(market_choice = function(W_mat, W_thresh, rng, config) {
    period  <<- period + 1L
    choices <- rep(1L, nrow(W_mat))
    if (period == 1L && first_sales > 0L) {
      choices[seq_len(first_sales)] <- 2L
    }
    choices
  })
}
cfg_exit <- make_sim_config(J0_firms = 2L, T_periods = 10L, regime = "0.5", debt_limit = 3L)

# 4a. Exit timing is driven by z_j only, with or without an earlier sale
n_exit_debt <- c(never_sold = 0L, sold_once = 0L)
for (s in 7001:7050) {
  for (k in 0:1) {
    r_x <- run_world(s, cfg_exit, hooks = merge_hooks(make_s2_hooks(), scripted_market(k)))
    f2  <- r_x$firms_summary[2L, ]
    assert_identical(f2$exit_t, 3L + k, sprintf("Firm 2 exits at z = 3 (seed %d, sales %d)", s, k))
    assert_true(!f2$alive && f2$cum_sales == k, "Exit is permanent")
    n_exit_debt[k + 1L] <- n_exit_debt[k + 1L] + as.integer(f2$resources < 0L)
  }
}
assert_true(all(n_exit_debt > 0L), "Some firms exit with unpaid debt")

# 4b. Firm at R = -D sells 1 unit: R = -D + 1 allows at most one paid try
one_try <- integer(0L)
for (D in c(1L, 3L, 5L)) {
  cfg_u <- make_sim_config(debt_limit = D)
  for (s in 8001:8100) {
    rng_u <- create_rng_streams(s)
    firm  <- init_firm(1L, 7L, rng_u)

    firm$resources <- -D
    res_0 <- innovate_firm_step(firm, rng_u, cfg_u, hooks = s2_hooks)
    assert_identical(res_0$paid_tries, 0L, "Firm at R = -D makes no paid try")

    firm$resources <- -D + 1L
    res_1   <- innovate_firm_step(firm, rng_u, cfg_u, hooks = s2_hooks)
    one_try <- c(one_try, res_1$paid_tries)
    assert_identical(res_1$paid_tries, 1L - res_1$comp_accepted,
                     "Firm at R = -D + 1 makes one paid try iff component search is stuck")

    # In debt but above the floor: still only one try on credit
    firm$resources <- 0L
    res_z <- innovate_firm_step(firm, rng_u, cfg_u, hooks = s2_hooks)
    assert_true(res_z$paid_tries <= 1L, "Firm at R = 0 makes at most one credit try")

    # Positive resources: pays as in S0, then at most one more try on credit
    firm$resources <- 2L
    res_2 <- innovate_firm_step(firm, rng_u, cfg_u, hooks = s2_hooks)
    assert_true(res_2$paid_tries <= 3L, "Firm at R = 2 makes at most 2 paid + 1 credit try")
    if (!res_2$arch_accepted && res_2$comp_accepted == 0L) {
      assert_identical(res_2$firm$resources, -1L, "Stuck firm at R = 2 ends at R = -1")
    }
  }
}
assert_identical(max(one_try), 1L, "At most one paid try after one sale at the ceiling")
cat(sprintf("  [PASS] 100/100 firms exit at z = 3; with unpaid debt: %d/50 never sold, %d/50 sold once.\n",
            n_exit_debt[[1L]], n_exit_debt[[2L]]))
cat(sprintf("         At R = -D + 1: max tries = %d over %d cases (%d made the try).\n\n",
            max(one_try), length(one_try), sum(one_try)))

# ------------------------------------------------------------------------------
# SECTION 5: Stream Hygiene & Debt Diagnostics
# ------------------------------------------------------------------------------
cat("[5/5] Stream hygiene & debt diagnostics...\n")

# 5a. Both S2 callbacks draw nothing
rng_z  <- create_rng_streams(41L)
firm_z <- init_firm(1L, 7L, rng_z)
trk_z  <- new_debt_tracker()
hk_z   <- make_s2_hooks(trk_z)
inno_z <- list(paid_tries = 0L, comp_accepted = 0L, arch_accepted = FALSE)
assert_true(with_zero_rng_guard(rng_z, hk_z$can_attempt_arch(firm_z, cfg_3)),
            "can_attempt_arch draws nothing")
# The post hook only adds the try-count mark used by the one-credit-try rule
firm_m <- firm_z
firm_m$s2_paid_mark <- firm_z$cum_paid_tries
assert_identical(with_zero_rng_guard(rng_z, hk_z$post_firm_innovate(firm_z, inno_z, 0L, 1L, cfg_3)),
                 firm_m, "post_firm_innovate draws nothing and changes only the try-count mark")

# 5b. Whole runs: same initial world, no search_coopt or entry draws in Exp 1
for (s in inv_seeds) {
  r_s0 <- run_world(s, cfg_on)
  r_s2 <- run_world(s, cfg_on, hooks = s2_hooks)
  assert_identical(r_s0$consumers, r_s2$consumers, "Same consumers under S2")
  assert_identical(r_s0$rng_snapshot$streams$init, r_s2$rng_snapshot$streams$init,
                   "init stream identical to S0 under S2")
  assert_identical(r_s2$rng_snapshot$counts[["search_coopt"]], 0L, "search_coopt untouched under S2")
  assert_identical(r_s2$rng_snapshot$counts[["entry"]], 0L, "entry untouched under S2 in Exp 1")
}

# 5c. Diagnostics on a hand-built history with known answers
#   firm 1: in debt at t = 1, back to R >= 0 at t = 2, alive   -> recovered, rescued
#   firm 2: in debt from t = 1, never back, exits              -> unpaid debt 2
#   firm 3: never in debt, alive                               -> no flag
#   firm 4: in debt from t = 2, never back, alive              -> rescued only
trk_h <- new_debt_tracker()
trk_h$rows <- list(
  c(1L, 1L, 1L, -1L, 2L, 0L, 1L), c(2L, 1L, 4L, 4L, 0L, 1L, 0L),
  c(1L, 2L, 0L, -2L, 2L, 0L, 1L), c(2L, 2L, -2L, -2L, 0L, 1L, 0L),
  c(1L, 3L, 2L, 1L, 1L, 0L, 1L),  c(2L, 3L, 3L, 2L, 1L, 0L, 1L),
  c(1L, 4L, 1L, 0L, 1L, 0L, 1L),  c(2L, 4L, 1L, -1L, 2L, 0L, 1L)
)
run_h <- list(firms_summary = data.frame(
  firm_id       = 1:4,
  birth_t       = 0L,
  exit_t        = c(NA, 3L, NA, NA),
  alive         = c(TRUE, FALSE, TRUE, TRUE),
  resources     = c(4L, -2L, 2L, -1L),
  min_resources = c(-1L, -2L, 0L, -1L)
))
dg_h <- debt_diagnostics(run_h, trk_h)
assert_identical(dg_h$used_debt, c(TRUE, TRUE, FALSE, TRUE), "used_debt flag")
assert_identical(dg_h$first_debt_t, c(1L, 1L, NA, 2L), "first_debt_t")
assert_identical(dg_h$recovered, c(TRUE, FALSE, FALSE, FALSE), "recovered flag")
assert_identical(dg_h$rescued, c(TRUE, FALSE, FALSE, TRUE), "rescued flag")
assert_identical(dg_h$unpaid_debt, c(0L, 2L, 0L, 1L), "unpaid_debt")

# 5d. A reused tracker or one from another run is an error, not a wrong answer
trk_r <- new_debt_tracker()
hk_r  <- make_s2_hooks(trk_r)
r_1   <- run_world(1L, cfg_on, hooks = hk_r)
assert_true(is.data.frame(debt_diagnostics(r_1, trk_r)), "Fresh tracker accepted")
r_2   <- run_world(2L, cfg_on, hooks = hk_r)
assert_true(throws_error(debt_diagnostics(r_2, trk_r)), "Reused tracker rejected")
assert_true(throws_error(debt_diagnostics(r_1, new_debt_tracker())), "Empty tracker rejected")
cat("  [PASS] S2 callbacks draw nothing; diagnostics match a hand-built history.\n\n")

cat("Debt usage in the invariant runs (descriptive, few worlds):\n")
print(do.call(rbind, diag_table), row.names = FALSE)

elapsed_sec <- proc.time()[["elapsed"]] - test_start_time
cat("\n==============================================================================\n")
cat(sprintf("ALL S2 CHECKS PASSED (%d assertions, 0 failures, %.2f seconds)\n",
            .test_env$pass_count, elapsed_sec))
cat("==============================================================================\n")
