# ==============================================================================
# R/tar_sim_engine.R
# Rcpp Compilation and Per-Worker Memoized Loading for the {targets} + {crew}
# Co-Evolution Simulation Pipeline
# ==============================================================================
# Purpose:
#   Bridges the C++17 simulation engine (`src/sim_engine.cpp`, which replaces
#   the pure-R helpers and simulation driver in `R/co_evolution_replication.R`
#   lines 48-322) with `{targets}` and its 10 parallel `crew` worker processes.
#
# Why this two-stage compile-once / load-many pattern is required:
#   1. External pointers (`NativeSymbolInfo`) created by `Rcpp::sourceCpp()` in
#      the master R session cannot be serialized to `crew` workers (doing so
#      fails with "NULL value passed as symbol address").
#   2. Calling `Rcpp::sourceCpp(..., rebuild = TRUE)` concurrently from 10
#      `crew` workers creates filesystem race conditions in the build cache.
#   3. Therefore:
#      - `compile_sim_engine()` runs strictly ONCE on the master process
#        (`deployment = "main"` in `_targets.R`), compiling `src/sim_engine.cpp`
#        into a deterministic project-local cache directory
#        (`_targets/user/rcpp_cache`) and returning a plain, serializable list
#        (`cpp_path`, `cache_dir`, `cpp_hash`).
#      - `load_sim_engine()` runs inside each `crew` worker, loading the
#        pre-compiled shared library in read-only cache-hit mode
#        (`rebuild = FALSE`) into a private worker-local environment on first
#        use, and returning that memoized environment in O(1) for all
#        subsequent dynamic branches executed by the same worker.
# ==============================================================================

# Private, worker-local cache environment used by `load_sim_engine()`.
# Uses `parent = emptyenv()` because it is strictly a key-value store accessed
# via `$` (never passed to `eval()`), storing:
#   - `env`       : environment holding `run_simulation_cpp` and
#                   `run_simulation_batch_cpp`
#   - `cpp_hash`  : MD5 hash of `src/sim_engine.cpp` at load time
#   - `cache_dir` : cache directory path used at load time
.sim_engine_cache <- new.env(parent = emptyenv())

#' Compile the C++17 simulation engine once on the main `{targets}` process
#'
#' Replaces the pure-R simulation definitions in `R/co_evolution_replication.R`
#' lines 48-322 (`calc_modularity`, `eval_char_perf`, `eval_all_perf`,
#' `init_firm`, `build_beta_matrix`, `imitate_firm`, `innovate_firm`, and
#' `run_simulation`) with a single compiled shared library cached inside
#' `_targets/user/rcpp_cache`.
#'
#' @param cpp_path Character scalar path to `src/sim_engine.cpp` (tracked as a
#'   `format = "file"` target `sim_engine_cpp` in `_targets.R`).
#' @param cache_dir Character scalar path to the project-local Rcpp build cache.
#'   Defaults to `"_targets/user/rcpp_cache"` so build artifacts stay inside the
#'   `{targets}` store and out of `/tmp`.
#' @return A plain, serializable named list with elements `cpp_path`,
#'   `cache_dir`, and `cpp_hash` (MD5 digest of `cpp_path`).
compile_sim_engine <- function(cpp_path,
                               cache_dir = "_targets/user/rcpp_cache") {
  # Guard against missing or misconfigured C++ source path before invoking Rcpp
  if (!is.character(cpp_path) || length(cpp_path) != 1L || !file.exists(cpp_path)) {
    stop("C++ simulation engine source file not found: ", paste(cpp_path, collapse = ", "))
  }

  # Ensure the project-local Rcpp cache directory exists before compilation
  dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)

  # Compute the MD5 content hash of the C++ source file so workers can verify
  # cache freshness if `src/sim_engine.cpp` changes across pipeline runs
  cpp_hash <- unname(tools::md5sum(cpp_path))

  # Create an isolated throwaway environment whose parent is `baseenv()` (not
  # `emptyenv()`, because `Rcpp::sourceCpp()` evaluates generated R wrapper
  # code containing `<-`, `function`, `.Call`, `c`, and `as.numeric`)
  build_env <- new.env(parent = baseenv())

  # Force a clean compilation (`rebuild = TRUE`) strictly on `main` into
  # `cache_dir` so all 10 `crew` workers subsequently hit the compiled cache
  # without invoking the C++ compiler or writing to disk concurrently
  Rcpp::sourceCpp(
    file     = cpp_path,
    cacheDir = cache_dir,
    rebuild  = TRUE,
    env      = build_env
  )

  # Return only plain character scalars (no external pointers) so `{targets}`
  # can serialize `sim_engine_spec` cleanly to `_targets/objects/` and pass it
  # to every `crew` worker
  list(
    cpp_path  = cpp_path,
    cache_dir = cache_dir,
    cpp_hash  = cpp_hash
  )
}

#' Load (and memoize) the pre-compiled C++17 simulation engine on a worker
#'
#' Called at the start of `run_exp1_chunk()` and `run_exp2_chunk()` on each
#' `crew` worker. On the worker's first branch, loads the pre-compiled shared
#' library from `engine_spec$cache_dir` using `rebuild = FALSE` (read-only
#' cache-hit path: `dyn.load()` + Rcpp wrapper binding, zero compiler
#' invocation). Subsequent branches on the same worker reuse the cached
#' environment in O(1).
#'
#' @param engine_spec Serializable list returned by `compile_sim_engine()`,
#'   containing `cpp_path`, `cache_dir`, and `cpp_hash`.
#' @return An environment containing the bound Rcpp functions
#'   `run_simulation_cpp` and `run_simulation_batch_cpp`.
load_sim_engine <- function(engine_spec) {
  # Validate that `engine_spec` carries the required metadata fields
  required_fields <- c("cpp_path", "cache_dir", "cpp_hash")
  if (!is.list(engine_spec) || !all(required_fields %in% names(engine_spec))) {
    stop(
      "Invalid `engine_spec`: expected a list with fields ",
      paste(required_fields, collapse = ", ")
    )
  }

  # Fast path (O(1)): if this worker already loaded the exact same `cpp_hash`
  # from the same `cache_dir`, return the memoized environment immediately
  if (!is.null(.sim_engine_cache$env) &&
      identical(.sim_engine_cache$cpp_hash, engine_spec$cpp_hash) &&
      identical(.sim_engine_cache$cache_dir, engine_spec$cache_dir)) {
    return(.sim_engine_cache$env)
  }

  # Cold-worker path (runs once per worker lifetime, or after `src/sim_engine.cpp`
  # is modified): allocate a fresh private environment inheriting from `baseenv()`
  worker_env <- new.env(parent = baseenv())

  # Load the already-compiled shared library in read-only mode (`rebuild = FALSE`)
  # so concurrent `crew` workers never race on compiler writes
  Rcpp::sourceCpp(
    file     = engine_spec$cpp_path,
    cacheDir = engine_spec$cache_dir,
    rebuild  = FALSE,
    env      = worker_env
  )

  # Memoize the loaded environment and its identifying hash/cache directory on
  # this worker for all subsequent dynamic branches
  .sim_engine_cache$env       <- worker_env
  .sim_engine_cache$cpp_hash  <- engine_spec$cpp_hash
  .sim_engine_cache$cache_dir <- engine_spec$cache_dir

  # Return the worker-local environment exposing `run_simulation_cpp` and
  # `run_simulation_batch_cpp`
  worker_env
}
