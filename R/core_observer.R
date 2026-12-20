# ==============================================================================
# R/core_observer.R
# Pillar 0: Non-Invasive Quality & Selection-Efficiency Observer
# Implements M-1, M-2, M-4 (every period using noiseless W_j^i(t) and ZERO RNG)
# plus M-3 Configurable Fixed-I Stochastic Replay Helper.
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
#
# CRITICAL INVARIANT:
#   Observer functions NEVER call any random number generator (`runif`, `rnorm`,
#   `rbinom`, `sample`, `sample.int`, `max.col(..., ties.method = "random")`,
#   `rank(..., ties.method = "random")`). All rankings and tie-breaks inside the
#   observer are strictly deterministic.
# ==============================================================================

#' Top-quartile rank threshold in a cohort of size J (1 = best rank)
#'
#' Exact 25% for every multiple of 4 (J=4 -> 1, J=8 -> 2, J=12 -> 3), top-2 for
#' J=7, and 1 for J in {1, 2, 3}.
observer_top_quartile_cutoff <- function(J) {
  J <- as.integer(J)
  if (J <= 1L) {
    return(1L)
  }
  as.integer(floor(1.0 + 0.25 * (J - 1L)))
}

#' Detect demand regime shift periods from a period beta_mode schedule
#'
#' Returns integer vector of periods t >= 2 where beta_schedule[t] != beta_schedule[t-1].
#' For Exp 2 baseline (30-60-90), returns c(30L, 60L, 90L), corresponding to
#' pre-shift periods t_pre = c(29L, 59L, 89L). For constant/mixed Exp 1, returns integer(0).
detect_shift_periods <- function(beta_schedule) {
  if (is.null(beta_schedule) || length(beta_schedule) < 2L || all(is.na(beta_schedule))) {
    return(integer(0L))
  }
  diffs <- abs(diff(as.numeric(beta_schedule)))
  which(!is.na(diffs) & diffs > 1e-12) + 1L
}

#' Initialize Pillar 0 Observer state container
observer_init <- function(T_periods,
                          n_initial_firms,
                          beta_schedule = NULL,
                          renewal_horizon = 10L) {
  T_periods       <- as.integer(T_periods)
  n_initial_firms <- as.integer(n_initial_firms)
  renewal_horizon <- as.integer(renewal_horizon)

  obs <- new.env(parent = emptyenv())
  obs$T_periods       <- T_periods
  obs$renewal_horizon <- renewal_horizon
  obs$shift_periods   <- detect_shift_periods(beta_schedule)
  obs$max_hist_W_bar  <- -Inf

  # Sliding 3-period market-share buffers indexed by firm ID
  obs$capacity   <- n_initial_firms
  obs$shares_t   <- numeric(n_initial_firms)
  obs$shares_tm1 <- numeric(n_initial_firms)
  obs$shares_tm2 <- numeric(n_initial_firms)

  # Per-period vectors
  obs$period_leader_id            <- rep(NA_integer_, T_periods)
  obs$period_leader_trailing_sh   <- rep(NA_real_, T_periods)
  obs$period_leader_W_bar         <- rep(NA_real_, T_periods)
  obs$period_max_alive_W_bar      <- rep(NA_real_, T_periods)
  obs$period_max_hist_W_bar       <- rep(NA_real_, T_periods)
  obs$period_active_gap           <- rep(NA_real_, T_periods)
  obs$period_hist_regret          <- rep(NA_real_, T_periods)
  obs$period_mean_p_c             <- rep(NA_real_, T_periods)
  obs$period_n_exits              <- integer(T_periods)
  obs$period_n_killed_sup         <- integer(T_periods)
  obs$period_surv_ids             <- vector("list", T_periods)
  obs$period_surv_gen_W_rank      <- vector("list", T_periods)
  obs$period_surv_gen_borda_rank  <- vector("list", T_periods)

  # Per-firm lifecycle tracking arrays (expanded dynamically on Exp 2 entry)
  obs$firm_seen                   <- rep(FALSE, n_initial_firms)
  obs$firm_birth_t                <- rep(NA_integer_, n_initial_firms)
  obs$firm_initial_t              <- rep(NA_integer_, n_initial_firms)
  obs$firm_initial_W_bar          <- rep(NA_real_, n_initial_firms)
  obs$firm_initial_borda          <- rep(NA_real_, n_initial_firms)
  obs$firm_initial_gen_rank       <- rep(NA_integer_, n_initial_firms)
  obs$firm_initial_niche_borda    <- rep(NA_real_, n_initial_firms)
  obs$firm_initial_niche_rank     <- rep(NA_integer_, n_initial_firms)

  obs$firm_peak_W_bar             <- rep(-Inf, n_initial_firms)
  obs$firm_peak_borda             <- rep(Inf, n_initial_firms)
  obs$firm_peak_gen_rank          <- rep(NA_integer_, n_initial_firms)
  obs$firm_peak_niche_borda       <- rep(Inf, n_initial_firms)
  obs$firm_peak_niche_rank        <- rep(NA_integer_, n_initial_firms)

  obs$firm_last_W_bar             <- rep(NA_real_, n_initial_firms)
  obs$firm_last_borda             <- rep(NA_real_, n_initial_firms)
  obs$firm_last_gen_rank          <- rep(NA_integer_, n_initial_firms)
  obs$firm_last_niche_borda       <- rep(NA_real_, n_initial_firms)
  obs$firm_last_niche_rank        <- rep(NA_integer_, n_initial_firms)

  obs$firm_ever_beat_leader       <- rep(FALSE, n_initial_firms)
  obs$firm_ever_top_quartile      <- rep(FALSE, n_initial_firms)
  obs$firm_ever_rank1_gen         <- rep(FALSE, n_initial_firms)
  obs$firm_ever_rank1_niche       <- rep(FALSE, n_initial_firms)

  obs$firm_exited                 <- rep(FALSE, n_initial_firms)
  obs$firm_exit_t                 <- rep(NA_integer_, n_initial_firms)
  obs$firm_exit_n_active          <- rep(NA_integer_, n_initial_firms)
  obs$firm_exit_W_bar             <- rep(NA_real_, n_initial_firms)
  obs$firm_exit_borda             <- rep(NA_real_, n_initial_firms)
  obs$firm_exit_gen_rank          <- rep(NA_integer_, n_initial_firms)
  obs$firm_exit_niche_borda       <- rep(NA_real_, n_initial_firms)
  obs$firm_exit_niche_rank        <- rep(NA_integer_, n_initial_firms)
  obs$firm_beat_leader_at_exit    <- rep(FALSE, n_initial_firms)
  obs$firm_top_quartile_at_exit   <- rep(FALSE, n_initial_firms)
  obs$firm_killed_sup_at_exit     <- rep(FALSE, n_initial_firms)
  obs$firm_killed_sup_ever        <- rep(FALSE, n_initial_firms)

  class(obs) <- c("pillar0_observer", "environment")
  obs
}

# Internal helper: expand per-firm observer vectors when new entrants join in Exp 2
.observer_ensure_capacity <- function(obs, n_total) {
  if (n_total <= obs$capacity) {
    return(invisible(obs))
  }
  add_n <- as.integer(n_total - obs$capacity)
  obs$shares_t   <- c(obs$shares_t, numeric(add_n))
  obs$shares_tm1 <- c(obs$shares_tm1, numeric(add_n))
  obs$shares_tm2 <- c(obs$shares_tm2, numeric(add_n))

  obs$firm_seen                   <- c(obs$firm_seen, rep(FALSE, add_n))
  obs$firm_birth_t                <- c(obs$firm_birth_t, rep(NA_integer_, add_n))
  obs$firm_initial_t              <- c(obs$firm_initial_t, rep(NA_integer_, add_n))
  obs$firm_initial_W_bar          <- c(obs$firm_initial_W_bar, rep(NA_real_, add_n))
  obs$firm_initial_borda          <- c(obs$firm_initial_borda, rep(NA_real_, add_n))
  obs$firm_initial_gen_rank       <- c(obs$firm_initial_gen_rank, rep(NA_integer_, add_n))
  obs$firm_initial_niche_borda    <- c(obs$firm_initial_niche_borda, rep(NA_real_, add_n))
  obs$firm_initial_niche_rank     <- c(obs$firm_initial_niche_rank, rep(NA_integer_, add_n))

  obs$firm_peak_W_bar             <- c(obs$firm_peak_W_bar, rep(-Inf, add_n))
  obs$firm_peak_borda             <- c(obs$firm_peak_borda, rep(Inf, add_n))
  obs$firm_peak_gen_rank          <- c(obs$firm_peak_gen_rank, rep(NA_integer_, add_n))
  obs$firm_peak_niche_borda       <- c(obs$firm_peak_niche_borda, rep(Inf, add_n))
  obs$firm_peak_niche_rank        <- c(obs$firm_peak_niche_rank, rep(NA_integer_, add_n))

  obs$firm_last_W_bar             <- c(obs$firm_last_W_bar, rep(NA_real_, add_n))
  obs$firm_last_borda             <- c(obs$firm_last_borda, rep(NA_real_, add_n))
  obs$firm_last_gen_rank          <- c(obs$firm_last_gen_rank, rep(NA_integer_, add_n))
  obs$firm_last_niche_borda       <- c(obs$firm_last_niche_borda, rep(NA_real_, add_n))
  obs$firm_last_niche_rank        <- c(obs$firm_last_niche_rank, rep(NA_integer_, add_n))

  obs$firm_ever_beat_leader       <- c(obs$firm_ever_beat_leader, rep(FALSE, add_n))
  obs$firm_ever_top_quartile      <- c(obs$firm_ever_top_quartile, rep(FALSE, add_n))
  obs$firm_ever_rank1_gen         <- c(obs$firm_ever_rank1_gen, rep(FALSE, add_n))
  obs$firm_ever_rank1_niche       <- c(obs$firm_ever_rank1_niche, rep(FALSE, add_n))

  obs$firm_exited                 <- c(obs$firm_exited, rep(FALSE, add_n))
  obs$firm_exit_t                 <- c(obs$firm_exit_t, rep(NA_integer_, add_n))
  obs$firm_exit_n_active          <- c(obs$firm_exit_n_active, rep(NA_integer_, add_n))
  obs$firm_exit_W_bar             <- c(obs$firm_exit_W_bar, rep(NA_real_, add_n))
  obs$firm_exit_borda             <- c(obs$firm_exit_borda, rep(NA_real_, add_n))
  obs$firm_exit_gen_rank          <- c(obs$firm_exit_gen_rank, rep(NA_integer_, add_n))
  obs$firm_exit_niche_borda       <- c(obs$firm_exit_niche_borda, rep(NA_real_, add_n))
  obs$firm_exit_niche_rank        <- c(obs$firm_exit_niche_rank, rep(NA_integer_, add_n))
  obs$firm_beat_leader_at_exit    <- c(obs$firm_beat_leader_at_exit, rep(FALSE, add_n))
  obs$firm_top_quartile_at_exit   <- c(obs$firm_top_quartile_at_exit, rep(FALSE, add_n))
  obs$firm_killed_sup_at_exit     <- c(obs$firm_killed_sup_at_exit, rep(FALSE, add_n))
  obs$firm_killed_sup_ever        <- c(obs$firm_killed_sup_ever, rep(FALSE, add_n))

  obs$capacity <- as.integer(n_total)
  invisible(obs)
}

#' Compute deterministic M-1 dual rankings on noiseless W_mat (I x J_active)
#'
#' @param W_mat Numeric matrix (I_cons x J_active) of noiseless W_j^i(t).
#' @param W_prod Numeric matrix (F_chars x J_active) of firm characteristic vectors w_j(t).
#' @param modal_chars Integer vector of length I_cons with consumer modal features f_i.
#' @param B Numeric matrix (I_cons x F_chars) of period-t consumer weights.
#' @return List with `W_bar`, `borda_score`, `gen_rank`, `gen_W_rank`,
#'   `strongest_f`, `niche_borda`, `niche_rank` (each of length J_active).
compute_m1_rankings <- function(W_mat, W_prod, modal_chars, B) {
  I_cons   <- nrow(W_mat)
  J_active <- ncol(W_mat)
  F_chars  <- nrow(W_prod)

  # 1. Generalist quality \bar{W}_j(t) = (1 / I) * sum_i W_j^i(t)
  W_bar <- colMeans(W_mat)

  # 2. Per-consumer deterministic ordinal ranks (1 = best / highest W_j^i)
  rank_mat <- matrix(0.0, nrow = I_cons, ncol = J_active)
  W_round  <- round(W_mat, 12L)
  for (i in seq_len(I_cons)) {
    rank_mat[i, ] <- rank(-W_round[i, ], ties.method = "average")
  }
  borda_score <- colMeans(rank_mat)

  # Discrete generalist ranks in {1..J_active} (1 = best; exact ties get min rank)
  gen_rank   <- as.integer(rank(round(borda_score, 12L), ties.method = "min"))
  gen_W_rank <- as.integer(rank(-round(W_bar, 12L), ties.method = "min"))

  # 3. Niche segment rank r_j^seg(t): rank among consumers whose modal feature
  #    equals firm j's strongest feature argmax_f w_{j,f}(t)
  strongest_f <- integer(J_active)
  for (k in seq_len(J_active)) {
    strongest_f[k] <- which.max(round(W_prod[, k], 12L))
  }

  # Precompute segment Borda vector & discrete segment rank per feature f used
  seg_borda_by_f <- vector("list", F_chars)
  seg_rank_by_f  <- vector("list", F_chars)
  unique_f       <- unique(strongest_f)

  # Mean modal weight across consumers (used only if a modal segment is empty)
  mean_modal_beta <- mean(B[cbind(seq_len(I_cons), modal_chars)])

  for (f in unique_f) {
    seg_idx <- which(modal_chars == f)
    if (length(seg_idx) > 0L) {
      seg_borda <- colMeans(rank_mat[seg_idx, , drop = FALSE])
    } else {
      # Deterministic zero-RNG fallback if 0 consumers drew modal trait f
      other_w <- (1.0 - mean_modal_beta) / (F_chars - 1L)
      b_syn   <- rep(other_w, F_chars)
      b_syn[f] <- mean_modal_beta
      w_syn   <- as.numeric(crossprod(b_syn, W_prod))
      seg_borda <- rank(-round(w_syn, 12L), ties.method = "average")
    }
    seg_borda_by_f[[f]] <- seg_borda
    seg_rank_by_f[[f]]  <- as.integer(rank(round(seg_borda, 12L), ties.method = "min"))
  }

  niche_borda <- numeric(J_active)
  niche_rank  <- integer(J_active)
  for (k in seq_len(J_active)) {
    f_k            <- strongest_f[k]
    niche_borda[k] <- seg_borda_by_f[[f_k]][k]
    niche_rank[k]  <- seg_rank_by_f[[f_k]][k]
  }

  list(
    W_bar       = W_bar,
    borda_score = borda_score,
    gen_rank    = gen_rank,
    gen_W_rank  = gen_W_rank,
    strongest_f = strongest_f,
    niche_borda = niche_borda,
    niche_rank  = niche_rank
  )
}

#' Record one period of Pillar 0 Observer metrics (post-Step 3 Accounting & Exit,
#' pre-Step 4 Innovation, using period-t noiseless W_mat)
#'
#' ZERO RNG CONSUMPTION GUARANTEED.
observer_step <- function(obs,
                          t,
                          firms,
                          alive_idx,
                          surv_idx,
                          exited_idx,
                          sales_alive,
                          W_mat,
                          W_prod,
                          modal_chars,
                          B) {
  n_total <- length(firms)
  .observer_ensure_capacity(obs, n_total)

  # Shift 3-period trailing market-share buffers
  obs$shares_tm2 <- obs$shares_tm1
  obs$shares_tm1 <- obs$shares_t
  obs$shares_t   <- numeric(obs$capacity)

  J_active <- length(alive_idx)
  if (J_active == 0L) {
    obs$period_n_exits[t]      <- 0L
    obs$period_n_killed_sup[t] <- 0L
    obs$period_surv_ids[[t]]   <- integer(0L)
    return(invisible(obs))
  }

  tot_sales <- sum(sales_alive)
  if (tot_sales > 0L) {
    obs$shares_t[alive_idx] <- as.numeric(sales_alive) / as.numeric(tot_sales)
  }

  # 1. Compute M-1 noiseless dual rankings across all J_active competitors at Step 2
  m1 <- compute_m1_rankings(
    W_mat       = W_mat,
    W_prod      = W_prod,
    modal_chars = modal_chars,
    B           = B
  )

  # Update historical max generalist quality \max_{\tau <= t, k} \bar{W}_k(\tau)
  cur_max_active_W <- max(m1$W_bar)
  if (cur_max_active_W > obs$max_hist_W_bar) {
    obs$max_hist_W_bar <- cur_max_active_W
  }

  # Map active positions 1..J_active to firm IDs
  pos_by_id <- integer(obs$capacity)
  pos_by_id[alive_idx] <- seq_len(J_active)

  # 2. Identify 3-period trailing market-share leader j_leader(t) among surviving firms
  n_surv <- length(surv_idx)
  w_len  <- min(3L, as.integer(t))
  trailing_sh_all <- (obs$shares_t + obs$shares_tm1 + obs$shares_tm2) / w_len

  leader_id  <- NA_integer_
  leader_pos <- NA_integer_

  if (n_surv > 0L) {
    surv_pos     <- pos_by_id[surv_idx]
    surv_trail   <- round(trailing_sh_all[surv_idx], 12L)
    surv_sales_t <- sales_alive[surv_pos]
    surv_W_bar   <- round(m1$W_bar[surv_pos], 12L)

    # Deterministic lexicographic argmax: trailing share -> current sales -> W_bar -> lowest firm ID
    ord <- order(-surv_trail, -surv_sales_t, -surv_W_bar, surv_idx)
    best_surv_k <- ord[1L]
    leader_id   <- surv_idx[best_surv_k]
    leader_pos  <- surv_pos[best_surv_k]

    leader_W_bar    <- m1$W_bar[leader_pos]
    max_alive_W_bar <- max(m1$W_bar[surv_pos])

    obs$period_leader_id[t]          <- leader_id
    obs$period_leader_trailing_sh[t] <- trailing_sh_all[leader_id]
    obs$period_leader_W_bar[t]       <- leader_W_bar
    obs$period_max_alive_W_bar[t]    <- max_alive_W_bar
    obs$period_max_hist_W_bar[t]     <- obs$max_hist_W_bar
    obs$period_active_gap[t]         <- max_alive_W_bar - leader_W_bar
    obs$period_hist_regret[t]        <- obs$max_hist_W_bar - leader_W_bar
    obs$period_mean_p_c[t]           <- mean(vapply(firms[surv_idx], `[[`, numeric(1L), "p_c"))

    # Surviving-only ranks for M-4 Top-2 quality renewal check
    obs$period_surv_ids[[t]]            <- surv_idx
    obs$period_surv_gen_W_rank[[t]]     <- as.integer(rank(-round(m1$W_bar[surv_pos], 12L), ties.method = "min"))
    obs$period_surv_gen_borda_rank[[t]] <- as.integer(rank(round(m1$borda_score[surv_pos], 12L), ties.method = "min"))
  } else {
    obs$period_max_hist_W_bar[t] <- obs$max_hist_W_bar
    obs$period_surv_ids[[t]]     <- integer(0L)
  }

  # 3. Update per-firm M-1 lifecycle trajectories & M-2 superior indicators
  top_q_cut <- observer_top_quartile_cutoff(J_active)
  leader_gen_rank   <- if (!is.na(leader_pos)) m1$gen_rank[leader_pos] else NA_integer_
  leader_niche_rank <- if (!is.na(leader_pos)) m1$niche_rank[leader_pos] else NA_integer_

  for (k in seq_len(J_active)) {
    fid <- alive_idx[k]
    w_b <- m1$W_bar[k]
    b_s <- m1$borda_score[k]
    g_r <- m1$gen_rank[k]
    n_b <- m1$niche_borda[k]
    n_r <- m1$niche_rank[k]

    if (!obs$firm_seen[fid]) {
      obs$firm_seen[fid]                <- TRUE
      obs$firm_birth_t[fid]             <- firms[[fid]]$birth_t
      obs$firm_initial_t[fid]           <- as.integer(t)
      obs$firm_initial_W_bar[fid]       <- w_b
      obs$firm_initial_borda[fid]       <- b_s
      obs$firm_initial_gen_rank[fid]    <- g_r
      obs$firm_initial_niche_borda[fid] <- n_b
      obs$firm_initial_niche_rank[fid]  <- n_r
      obs$firm_peak_gen_rank[fid]       <- g_r
      obs$firm_peak_niche_rank[fid]     <- n_r
    }

    if (w_b > obs$firm_peak_W_bar[fid]) obs$firm_peak_W_bar[fid] <- w_b
    if (b_s < obs$firm_peak_borda[fid]) obs$firm_peak_borda[fid] <- b_s
    if (is.na(obs$firm_peak_gen_rank[fid]) || g_r < obs$firm_peak_gen_rank[fid]) {
      obs$firm_peak_gen_rank[fid] <- g_r
    }
    if (n_b < obs$firm_peak_niche_borda[fid]) obs$firm_peak_niche_borda[fid] <- n_b
    if (is.na(obs$firm_peak_niche_rank[fid]) || n_r < obs$firm_peak_niche_rank[fid]) {
      obs$firm_peak_niche_rank[fid] <- n_r
    }

    obs$firm_last_W_bar[fid]       <- w_b
    obs$firm_last_borda[fid]       <- b_s
    obs$firm_last_gen_rank[fid]    <- g_r
    obs$firm_last_niche_borda[fid] <- n_b
    obs$firm_last_niche_rank[fid]  <- n_r

    beat_ldr_now <- (!is.na(leader_pos)) &&
      ((g_r < leader_gen_rank) || (n_r < leader_niche_rank))
    top_q_now    <- (g_r <= top_q_cut) || (n_r <= top_q_cut)

    if (beat_ldr_now) obs$firm_ever_beat_leader[fid] <- TRUE
    if (top_q_now)    obs$firm_ever_top_quartile[fid] <- TRUE
    if (g_r == 1L)    obs$firm_ever_rank1_gen[fid] <- TRUE
    if (n_r == 1L)    obs$firm_ever_rank1_niche[fid] <- TRUE
  }

  # 4. Record M-2 Premature Exit metrics for firms exiting in period t (z_j >= 3)
  n_exits_t <- length(exited_idx)
  n_ks_t    <- 0L

  if (n_exits_t > 0L) {
    for (fid in exited_idx) {
      k   <- pos_by_id[fid]
      g_r <- m1$gen_rank[k]
      n_r <- m1$niche_rank[k]

      beat_ldr_exit <- (!is.na(leader_pos)) &&
        ((g_r < leader_gen_rank) || (n_r < leader_niche_rank))
      top_q_exit    <- (g_r <= top_q_cut) || (n_r <= top_q_cut)
      ks_at_exit    <- beat_ldr_exit || top_q_exit
      ks_ever       <- ks_at_exit || obs$firm_ever_beat_leader[fid] || obs$firm_ever_top_quartile[fid]

      obs$firm_exited[fid]               <- TRUE
      obs$firm_exit_t[fid]               <- as.integer(t)
      obs$firm_exit_n_active[fid]        <- as.integer(J_active)
      obs$firm_exit_W_bar[fid]           <- m1$W_bar[k]
      obs$firm_exit_borda[fid]           <- m1$borda_score[k]
      obs$firm_exit_gen_rank[fid]        <- g_r
      obs$firm_exit_niche_borda[fid]     <- m1$niche_borda[k]
      obs$firm_exit_niche_rank[fid]      <- n_r
      obs$firm_beat_leader_at_exit[fid]  <- beat_ldr_exit
      obs$firm_top_quartile_at_exit[fid] <- top_q_exit
      obs$firm_killed_sup_at_exit[fid]   <- ks_at_exit
      obs$firm_killed_sup_ever[fid]      <- ks_ever

      if (ks_ever) {
        n_ks_t <- n_ks_t + 1L
      }
    }
  }

  obs$period_n_exits[t]      <- n_exits_t
  obs$period_n_killed_sup[t] <- n_ks_t

  invisible(obs)
}

#' Finalize Pillar 0 Observer into structured period, firm, renewal, and run-summary tables
observer_finalize <- function(obs, firms) {
  n_total <- length(firms)
  .observer_ensure_capacity(obs, n_total)
  T_per <- obs$T_periods

  period_df <- data.frame(
    t                     = seq_len(T_per),
    leader_id             = obs$period_leader_id,
    leader_trailing_share = obs$period_leader_trailing_sh,
    leader_W_bar          = obs$period_leader_W_bar,
    max_alive_W_bar       = obs$period_max_alive_W_bar,
    max_hist_W_bar        = ifelse(is.finite(obs$period_max_hist_W_bar),
                                   obs$period_max_hist_W_bar, NA_real_),
    active_gap            = obs$period_active_gap,
    hist_regret           = obs$period_hist_regret,
    mean_p_c              = obs$period_mean_p_c,
    n_exits               = obs$period_n_exits,
    n_killed_superior     = obs$period_n_killed_sup,
    stringsAsFactors      = FALSE
  )

  ids <- seq_len(n_total)
  birth_vec <- vapply(firms, `[[`, integer(1L), "birth_t")
  alive_vec <- vapply(firms, `[[`, logical(1L), "alive")
  pc_vec    <- vapply(firms, `[[`, numeric(1L), "p_c")

  firm_df <- data.frame(
    firm_id               = ids,
    birth_t               = birth_vec,
    alive_end             = alive_vec,
    p_c                   = pc_vec,
    seen_in_market        = obs$firm_seen[ids],
    initial_t             = obs$firm_initial_t[ids],
    initial_W_bar         = obs$firm_initial_W_bar[ids],
    initial_borda         = obs$firm_initial_borda[ids],
    initial_gen_rank      = obs$firm_initial_gen_rank[ids],
    initial_niche_borda   = obs$firm_initial_niche_borda[ids],
    initial_niche_rank    = obs$firm_initial_niche_rank[ids],
    peak_W_bar            = ifelse(is.finite(obs$firm_peak_W_bar[ids]),
                                   obs$firm_peak_W_bar[ids], NA_real_),
    peak_borda            = ifelse(is.finite(obs$firm_peak_borda[ids]),
                                   obs$firm_peak_borda[ids], NA_real_),
    peak_gen_rank         = obs$firm_peak_gen_rank[ids],
    peak_niche_borda      = ifelse(is.finite(obs$firm_peak_niche_borda[ids]),
                                   obs$firm_peak_niche_borda[ids], NA_real_),
    peak_niche_rank       = obs$firm_peak_niche_rank[ids],
    last_W_bar            = obs$firm_last_W_bar[ids],
    last_gen_rank         = obs$firm_last_gen_rank[ids],
    last_niche_rank       = obs$firm_last_niche_rank[ids],
    exited                = obs$firm_exited[ids],
    exit_t                = obs$firm_exit_t[ids],
    exit_n_active         = obs$firm_exit_n_active[ids],
    exit_W_bar            = obs$firm_exit_W_bar[ids],
    exit_borda            = obs$firm_exit_borda[ids],
    exit_gen_rank         = obs$firm_exit_gen_rank[ids],
    exit_niche_borda      = obs$firm_exit_niche_borda[ids],
    exit_niche_rank       = obs$firm_exit_niche_rank[ids],
    ever_rank1_gen        = obs$firm_ever_rank1_gen[ids],
    ever_rank1_niche      = obs$firm_ever_rank1_niche[ids],
    beat_leader_at_exit   = obs$firm_beat_leader_at_exit[ids],
    top_quartile_at_exit  = obs$firm_top_quartile_at_exit[ids],
    killed_superior_exit  = obs$firm_killed_sup_at_exit[ids],
    killed_superior_ever  = obs$firm_killed_sup_ever[ids],
    stringsAsFactors      = FALSE
  )

  # M-4: Exp 2 Incumbent Renewal across regime shifts
  shifts <- obs$shift_periods
  if (length(shifts) > 0L) {
    n_sh <- length(shifts)
    t_pre_vec          <- shifts - 1L
    t_eval_vec         <- pmin(T_per, t_pre_vec + obs$renewal_horizon)
    pre_leader_vec     <- integer(n_sh)
    alive_at_eval_vec  <- logical(n_sh)
    retained_ldr_vec   <- logical(n_sh)
    top2_quality_vec   <- logical(n_sh)
    renewed_vec        <- logical(n_sh)

    for (s in seq_len(n_sh)) {
      t_pre  <- t_pre_vec[s]
      t_eval <- t_eval_vec[s]
      j_pre  <- obs$period_leader_id[t_pre]
      pre_leader_vec[s] <- j_pre

      if (!is.na(j_pre)) {
        surv_eval <- obs$period_surv_ids[[t_eval]]
        pos_eval  <- match(j_pre, surv_eval)
        if (!is.na(pos_eval)) {
          alive_at_eval_vec[s] <- TRUE
          ret_ldr <- identical(obs$period_leader_id[t_eval], j_pre)
          top2_q  <- (obs$period_surv_gen_W_rank[[t_eval]][pos_eval] <= 2L) ||
                     (obs$period_surv_gen_borda_rank[[t_eval]][pos_eval] <= 2L)
          retained_ldr_vec[s] <- ret_ldr
          top2_quality_vec[s] <- top2_q
          renewed_vec[s]      <- ret_ldr || top2_q
        }
      }
    }

    renewal_df <- data.frame(
      shift_index         = seq_len(n_sh),
      t_pre               = t_pre_vec,
      t_shift             = shifts,
      t_eval              = t_eval_vec,
      pre_leader_id       = pre_leader_vec,
      alive_at_eval       = alive_at_eval_vec,
      retained_leadership = retained_ldr_vec,
      top2_quality        = top2_quality_vec,
      renewed             = renewed_vec,
      stringsAsFactors    = FALSE
    )
    valid_sh <- !is.na(renewal_df$pre_leader_id)
    renewal_rate <- if (any(valid_sh)) 100.0 * mean(renewal_df$renewed[valid_sh]) else NA_real_
  } else {
    renewal_df <- data.frame(
      shift_index         = integer(0L),
      t_pre               = integer(0L),
      t_shift             = integer(0L),
      t_eval              = integer(0L),
      pre_leader_id       = integer(0L),
      alive_at_eval       = logical(0L),
      retained_leadership = logical(0L),
      top2_quality        = logical(0L),
      renewed             = logical(0L),
      stringsAsFactors    = FALSE
    )
    renewal_rate <- NA_real_
  }

  # M-2 Run-level aggregates
  exited_mask <- firm_df$exited
  n_exited    <- sum(exited_mask)
  n_ks_ever   <- sum(firm_df$killed_superior_ever[exited_mask])
  n_ks_exit   <- sum(firm_df$killed_superior_exit[exited_mask])

  killed_sup_rate      <- if (n_exited > 0L) n_ks_ever / n_exited else 0.0
  killed_sup_exit_rate <- if (n_exited > 0L) n_ks_exit / n_exited else 0.0

  best_ever_killed <- as.integer(any(
    exited_mask & (firm_df$ever_rank1_gen | firm_df$ever_rank1_niche)
  ))
  best_exit_killed <- as.integer(any(
    exited_mask & ((firm_df$exit_gen_rank == 1L) | (firm_df$exit_niche_rank == 1L)),
    na.rm = TRUE
  ))

  valid_gap <- !is.na(period_df$active_gap)
  mean_active_gap  <- if (any(valid_gap)) mean(period_df$active_gap[valid_gap]) else NA_real_
  final_active_gap <- period_df$active_gap[T_per]
  mean_hist_regret <- if (any(valid_gap)) mean(period_df$hist_regret[valid_gap]) else NA_real_
  final_hist_regret <- period_df$hist_regret[T_per]

  summary_df <- data.frame(
    n_firms_total           = n_total,
    n_exited                = n_exited,
    n_killed_superior       = n_ks_ever,
    n_killed_superior_exit  = n_ks_exit,
    killed_superior_rate    = killed_sup_rate,
    killed_sup_exit_rate    = killed_sup_exit_rate,
    best_ever_killed        = best_ever_killed,
    best_at_exit_killed     = best_exit_killed,
    mean_active_gap         = mean_active_gap,
    final_active_gap        = final_active_gap,
    mean_hist_regret        = mean_hist_regret,
    final_hist_regret       = final_hist_regret,
    incumbent_renewal_rate  = renewal_rate,
    final_mean_p_c          = period_df$mean_p_c[T_per],
    stringsAsFactors        = FALSE
  )

  list(
    period_df  = period_df,
    firm_df    = firm_df,
    renewal_df = renewal_df,
    summary    = summary_df
  )
}

#' M-3 Configurable Fixed-I Steady-State Path-Dependence Replay Helper
#'
#' Freezes the `"init"` stream state from `world_seed` (fixing consumer thresholds
#' W^i, modal features f_i, mixed weights beta_i^mode, and initial J_0 firm
#' designs/landscapes) and replays R distinct stochastic trajectories (`replay_seeds`)
#' across `"choice_noise"`, `"search_add"`, `"search_coopt"`, and `"entry"`.
#'
#' Logs all candidate open M-3 diagnostics cleanly:
#'   1. Leader Entropy (Shannon entropy of final 3-period leader across replays)
#'   2. Survivor-Set Overlap (mean pairwise Jaccard similarity across replay pairs)
#'   3. Initial-vs-Final Rank Correlation & Cross-Replay Final Rank Correlation
run_m3_replays <- function(world_seed,
                           n_replays = 10L,
                           replay_seeds = NULL,
                           config = make_sim_config(observer = TRUE),
                           hooks = NULL,
                           freeze_init_1bit = FALSE,
                           corr_method = c("spearman", "kendall"),
                           entropy_base = 2.0) {
  corr_method <- match.arg(corr_method)
  world_seed  <- as.integer(world_seed)
  n_replays   <- as.integer(n_replays)

  if (is.null(replay_seeds)) {
    replay_seeds <- world_seed * 100000L + seq_len(n_replays)
  } else {
    replay_seeds <- as.integer(replay_seeds)
    n_replays    <- length(replay_seeds)
  }
  if (n_replays < 2L) {
    stop("`run_m3_replays()` requires at least 2 replays.")
  }

  # Ensure observer is enabled so M-1/M-2 ranks & leaders are available
  cfg_rep <- config
  cfg_rep$observer <- TRUE
  cfg_rep$m3_freeze_init_1bit <- isTRUE(freeze_init_1bit)

  J0 <- as.integer(cfg_rep$J0_firms)
  T_per <- as.integer(cfg_rep$T_periods)

  surv_sets       <- vector("list", n_replays)
  final_scores    <- matrix(NA_real_, nrow = J0, ncol = n_replays)
  init_W_mat      <- matrix(NA_real_, nrow = J0, ncol = n_replays)
  final_leaders   <- integer(n_replays)
  init_final_cors <- numeric(n_replays)
  final_n_firms   <- integer(n_replays)
  final_mod       <- numeric(n_replays)
  final_act_gap   <- numeric(n_replays)

  for (r in seq_len(n_replays)) {
    res <- run_world(
      world_seed  = world_seed,
      config      = cfg_rep,
      hooks       = hooks,
      replay_seed = replay_seeds[r]
    )

    obs_f  <- res$observer$firm_df
    obs_p  <- res$observer$period_df
    init_f <- obs_f[obs_f$firm_id <= J0, , drop = FALSE]

    init_W_mat[, r] <- init_f$initial_W_bar
    surv_ids <- init_f$firm_id[init_f$alive_end]
    surv_sets[[r]] <- surv_ids

    # Complete lifecycle final score over initial J0 firms:
    # Survivors score (T_per + 1) + last_W_bar; exited firms score exit_t + exit_W_bar
    f_score <- ifelse(
      init_f$alive_end,
      (T_per + 1.0) + init_f$last_W_bar,
      as.numeric(init_f$exit_t) + init_f$exit_W_bar
    )
    final_scores[, r] <- f_score

    if (stats::sd(init_f$initial_W_bar) > 0 && stats::sd(f_score) > 0) {
      init_final_cors[r] <- stats::cor(init_f$initial_W_bar, f_score, method = corr_method)
    } else {
      init_final_cors[r] <- NA_real_
    }

    ldr <- obs_p$leader_id[T_per]
    final_leaders[r] <- if (is.na(ldr)) 0L else as.integer(ldr)
    final_n_firms[r] <- res$period_metrics$n_firms[T_per]
    final_mod[r]     <- res$period_metrics$modularity[T_per]
    final_act_gap[r] <- obs_p$active_gap[T_per]
  }

  # Verify frozen initial condition invariance across all R replays
  max_init_diff <- max(abs(init_W_mat - init_W_mat[, 1L]))
  if (is.na(max_init_diff) || max_init_diff > 1e-15) {
    stop("M-3 invariant failure: frozen `init` world produced non-identical t=1 firm qualities.")
  }

  # 1. Leader Shannon entropy across replays
  ldr_tab   <- table(final_leaders)
  ldr_probs <- as.numeric(ldr_tab) / n_replays
  leader_entropy <- -sum(ldr_probs * log(ldr_probs, base = entropy_base))
  max_ent        <- if (J0 > 1L) log(J0, base = entropy_base) else 1.0
  leader_entropy_norm <- leader_entropy / max_ent

  # 2. Mean pairwise Jaccard similarity of surviving initial firm sets & cross-replay rank cor
  n_pairs <- (n_replays * (n_replays - 1L)) %/% 2L
  jacc_vec <- numeric(n_pairs)
  pair_cor <- numeric(n_pairs)
  idx_p <- 0L

  for (r1 in seq_len(n_replays - 1L)) {
    s1 <- surv_sets[[r1]]
    for (r2 in (r1 + 1L):n_replays) {
      idx_p <- idx_p + 1L
      s2 <- surv_sets[[r2]]
      uni_len <- length(union(s1, s2))
      jacc_vec[idx_p] <- if (uni_len == 0L) 1.0 else length(intersect(s1, s2)) / uni_len

      if (stats::sd(final_scores[, r1]) > 0 && stats::sd(final_scores[, r2]) > 0) {
        pair_cor[idx_p] <- stats::cor(final_scores[, r1], final_scores[, r2], method = corr_method)
      } else {
        pair_cor[idx_p] <- NA_real_
      }
    }
  }

  replays_df <- data.frame(
    replay_id           = seq_len(n_replays),
    world_seed          = rep(world_seed, n_replays),
    replay_seed         = replay_seeds,
    final_leader_id     = final_leaders,
    n_survivors_final   = final_n_firms,
    survivor_ids        = vapply(surv_sets, function(s) paste(s, collapse = ","), character(1L)),
    init_final_rank_cor = init_final_cors,
    final_modularity    = final_mod,
    final_active_gap    = final_act_gap,
    stringsAsFactors    = FALSE
  )

  summary_df <- data.frame(
    world_seed                  = world_seed,
    n_replays                   = n_replays,
    freeze_init_1bit            = isTRUE(freeze_init_1bit),
    corr_method                 = corr_method,
    leader_entropy              = leader_entropy,
    leader_entropy_norm         = leader_entropy_norm,
    max_leader_prob             = max(ldr_probs),
    n_distinct_leaders          = length(ldr_probs),
    mean_survivor_jaccard       = mean(jacc_vec),
    mean_init_final_rank_cor    = mean(init_final_cors, na.rm = TRUE),
    mean_pairwise_final_rank_cor = mean(pair_cor, na.rm = TRUE),
    stringsAsFactors            = FALSE
  )

  list(
    summary = summary_df,
    replays = replays_df
  )
}
