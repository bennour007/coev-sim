# ---- setup ----
pacman::p_load(
  tidyverse,
  patchwork,
  future,
  furrr
  # parallelly
)

# Reserve one core so the system stays responsive during long renders
n_workers <- 6L
plan(multisession, workers = n_workers)

# Global reproducibility seed (L'Ecuyer-CMRG for parallel-safe RNG streams)
RNGkind("L'Ecuyer-CMRG")
set.seed(2026)

# ------------------------------------------------------------------------------
# CONFIGURATION
# The paper uses 10,000 replications. Set N_REPS = 100 for a fast ~10-second
# render, or increase to 1000-10000 (ideally with future.apply) for exact curves.
# ------------------------------------------------------------------------------
F_CHARS <- 7L          # Number of product characteristics
N_CONS  <- 10L * F_CHARS
N_REPS  <- 10000L        # Replications per scenario (increase for smoother means)

# Custom publication-ready ggplot2 theme
theme_icc <- function() {
  theme_minimal(base_size = 12) +
    theme(
      plot.title       = element_text(face = "bold", size = 13, hjust = 0),
      plot.subtitle    = element_text(color = "grey35", size = 10),
      legend.position  = "bottom",
      legend.title     = element_text(face = "bold", size = 10),
      panel.grid.minor = element_blank(),
      strip.text       = element_text(face = "bold", size = 11)
    )
}

# Clean colorblind-safe palette for demand regimes
regime_colors <- c(
  "1/F (Diffuse)"     = "#1b9e77",
  "0.5 (Moderate)"    = "#7570b3",
  "0.7 (High)"        = "#d95f02",
  "1.0 (Polarized)"   = "#e7298a"
)

# ---- helpers ----
# Compute Frenken (2006) modularity index M from an F x N binary architecture matrix
calc_modularity <- function(A, F_chars = nrow(A)) {
  P_n <- colSums(A)                       # Pleiotropy of each component
  N   <- ncol(A)                          # Number of components
  1 - sum(log(P_n, base = F_chars)) / N   # M in [0, 1]
}

# Lazy lookup / draw of performance w_f for characteristic f given bitstring x
# Lazy lookup with a single environment hash read instead of exists() + get()
eval_char_perf <- function(firm, f, x_vec) {
  poly_idx <- which(firm$A[f, ] == 1L)
  key      <- paste0(x_vec[poly_idx], collapse = "")
  env_f    <- firm$tables[[f]]
  val      <- env_f[[key]]

  if (is.null(val)) {
    val <- runif(1)
    env_f[[key]] <- val
  }
  val
}

# Evaluate all F characteristics for a firm's current bitstring x
eval_all_perf <- function(firm, x_vec = firm$x) {
  vapply(seq_len(nrow(firm$A)), function(f) eval_char_perf(firm, f, x_vec), numeric(1))
}

# Initialize a new firm with N = 1 fully integrated component (pleiotropy = F)
init_firm <- function(F_chars = F_CHARS) {
  A <- matrix(1L, nrow = F_chars, ncol = 1L)
  x <- sample(0:1, 1)
  tables <- replicate(F_chars, new.env(hash = TRUE, parent = emptyenv()), simplify = FALSE)
  
  firm <- list(
    A            = A,
    x            = x,
    tables       = tables,
    w            = numeric(F_chars),
    resources    = 0L,
    zero_streak  = 0L,
    alive        = TRUE,
    last_beta    = rep(1 / F_chars, F_chars),
    attempts_cur = 0L # Running counter of failed arch attempts since last success
  )
  firm$w <- eval_all_perf(firm)
  firm
}

# Create a consumer preference matrix (I x F) for a given beta_mode
build_beta_matrix <- function(modal_chars, beta_mode, F_chars = F_CHARS) {
  I <- length(modal_chars)
  other_w <- (1 - beta_mode) / (F_chars - 1)
  B <- matrix(other_w, nrow = I, ncol = F_chars)
  B[cbind(seq_len(I), modal_chars)] <- beta_mode
  B
}

# Imperfectly imitate an incumbent firm (for Experiment 2 entry)
imitate_firm <- function(incumbent) {
  F_chars <- nrow(incumbent$A)
  N_comp  <- ncol(incumbent$A)

  # Draw a random starting bit-string in {0, 1}^N on the incumbent's shared landscape
  x_init <- sample(0:1, N_comp, replace = TRUE)

  # Share the incumbent's lookup environments so unvisited bit-strings match identically
  # Safe because architectural innovation replaces firm$tables[[f]] with a fresh new.env()
  entrant <- list(
    A            = incumbent$A,
    x            = x_init,
    tables       = incumbent$tables,
    w            = numeric(F_chars),
    resources    = 0L,
    zero_streak  = 0L,
    alive        = TRUE,
    last_beta    = rep(1 / F_chars, F_chars),
    attempts_cur = 0L
  )
  entrant$w <- eval_all_perf(entrant)
  entrant
}

# ---- innovation-engine ----
# Execute one period of innovation for a surviving firm
innovate_firm <- function(firm) {
  F_chars  <- nrow(firm$A)
  beta_bar <- firm$last_beta

  # 1. Search direction: pick focal characteristic safely without R's length-1 sample() bug
  max_val <- max(beta_bar)
  top_f   <- which(abs(beta_bar - max_val) < 1e-12)
  f_star  <- top_f[sample.int(length(top_f), 1L)]

  # 2. Gear 1: Component innovation (greedy 1-bit local search on polygeny of f*)
  poly_idx <- which(firm$A[f_star, ] == 1L)
  best_w   <- firm$w[f_star]
  best_x   <- NULL

  for (n in poly_idx) {
    x_cand    <- firm$x
    x_cand[n] <- 1L - x_cand[n]
    w_cand    <- eval_char_perf(firm, f_star, x_cand)
    if (w_cand > best_w) {
      best_w <- w_cand
      best_x <- x_cand
    }
  }

  # If component innovation succeeds, adopt it and end innovation for this period
  if (!is.null(best_x)) {
    firm$x <- best_x
    firm$w <- eval_all_perf(firm)
    return(list(firm = firm, arch_success = FALSE, attempts = NA_real_, new_pleio = NA_real_))
  }

  # 3. Gear 2: Architectural innovation (Altenberg constructional selection)
  # Keep attempting while net resources remain positive, stopping on the first success
  old_score <- sum(beta_bar * firm$w)

  while (firm$resources > 0L) {
    firm$resources    <- firm$resources - 1L
    firm$attempts_cur <- firm$attempts_cur + 1L

    # Draw pleiotropy set: f_star is mandatory; other F - 1 traits included with prob 0.5
    new_col <- rbinom(F_chars, size = 1L, prob = 0.5)
    new_col[f_star] <- 1L
    affected <- which(new_col == 1L)

    # Redraw performance only for affected characteristics
    w_new <- firm$w
    w_new[affected] <- runif(length(affected))
    new_score <- sum(beta_bar * w_new)

    if (new_score > old_score) {
      # Accept new architecture: expand A and x, then allocate fresh tables for affected traits
      new_bit <- sample(0:1, 1)
      firm$A  <- cbind(firm$A, new_col)
      firm$x  <- c(firm$x, new_bit)

      for (f in affected) {
        env_f  <- new.env(hash = TRUE, parent = emptyenv())
        poly_f <- which(firm$A[f, ] == 1L)
        key_f  <- paste0(firm$x[poly_f], collapse = "")
        assign(key_f, w_new[f], envir = env_f)
        firm$tables[[f]] <- env_f
      }
      firm$w <- w_new

      attempts_needed   <- firm$attempts_cur
      firm$attempts_cur <- 0L

      return(list(
        firm         = firm,
        arch_success = TRUE,
        attempts     = attempts_needed,
        new_pleio    = sum(new_col)
      ))
    }
  }

  list(firm = firm, arch_success = FALSE, attempts = NA_real_, new_pleio = NA_real_)
}

# ---- sim-driver ----
run_simulation <- function(T_periods = 30,
                           beta_schedule = rep(0.5, 30),
                           allow_entry = FALSE,
                           n_entrants = 3L,
                           F_chars = F_CHARS) {
  I_cons <- 10L * F_chars
  
  # Initialize consumers: fixed minimum thresholds W^i and modal traits f_i
  W_thresh    <- runif(I_cons)
  modal_chars <- rep(seq_len(F_chars), length.out = I_cons)
  
  # Initialize F firms
  firms <- lapply(seq_len(F_chars), function(j) init_firm(F_chars))
  
  # Pre-allocate period-level output vectors
  out <- data.frame(
    t            = seq_len(T_periods),
    n_firms      = NA_real_,
    modularity   = NA_real_,
    resources    = NA_real_,
    components   = NA_real_,
    leader_share = NA_real_,
    attempts     = NA_real_,
    new_pleio    = NA_real_
  )
  
  for (t in seq_len(T_periods)) {
    # 1. Consumer preference weights for period t
    B <- build_beta_matrix(modal_chars, beta_schedule[t], F_chars)
    
    # Active firms
    alive_idx <- which(vapply(firms, function(f) f$alive, logical(1)))
    if (length(alive_idx) == 0L) break
    
    # 2. Market selection: compute I x J_alive utility matrix W = B %*% W_prod
    W_prod <- do.call(cbind, lapply(firms[alive_idx], function(f) f$w))
    U_mat  <- B %*% W_prod # (I x J_alive)
    
    best_pos <- max.col(U_mat, ties.method = "random")
    best_val <- U_mat[cbind(seq_len(I_cons), best_pos)]
    buyers   <- which(best_val >= W_thresh)
    
    # Tally sales per active firm
    sales <- integer(length(alive_idx))
    if (length(buyers) > 0L) {
      tab <- tabulate(best_pos[buyers], nbins = length(alive_idx))
      sales <- tab
    }
    
    # 3. Update resources, customer preferences, and bankruptcy
    for (k in seq_along(alive_idx)) {
      idx <- alive_idx[k]
      s_k <- sales[k]
      firms[[idx]]$resources <- firms[[idx]]$resources + s_k
      
      if (s_k > 0L) {
        firms[[idx]]$zero_streak <- 0L
        cust_k <- buyers[best_pos[buyers] == k]
        firms[[idx]]$last_beta <- colMeans(B[cust_k, , drop = FALSE])
      } else {
        firms[[idx]]$zero_streak <- firms[[idx]]$zero_streak + 1L
        if (firms[[idx]]$zero_streak >= 3L) {
          firms[[idx]]$alive <- FALSE
        }
      }
    }
    
    # Record surviving firms & metrics before innovation
    surv_idx <- which(vapply(firms, function(f) f$alive, logical(1)))
    n_surv   <- length(surv_idx)
    
    if (n_surv > 0L) {
      out$n_firms[t]    <- n_surv
      out$modularity[t] <- mean(vapply(firms[surv_idx], function(f) calc_modularity(f$A, F_chars), numeric(1)))
      out$resources[t]  <- mean(vapply(firms[surv_idx], function(f) f$resources, numeric(1)))
      out$components[t] <- mean(vapply(firms[surv_idx], function(f) ncol(f$A), numeric(1)))
      out$leader_share[t] <- if (sum(sales) > 0) 100 * max(sales) / sum(sales) else 0
    }
    
    # 4. Firm innovation step
    att_vec   <- numeric(0)
    pleio_vec <- numeric(0)
    
    for (idx in surv_idx) {
      res <- innovate_firm(firms[[idx]])
      firms[[idx]] <- res$firm
      if (res$arch_success) {
        att_vec   <- c(att_vec, res$attempts)
        pleio_vec <- c(pleio_vec, res$new_pleio)
      }
    }
    
    if (length(att_vec) > 0L) {
      out$attempts[t]  <- mean(att_vec)
      out$new_pleio[t] <- mean(pleio_vec)
    }
    
    # 5. Entry via imperfect imitation (Experiment 2)
    if (allow_entry && sum(sales) > 0L) {
      probs <- sales / sum(sales)
      for (e in seq_len(n_entrants)) {
        parent_pos <- sample(seq_along(alive_idx), size = 1L, prob = probs)
        parent_idx <- alive_idx[parent_pos]
        firms[[length(firms) + 1L]] <- imitate_firm(firms[[parent_idx]])
      }
    }
  }
  
  out
}

# ---- run-exp1 ----
regimes <- tibble(
  label = factor(
    c("1/F (Diffuse)", "0.5 (Moderate)", "0.7 (High)", "1.0 (Polarized)"),
    levels = c("1/F (Diffuse)", "0.5 (Moderate)", "0.7 (High)", "1.0 (Polarized)")
  ),
  beta_mode = c(1 / F_CHARS, 0.5, 0.7, 1.0)
)

exp1_raw <- bind_rows(lapply(seq_len(nrow(regimes)), function(r) {
  b_val <- regimes$beta_mode[r]
  lbl   <- regimes$label[r]
  
  reps <- future_map(
    seq_len(N_REPS),
    function(rep_i) {
      df <- run_simulation(T_periods = 30, beta_schedule = rep(b_val, 30), allow_entry = FALSE)
      df$rep    <- rep_i
      df$regime <- lbl
      df
    },
    .options = furrr_options(seed = TRUE)
  )
  bind_rows(reps)
}))

# Aggregate means across replications
exp1_sum <- exp1_raw %>%
  group_by(regime, t) %>%
  summarise(
    n_firms    = mean(n_firms, na.rm = TRUE),
    modularity = mean(modularity, na.rm = TRUE),
    resources  = mean(resources, na.rm = TRUE),
    components = mean(components, na.rm = TRUE),
    attempts   = mean(attempts, na.rm = TRUE),
    new_pleio  = mean(new_pleio, na.rm = TRUE),
    .groups    = "drop"
  )

# ---- fig3 ----
p3a <- ggplot(exp1_sum, aes(x = t, y = n_firms, color = regime)) +
  geom_line(linewidth = 1.1) +
  scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
  labs(
    title = "Panel A: Surviving Firms (Constant Preferences)",
    x = "Time (t)", y = "Average Number of Firms"
  ) +
  theme_icc()

p3b <- exp1_sum %>%
  filter(t %in% c(5, 15, 30)) %>%
  mutate(t_lab = factor(paste0("t = ", t), levels = c("t = 5", "t = 15", "t = 30"))) %>%
  ggplot(aes(x = regime, y = modularity, group = 1)) +
  geom_line(color = "#2c3e50", linewidth = 0.9) +
  geom_point(aes(color = regime), size = 3.2) +
  scale_color_manual(values = regime_colors, guide = "none") +
  facet_wrap(~t_lab) +
  labs(
    title = "Panel B: Product Modularity Across Demand Regimes",
    x = expression(beta^{mode}), y = "Modularity Index (M)"
  ) +
  theme_icc() +
  theme(axis.text.x = element_text(angle = 25, hjust = 1))

p3a / p3b

# ---- fig4 ----
p4a <- ggplot(exp1_sum, aes(x = t, y = resources, color = regime)) +
  geom_line(linewidth = 1.1) +
  scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
  labs(
    title = "Panel A: Accumulated Resources per Surviving Firm",
    x = "Time (t)", y = "Average Resources"
  ) +
  theme_icc()

p4b <- exp1_sum %>%
  filter(t %in% c(5, 15, 30)) %>%
  mutate(t_lab = factor(paste0("t = ", t), levels = c("t = 5", "t = 15", "t = 30"))) %>%
  ggplot(aes(x = regime, y = components, group = 1)) +
  geom_line(color = "#2c3e50", linewidth = 0.9) +
  geom_point(aes(color = regime), size = 3.2) +
  scale_color_manual(values = regime_colors, guide = "none") +
  facet_wrap(~t_lab) +
  labs(
    title = "Panel B: Average Number of Product Components (N)",
    x = expression(beta^{mode}), y = "Number of Components"
  ) +
  theme_icc() +
  theme(axis.text.x = element_text(angle = 25, hjust = 1))

p4a / p4b

# ---- fig5 ----
p5a <- ggplot(exp1_sum, aes(x = t, y = attempts, color = regime)) +
  geom_line(linewidth = 1.0, na.rm = TRUE) +
  scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
  labs(
    title = "Panel A: Attempts Before Architectural Innovation Success",
    x = "Time (t)", y = "Mean Attempts"
  ) +
  theme_icc()

p5b <- ggplot(exp1_sum, aes(x = t, y = new_pleio, color = regime)) +
  geom_line(linewidth = 1.0, na.rm = TRUE) +
  scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
  labs(
    title = "Panel B: Pleiotropy of Newly Added Component",
    x = "Time (t)", y = "Mean Pleiotropy (P)"
  ) +
  theme_icc()

p5a / p5b

# ---- run-exp2 ----
make_schedule <- function(t1, t2, t3, T_tot = 120, F_chars = F_CHARS) {
  sched <- numeric(T_tot)
  sched[1:t1]           <- 1.0
  sched[(t1 + 1):t2]    <- 0.7
  sched[(t2 + 1):t3]    <- 0.5
  sched[(t3 + 1):T_tot] <- 1 / F_chars
  sched
}

schedules <- list(
  "Baseline (30-60-90)" = make_schedule(30, 60, 90),
  "Early (15-60-105)"   = make_schedule(15, 60, 105),
  "Late (45-60-75)"     = make_schedule(45, 60, 75)
)

exp2_raw <- bind_rows(lapply(names(schedules), function(s_name) {
  sched <- schedules[[s_name]]
  reps <- future_map(
    seq_len(N_REPS),
    function(rep_i) {
      df <- run_simulation(T_periods = 120, beta_schedule = sched, allow_entry = TRUE, n_entrants = 3L)
      df$rep      <- rep_i
      df$schedule <- s_name
      df
    },
    .options = furrr_options(seed = TRUE)
  )
  bind_rows(reps)
}))

exp2_sum <- exp2_raw %>%
  group_by(schedule, t) %>%
  summarise(
    n_firms      = mean(n_firms, na.rm = TRUE),
    leader_share = mean(leader_share, na.rm = TRUE),
    modularity   = mean(modularity, na.rm = TRUE),
    .groups      = "drop"
  )

# ---- fig6 ----
base_df <- exp2_sum %>% filter(schedule == "Baseline (30-60-90)")

p6a <- ggplot(base_df, aes(x = t, y = n_firms)) +
  geom_vline(xintercept = c(30, 60, 90), linetype = "dashed", color = "grey55") +
  geom_line(color = "#2c3e50", linewidth = 1.1) +
  labs(
    title = "Panel A: Surviving Firms Under Evolving Preferences (30-60-90)",
    x = "Time (t)", y = "Average Number of Firms"
  ) +
  theme_icc()

p6b <- ggplot(base_df, aes(x = t, y = leader_share)) +
  geom_vline(xintercept = c(30, 60, 90), linetype = "dashed", color = "grey55") +
  geom_line(color = "#e7298a", linewidth = 1.1) +
  labs(
    title = "Panel B: Market Leader Share (%)",
    x = "Time (t)", y = "Leader Market Share (%)"
  ) +
  theme_icc()

p6a / p6b

# ---- fig7 ----
sched_colors <- c(
  "Baseline (30-60-90)" = "#2c3e50",
  "Early (15-60-105)"   = "#1b9e77",
  "Late (45-60-75)"     = "#d95f02"
)

p7a <- ggplot(exp2_sum, aes(x = t, y = n_firms, color = schedule)) +
  geom_line(linewidth = 1.1) +
  scale_color_manual(values = sched_colors, name = "Transition Schedule") +
  labs(
    title = "Panel A: Surviving Firms Across Transition Schedules",
    x = "Time (t)", y = "Average Number of Firms"
  ) +
  theme_icc()

p7b <- ggplot(exp2_sum, aes(x = t, y = modularity, color = schedule)) +
  geom_line(linewidth = 1.1) +
  scale_color_manual(values = sched_colors, name = "Transition Schedule") +
  labs(
    title = "Panel B: Degree of Product Modularity Across Transition Schedules",
    x = "Time (t)", y = "Modularity Index (M)"
  ) +
  theme_icc()

p7a / p7b
