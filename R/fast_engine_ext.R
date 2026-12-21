# ==============================================================================
# R/fast_engine_ext.R
# Extended C++ Engine for the Review Checks: Exit Pool and M-3 Frozen Start
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Requires: R/core_*.R, R/ext_*.R, R/fast_engine.R,
#           src/coev_engine.cpp, src/coev_engine_ext.diff
#
# src/coev_engine.cpp stays untouched. The extended engine is that file with
# src/coev_engine_ext.diff applied, compiled into a second library. The patch
# adds two things, both off unless asked for:
#   - ext_exit_pool:   per period, the number of firms that could have exited
#                      and how many of them were ever superior. The random-exit
#                      benchmark then needs one run per world instead of one
#                      run per exit period.
#   - ext_freeze_init: the M-3 frozen start of run_world(), so the frozen
#                      replays run in C++ instead of the R core.
# With both off, the extended engine returns identical() runs to the main one
# (tests/test_fast_ext.R).
# ==============================================================================

#' Apply the extension patch to the engine source and compile it
#'
#' The patched source is written next to the libraries; its md5 names the
#' library (see build_fast_engine()), so a change in either file rebuilds it.
#' `patch` fails loudly if the engine has changed where the patch applies.
build_fast_engine_ext <- function(src = "src/coev_engine.cpp", diff = "src/coev_engine_ext.diff",
                                  out_dir = "_cpp_build") {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  tmp <- tempfile("coev_ext_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  file.copy(src, file.path(tmp, "coev_engine.cpp"))
  log <- system2("patch", c("--forward", "--batch", "-d", tmp, "-p0", "-i", normalizePath(diff)),
                 stdout = TRUE, stderr = TRUE)
  status <- attr(log, "status")
  if (!is.null(status) && status != 0L) {
    stop("Engine patch failed to apply:\n", paste(log, collapse = "\n"))
  }
  patched <- file.path(out_dir, "coev_engine_ext.cpp")
  file.copy(file.path(tmp, "coev_engine.cpp"), patched, overwrite = TRUE)
  build_fast_engine(patched, out_dir = out_dir)
}

#' Run one world on the extended engine
#'
#' Same arguments and result as run_world_fast(). With `exit_pool = TRUE` the
#' result gains attribute "exit_pool" (data frame: t, n_eligible,
#' n_eligible_superior). `config$m3_freeze_init_1bit` is honoured.
#'
#' run_world_fast() is reused unchanged: its `.Call` is redirected through a
#' wrapper that adds the two switches and keeps the extra output.
run_world_ext <- function(world_seed, config, replay_seed = NULL, record = FALSE,
                          exit_pool = FALSE, symbol) {
  freeze <- isTRUE(config$m3_freeze_init_1bit)
  config$m3_freeze_init_1bit <- FALSE
  kept <- NULL
  fn  <- run_world_fast
  env <- new.env(parent = environment(run_world_fast))
  env$.Call <- function(sym, args, streams) {
    args$ext_exit_pool   <- isTRUE(exit_pool)
    args$ext_freeze_init <- freeze
    raw <- base::.Call(sym, args, streams)
    kept <<- raw$exit_pool
    raw
  }
  environment(fn) <- env
  out <- fn(world_seed, config, replay_seed = replay_seed, record = record, symbol = symbol)
  if (freeze) {
    # Keep the run's config as run_world() would report it
    if (record) out$run$config$m3_freeze_init_1bit <- TRUE else out$config$m3_freeze_init_1bit <- TRUE
  }
  if (isTRUE(exit_pool)) {
    attr(out, "exit_pool") <- data.frame(t = seq_along(kept$n_eligible),
                                         n_eligible = kept$n_eligible,
                                         n_eligible_superior = kept$n_eligible_superior)
  }
  out
}

#' run_m3_replays() on the extended engine (supports freeze_init_1bit = TRUE)
run_m3_replays_ext <- function(..., symbol) {
  fn  <- run_m3_replays
  env <- new.env(parent = environment(run_m3_replays))
  env$run_world <- function(world_seed, config, hooks, replay_seed) {
    run_world_ext(world_seed, config, replay_seed = replay_seed, symbol = symbol)
  }
  environment(fn) <- env
  fn(...)
}
