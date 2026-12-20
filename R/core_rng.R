# ==============================================================================
# R/core_rng.R
# Five Isolated Common Random Number (CRN) L'Ecuyer-CMRG Streams per World
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
#
# Stream Allocation Contract (Locked Specification):
#   1. "init"         : Consumer (W^i, f_i, beta_i^mode) draws at t = 0 and
#                       initial J_0 firm (x_j, initial w_{j,f}) draws at t = 0.
#   2. "choice_noise" : Market selection tie-breaks in S0 (and S1 Gumbel shocks
#                       when mu > 0).
#   3. "search_add"   : Target feature f* tie-breaks, 1-bit greedy component
#                       search tie-breaks & lazy NK table lookups during search,
#                       and standard component addition (a_new, w^new, new_bit).
#   4. "search_coopt" : Reserved EXCLUSIVELY for S3 (initial & entrant firm
#                       bricolage propensities p_{c,j}, co-option Bernoulli
#                       draws, g in C_j draws, and w_{f*}^new draws). Untouched
#                       in S0 so S3 under flat tastes (beta^mode = 1/F) matches
#                       S0 bit-for-bit on identical world seeds.
#   5. "entry"        : Exp 2 incumbent selection proportional to q_j(t),
#                       entrant random bitstring x in {0,1}^{N_j}, and initial
#                       entrant characteristic evaluation.
# ==============================================================================

CORE_RNG_STREAM_NAMES <- c(
  "init",
  "choice_noise",
  "search_add",
  "search_coopt",
  "entry"
)

# Internal helper: derive 5 independent L'Ecuyer-CMRG stream seeds from one integer seed
# without mutating caller's global .Random.seed or RNGkind().
.derive_lecuyer_streams <- function(seed_int) {
  seed_int <- as.integer(seed_int)
  if (length(seed_int) != 1L || is.na(seed_int)) {
    stop("`seed_int` must be a single non-NA integer.")
  }

  had_global <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  old_global <- if (had_global) {
    get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  } else {
    NULL
  }
  old_kind <- RNGkind()

  on.exit({
    if (had_global) {
      assign(".Random.seed", old_global, envir = .GlobalEnv)
    } else {
      do.call(RNGkind, as.list(old_kind))
      if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }
  }, add = TRUE)

  RNGkind("L'Ecuyer-CMRG", normal.kind = "Inversion", sample.kind = "Rejection")
  set.seed(seed_int)

  streams <- vector("list", length(CORE_RNG_STREAM_NAMES))
  names(streams) <- CORE_RNG_STREAM_NAMES

  cur <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  streams[[1L]] <- cur
  for (k in 2:length(CORE_RNG_STREAM_NAMES)) {
    cur <- parallel::nextRNGStream(cur)
    streams[[k]] <- cur
  }
  streams
}

#' Create 5 isolated per-world CRN RNG streams
#'
#' @param world_seed Integer scalar world seed.
#' @param replay_seed Optional integer scalar seed for M-3 Fixed-I stochastic
#'   replays. When non-NULL, `"init"` is derived from `world_seed` (freezing
#'   initial consumers & initial firm landscapes) while `"choice_noise"`,
#'   `"search_add"`, `"search_coopt"`, and `"entry"` are derived from
#'   `replay_seed`.
#' @return An environment of class `"core_rng_streams"`.
create_rng_streams <- function(world_seed, replay_seed = NULL) {
  world_seed <- as.integer(world_seed)
  if (length(world_seed) != 1L || is.na(world_seed)) {
    stop("`world_seed` must be a single non-NA integer.")
  }

  base_streams <- .derive_lecuyer_streams(world_seed)

  if (!is.null(replay_seed)) {
    replay_seed <- as.integer(replay_seed)
    if (length(replay_seed) != 1L || is.na(replay_seed)) {
      stop("`replay_seed` must be NULL or a single non-NA integer.")
    }
    rep_streams <- .derive_lecuyer_streams(replay_seed)
    for (nm in CORE_RNG_STREAM_NAMES[CORE_RNG_STREAM_NAMES != "init"]) {
      base_streams[[nm]] <- rep_streams[[nm]]
    }
  }

  rng <- new.env(parent = emptyenv())
  rng$world_seed      <- world_seed
  rng$replay_seed     <- replay_seed
  rng$streams         <- base_streams
  rng$initial_streams <- base_streams
  rng$counts          <- stats::setNames(integer(length(CORE_RNG_STREAM_NAMES)),
                                         CORE_RNG_STREAM_NAMES)
  rng$active_stream   <- NULL
  class(rng) <- c("core_rng_streams", "environment")
  rng
}

#' Deep-copy a core_rng_streams container
clone_rng_streams <- function(rng) {
  if (!inherits(rng, "core_rng_streams") || !is.environment(rng)) {
    stop("`rng` must be a `core_rng_streams` environment.")
  }
  out <- new.env(parent = emptyenv())
  out$world_seed      <- rng$world_seed
  out$replay_seed     <- rng$replay_seed
  out$streams         <- lapply(rng$streams, identity)
  out$initial_streams <- lapply(rng$initial_streams, identity)
  out$counts          <- rng$counts
  out$active_stream   <- NULL
  class(out) <- c("core_rng_streams", "environment")
  out
}

#' Snapshot RNG stream states into a plain list for `identical()` verification
snapshot_rng_streams <- function(rng) {
  if (!inherits(rng, "core_rng_streams") || !is.environment(rng)) {
    stop("`rng` must be a `core_rng_streams` environment.")
  }
  list(
    world_seed  = rng$world_seed,
    replay_seed = rng$replay_seed,
    streams     = lapply(rng$streams, identity),
    counts      = rng$counts
  )
}

#' Check whether a specific stream has remained completely untouched since creation
is_stream_untouched <- function(rng, stream_name) {
  if (!inherits(rng, "core_rng_streams") || !is.environment(rng)) {
    stop("`rng` must be a `core_rng_streams` environment.")
  }
  if (!stream_name %in% CORE_RNG_STREAM_NAMES) {
    stop(sprintf("Unknown stream '%s'.", stream_name))
  }
  identical(rng$streams[[stream_name]], rng$initial_streams[[stream_name]]) &&
    identical(rng$counts[[stream_name]], 0L)
}

#' Execute an expression strictly inside a designated CRN RNG stream
#'
#' Saves and restores caller's `.Random.seed` (and `RNGkind` if `.Random.seed`
#' was initially absent) via `on.exit()`, and safely supports nested switches
#' between distinct streams or re-entrant calls on the active stream.
with_rng_stream <- function(rng, stream_name, expr) {
  if (!inherits(rng, "core_rng_streams") || !is.environment(rng)) {
    stop("`rng` must be a `core_rng_streams` environment created by `create_rng_streams()`.")
  }
  if (!is.character(stream_name) || length(stream_name) != 1L ||
      is.null(rng$streams[[stream_name]])) {
    stop(sprintf(
      "Invalid `stream_name` (%s). Expected one of: %s",
      as.character(stream_name),
      paste(CORE_RNG_STREAM_NAMES, collapse = ", ")
    ))
  }

  # Re-entrant call on the already-active stream: keep live .Random.seed directly
  if (identical(rng$active_stream, stream_name)) {
    rng$counts[[stream_name]] <- rng$counts[[stream_name]] + 1L
    return(force(expr))
  }

  prev_active <- rng$active_stream
  had_global  <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  old_global  <- if (had_global) {
    get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  } else {
    NULL
  }
  old_kind <- if (!had_global) RNGkind() else NULL

  # If transitioning from an outer active stream, flush its live seed first
  if (!is.null(prev_active) && had_global) {
    rng$streams[[prev_active]] <- old_global
  }

  committed <- FALSE
  on.exit({
    if (!committed && exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
      rng$streams[[stream_name]] <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    }
    rng$active_stream <- prev_active
    if (!is.null(prev_active)) {
      # Restore from authoritative rng$streams[[prev_active]] so arbitrary
      # multi-level nesting (e.g. A -> B -> A) never rewinds prev_active.
      assign(".Random.seed", rng$streams[[prev_active]], envir = .GlobalEnv)
    } else if (had_global) {
      assign(".Random.seed", old_global, envir = .GlobalEnv)
    } else {
      do.call(RNGkind, as.list(old_kind))
      if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }
  }, add = TRUE)

  rng$active_stream <- stream_name
  assign(".Random.seed", rng$streams[[stream_name]], envir = .GlobalEnv)

  val <- force(expr)

  rng$streams[[stream_name]] <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  rng$counts[[stream_name]]  <- rng$counts[[stream_name]] + 1L
  committed <- TRUE
  val
}

#' Guard an expression to assert zero RNG consumption (neither global nor streams)
with_zero_rng_guard <- function(rng = NULL, expr) {
  had_global <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  old_global <- if (had_global) {
    get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  } else {
    NULL
  }
  old_kind <- RNGkind()
  old_snap <- if (!is.null(rng)) snapshot_rng_streams(rng) else NULL

  val <- force(expr)

  now_had  <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  now_glob <- if (now_had) get(".Random.seed", envir = .GlobalEnv, inherits = FALSE) else NULL
  now_kind <- RNGkind()

  if (!identical(had_global, now_had) ||
      !identical(old_global, now_glob) ||
      !identical(old_kind, now_kind)) {
    stop("Zero-RNG guard violated: global RNG state changed during protected call.")
  }
  if (!is.null(rng) && !identical(old_snap, snapshot_rng_streams(rng))) {
    stop("Zero-RNG guard violated: per-world CRN stream state changed during protected call.")
  }
  val
}
