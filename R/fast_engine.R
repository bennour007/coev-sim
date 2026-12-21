# ==============================================================================
# R/fast_engine.R
# C++ Engine Wrapper: same results as run_world() with S1 + S2 + S3 hooks
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_*.R, R/ext_*.R, src/coev_engine.cpp
#
# run_world() in R/core_engine.R stays the locked reference. tests/test_fast.R
# checks that run_world_fast() returns an identical() object on the same seed.
# The final observer tables and the M-3 statistics reuse the locked R functions.
# Two options, off by default: `exit_pool = TRUE` returns the per-period pool
# of firms that could have exited (random-exit benchmark), and
# `config$m3_freeze_init_1bit = TRUE` gives the M-3 frozen start of run_world().
# ==============================================================================

#' Compile the engine (if needed) and return the path of the shared library
#'
#' The file name carries a hash of the source and the R version, so an outdated
#' library is never loaded. `out_dir` is relative to the project root unless
#' it is an absolute path.
build_fast_engine <- function(src = "src/coev_engine.cpp", out_dir = "_cpp_build") {
  key <- substr(unname(tools::md5sum(src)), 1L, 12L)
  tag <- sprintf("coev_engine_%s_R%s", key, getRversion())
  absolute <- grepl("^(/|~|[A-Za-z]:[/\\\\])", out_dir)
  base <- if (absolute) path.expand(out_dir) else file.path(normalizePath(".", winslash = "/"), out_dir)
  lib  <- file.path(base, paste0(tag, .Platform$dynlib.ext))
  if (file.exists(lib)) {
    return(lib)
  }
  dir.create(dirname(lib), showWarnings = FALSE, recursive = TRUE)
  # Compiled files are machine-specific: keep them out of git
  writeLines("*", file.path(dirname(lib), ".gitignore"))

  # Build in a temporary folder, then move into place in one step
  tmp <- tempfile("coev_build_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  file.copy(src, file.path(tmp, "engine.cpp"))
  writeLines(c(
    sprintf("PKG_CPPFLAGS = -I\"%s\"", system.file("include", package = "Rcpp")),
    "PKG_CXXFLAGS = -O2 -ffp-contract=off",
    "PKG_LIBS = $(BLAS_LIBS) $(FLIBS)"
  ), file.path(tmp, "Makevars"))
  old_wd <- setwd(tmp)
  log <- tryCatch(
    system2(file.path(R.home("bin"), "R"), c("CMD", "SHLIB", "-o", "engine.so", "engine.cpp"),
            stdout = TRUE, stderr = TRUE),
    finally = setwd(old_wd)
  )
  built <- file.path(tmp, "engine.so")
  if (!file.exists(built)) {
    stop("C++ engine failed to compile:\n", paste(log, collapse = "\n"))
  }
  partial <- paste0(lib, ".", Sys.getpid())
  file.copy(built, partial)
  file.rename(partial, lib)
  lib
}

#' Load the compiled engine into this R process (once) and return its symbol
fast_engine_symbol <- function(lib = build_fast_engine()) {
  loadNamespace("Rcpp")
  name   <- sub("\\.[^.]+$", "", basename(lib))
  loaded <- getLoadedDLLs()
  dll    <- if (name %in% names(loaded)) loaded[[name]] else dyn.load(lib)
  getNativeSymbolInfo("coev_run_world", dll)
}

# A list of equal-length columns as a data frame
.as_frame <- function(cols) {
  attr(cols, "row.names") <- .set_row_names(length(cols[[1L]]))
  class(cols) <- "data.frame"
  cols
}

#' Run one world in C++
#'
#' Equivalent to `run_world()` with all three extension hooks merged; the
#' switches are read from `config` (`delta`, `debt_limit`, `extra$fixed_p_c`).
#' @param record If TRUE, return `list(run, debt_tracker, accuracy)`, where
#'   `accuracy` is the share of purchases that were the noiseless best product.
#' @param exit_pool If TRUE, the result gains attribute "exit_pool" (data
#'   frame: t, n_eligible, n_eligible_superior). The run itself is unchanged.
run_world_fast <- function(world_seed, config = make_sim_config(), replay_seed = NULL,
                           record = FALSE, exit_pool = FALSE, symbol = fast_engine_symbol()) {
  if (!inherits(config, "co_evo_config")) {
    stop("`config` must be created via `make_sim_config()`.")
  }
  rng   <- create_rng_streams(world_seed = world_seed, replay_seed = replay_seed)
  p_fix <- s3_fixed_p_c(config)
  args  <- c(unclass(config), list(fixed_p_c = if (is.null(p_fix)) NA_real_ else p_fix,
                                   exit_pool = isTRUE(exit_pool)))
  raw   <- .Call(symbol, args, rng$streams)
  pool  <- NULL
  if (isTRUE(exit_pool)) {
    pool <- data.frame(t = seq_along(raw$exit_pool$n_eligible),
                       n_eligible = raw$exit_pool$n_eligible,
                       n_eligible_superior = raw$exit_pool$n_eligible_superior)
  }

  obs_out <- NULL
  if (config$observer) {
    obs <- list2env(raw$observer, parent = emptyenv())
    obs$T_periods       <- config$T_periods
    obs$renewal_horizon <- config$renewal_horizon
    obs$shift_periods   <- detect_shift_periods(
      if (config$is_mixed_regime) NULL else config$beta_schedule
    )
    obs$capacity <- length(raw$firms_summary$firm_id)
    fs    <- raw$firms_summary
    firms <- lapply(seq_along(fs$firm_id), function(j) {
      list(birth_t = fs$birth_t[j], alive = fs$alive[j], p_c = fs$p_c[j])
    })
    obs_out <- observer_finalize(obs, firms)
  }

  run <- list(
    world_seed     = as.integer(world_seed),
    replay_seed    = if (is.null(replay_seed)) NA_integer_ else as.integer(replay_seed),
    config         = config,
    period_metrics = .as_frame(raw$period_metrics),
    firms_summary  = .as_frame(raw$firms_summary),
    consumers      = raw$consumers,
    rng_snapshot   = list(
      world_seed  = rng$world_seed,
      replay_seed = rng$replay_seed,
      streams     = stats::setNames(raw$streams, CORE_RNG_STREAM_NAMES),
      counts      = stats::setNames(raw$counts, CORE_RNG_STREAM_NAMES)
    ),
    observer       = obs_out
  )
  class(run) <- c("co_evo_run", "list")
  if (!record) {
    attr(run, "exit_pool") <- pool
    return(run)
  }

  tracker <- new_debt_tracker()
  if (length(raw$debt_log) > 0L) {
    tracker$rows <- list(matrix(raw$debt_log, ncol = 7L, byrow = TRUE))
  }
  out <- list(run = run, debt_tracker = tracker, accuracy = raw$accuracy[1L] / raw$accuracy[2L])
  attr(out, "exit_pool") <- pool
  out
}

#' The locked run_m3_replays(), with its worlds simulated by the C++ engine
#'
#' Supports `freeze_init_1bit = TRUE`: run_m3_replays() passes it to the worlds
#' through `config$m3_freeze_init_1bit`.
run_m3_replays_fast <- function(..., symbol = fast_engine_symbol()) {
  fn  <- run_m3_replays
  env <- new.env(parent = environment(run_m3_replays))
  env$run_world <- function(world_seed, config, hooks, replay_seed) {
    run_world_fast(world_seed, config, replay_seed = replay_seed, symbol = symbol)
  }
  environment(fn) <- env
  fn(...)
}
