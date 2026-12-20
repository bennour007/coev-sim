# ==============================================================================
# R/tar_plotting.R
# Publication-Ready Plotting Theme, Palettes, and Figures 1-10 for the
# Experiment 1 Continuous Tastes & Investor Extension (`docs/extension.md`)
# ==============================================================================
# Purpose:
#   Provides `theme_icc()`, colorblind-safe palettes, and pure `ggplot2` +
#   `patchwork` constructors `plot_fig1()` through `plot_fig10()` for:
#     Part I  (Batch A, continuous paper):   fig1, fig2, fig3
#     Part II (Batches B, C, D, investors):  fig4, fig5, fig6, fig7, fig8,
#                                            fig9, fig10
#
# Note:
#   Requires `tidyverse` (`ggplot2`, `dplyr`) and `patchwork` to be attached,
#   which is configured in `_targets.R` via `tar_option_set(packages = ...)`.
# ==============================================================================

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

# Colorblind-safe palette for recorded snapshot periods
period_colors <- c(
  "t = 15"  = "#1b9e77",
  "t = 30"  = "#7570b3",
  "t = 60"  = "#d95f02",
  "t = 120" = "#e7298a"
)

# Colorblind-safe palette for Customer focus (beta) vs Investor focus (alpha)
taste_colors <- c(
  "Customer focus (beta)"  = "#1b9e77",
  "Investor focus (alpha)" = "#d95f02"
)

# Colorblind-safe palette for Batches A, B, and C in Figure 7
money_batch_colors <- c(
  "A. Original (cust = 1)"            = "#2c3e50",
  "B. Self-funded (cust = 1 + p)"     = "#1b9e77",
  "C. Investors (cust = 1, inv = p)"  = "#d95f02"
)

# Colorblind-safe palette for early-loser 3-fate stacked bars in Figure 8
fate_colors <- c(
  "Dead"                    = "#7f8c8d",
  "Alive without customers" = "#e67e22",
  "Alive with customers"    = "#1b9e77"
)

# Sequential 4-band palette for investor payment p in Figure 4
p_band_palette <- c("#66c2a5", "#3288bd", "#5e4fa2", "#d53e4f")

# Internal helper: format integer `t` as ordered factor `"t = 15"`, ...
.as_period_factor <- function(t_vec) {
  u <- sort(unique(as.integer(t_vec)))
  lvls <- paste0("t = ", u)
  factor(paste0("t = ", as.integer(t_vec)), levels = lvls)
}

# Internal helper: friendly labels for contest outcome facets
.label_contest_outcome <- function(outcome_vec) {
  lvls <- c("n_firms", "mod_whole", "mod_whole_sw")
  labs <- c(
    "Surviving Firms",
    "Whole-Product Modularity (Unweighted)",
    "Whole-Product Modularity (Sales-Weighted)"
  )
  factor(outcome_vec, levels = lvls, labels = labs)
}

# ==============================================================================
# PART I: THE PAPER, MADE CONTINUOUS (BATCH A — FIGURES 1, 2, 3)
# ==============================================================================

#' Plot Figure 1: Firms alive vs beta across recorded periods (Batch A)
#'
#' Plots world-level mean surviving firms with 95% CI ribbons across
#' `t in {15, 30, 60, 120}`, overlaying discrete-beta validation dots at `t = 30`
#' from `val_test1` (both `[NEW 1]` random favourites and paper deterministic
#' favourites).
#'
#' @param batch_a_sum List returned by `summarize_batch_a()`.
#' @param val_test1 Tibble returned by `run_validation_test1()`.
#' @return A `ggplot` object.
plot_fig1 <- function(batch_a_sum, val_test1) {
  df <- batch_a_sum$binned |>
    dplyr::mutate(t_lab = .as_period_factor(t))

  dots <- val_test1 |>
    dplyr::mutate(
      mode_lab = dplyr::if_else(
        favourite_mode == "random_favourites",
        "Discrete beta (t = 30, random favs)",
        "Discrete beta (t = 30, paper cyclic favs)"
      )
    )

  ggplot(df, aes(x = beta_mid, y = n_firms_mean, color = t_lab, fill = t_lab)) +
    geom_ribbon(aes(ymin = n_firms_lo, ymax = n_firms_hi), alpha = 0.16, color = NA) +
    geom_line(linewidth = 1.1) +
    geom_point(
      data        = dots,
      mapping     = aes(x = beta, y = n_firms_mean, shape = mode_lab),
      inherit.aes = FALSE,
      color       = "#2c3e50",
      size        = 3.0,
      stroke      = 0.9
    ) +
    scale_color_manual(values = period_colors, name = "Period") +
    scale_fill_manual(values = period_colors, guide = "none") +
    scale_shape_manual(
      values = c(
        "Discrete beta (t = 30, random favs)"       = 16,
        "Discrete beta (t = 30, paper cyclic favs)" = 2
      ),
      name = "Validation (t = 30)"
    ) +
    labs(
      title    = "Figure 1. Firms Alive Across Continuous Customer Focus (Batch A)",
      subtitle = "World-level band means with 95% CIs; dots show discrete-beta checks at t = 30",
      x        = expression("Customer focus (" * beta * ")"),
      y        = "Average Surviving Firms"
    ) +
    theme_icc()
}

#' Plot Figure 2: Customer-block modularity vs beta with empirical peaks (Batch A)
#'
#' Panel A shows unweighted surviving-firm modularity (`mod_cust`); Panel B
#' shows the sales-weighted check (`mod_cust_sw`). Each curve marks its
#' empirical peak `beta*`.
#'
#' @param batch_a_sum List returned by `summarize_batch_a()`.
#' @return A `patchwork` composite ggplot object (`p2a / p2b`).
plot_fig2 <- function(batch_a_sum) {
  df <- batch_a_sum$binned |>
    dplyr::mutate(t_lab = .as_period_factor(t))

  peaks <- batch_a_sum$peaks |>
    dplyr::mutate(t_lab = .as_period_factor(t))

  p2a <- ggplot(df, aes(x = beta_mid, y = mod_cust_mean, color = t_lab, fill = t_lab)) +
    geom_ribbon(aes(ymin = mod_cust_lo, ymax = mod_cust_hi), alpha = 0.16, color = NA) +
    geom_line(linewidth = 1.1) +
    geom_point(
      data        = peaks,
      mapping     = aes(x = beta_star_mod, y = peak_mod_cust, color = t_lab),
      inherit.aes = FALSE,
      size        = 3.5,
      shape       = 18
    ) +
    scale_color_manual(values = period_colors, name = "Period") +
    scale_fill_manual(values = period_colors, guide = "none") +
    labs(
      title    = "Panel A: Customer-Block Modularity (Unweighted Survivors)",
      subtitle = "Diamonds mark empirical peak beta* per recorded period",
      x        = expression("Customer focus (" * beta * ")"),
      y        = "Customer-Block Modularity (M)"
    ) +
    theme_icc()

  p2b <- ggplot(df, aes(x = beta_mid, y = mod_cust_sw_mean, color = t_lab, fill = t_lab)) +
    geom_ribbon(aes(ymin = mod_cust_sw_lo, ymax = mod_cust_sw_hi), alpha = 0.16, color = NA) +
    geom_line(linewidth = 1.1) +
    geom_point(
      data        = peaks,
      mapping     = aes(x = beta_star_mod_sw, y = peak_mod_cust_sw, color = t_lab),
      inherit.aes = FALSE,
      size        = 3.5,
      shape       = 18
    ) +
    scale_color_manual(values = period_colors, name = "Period") +
    scale_fill_manual(values = period_colors, guide = "none") +
    labs(
      title    = "Panel B: Customer-Block Modularity (Sales-Weighted Check)",
      subtitle = "Weighted by firm customer sales S_{j,t} to guard against weak-survivor bias",
      x        = expression("Customer focus (" * beta * ")"),
      y        = "Sales-Weighted Modularity (M)"
    ) +
    theme_icc()

  (p2a / p2b) +
    patchwork::plot_layout(guides = "collect") +
    patchwork::plot_annotation(
      title = "Figure 2. Product Modularity & Shifting Peak Across Time (Batch A)"
    ) &
    theme(legend.position = "bottom")
}

#' Plot Figure 3: Mechanism 4-panel patchwork in Batch A
#'
#' Displays accumulated cash, component count `N`, uncensored Gear 2 tries per
#' architectural success, and customer features touched by newly added
#' components across `beta` and `t in {15, 30, 60, 120}`.
#'
#' @param batch_a_sum List returned by `summarize_batch_a()`.
#' @return A `patchwork` 2x2 composite ggplot object.
plot_fig3 <- function(batch_a_sum) {
  df <- batch_a_sum$binned |>
    dplyr::mutate(t_lab = .as_period_factor(t))

  make_panel <- function(y_col, lo_col, hi_col, title_txt, y_lab) {
    ggplot(df, aes(x = beta_mid, y = .data[[y_col]], color = t_lab, fill = t_lab)) +
      geom_ribbon(aes(ymin = .data[[lo_col]], ymax = .data[[hi_col]]), alpha = 0.15, color = NA, na.rm = TRUE) +
      geom_line(linewidth = 1.0, na.rm = TRUE) +
      scale_color_manual(values = period_colors, name = "Period") +
      scale_fill_manual(values = period_colors, guide = "none") +
      labs(
        title = title_txt,
        x     = expression("Customer focus (" * beta * ")"),
        y     = y_lab
      ) +
      theme_icc()
  }

  p_cash  <- make_panel("cash_mean", "cash_lo", "cash_hi",
                        "A. Accumulated Cash", "Mean Cash per Survivor")
  p_comp  <- make_panel("components_mean", "components_lo", "components_hi",
                        "B. Product Components (N)", "Mean Components")
  p_tries <- make_panel("tries_uncensored_mean", "tries_uncensored_lo", "tries_uncensored_hi",
                        "C. Tries per Gear 2 Success (Uncensored)", "Mean Tries")
  p_pleio <- make_panel("new_pleio_cust_mean", "new_pleio_cust_lo", "new_pleio_cust_hi",
                        "D. Customer Features Touched (New Component)", "Mean Customer Pleiotropy")

  ((p_cash + p_comp) / (p_tries + p_pleio)) +
    patchwork::plot_layout(guides = "collect") +
    patchwork::plot_annotation(
      title = "Figure 3. Mechanisms Driving the Modularity Peak (Batch A)"
    ) &
    theme(legend.position = "bottom")
}

# ==============================================================================
# PART II: INVESTORS (BATCHES B, C, D — FIGURES 4 THROUGH 10)
# ==============================================================================

#' Plot Figure 4: Two tastes side by side across bands of p (Batch C)
#'
#' Plots `n_firms` (top) and `mod_whole` (bottom) against `beta` (left) and
#' `alpha` (right) with one curve + 95% CI ribbon per band of investor payment `p`.
#'
#' @param two_tastes_sum Tibble returned by `summarize_two_tastes()`.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @return A `patchwork` composite ggplot object (`p4a / p4b`).
plot_fig4 <- function(two_tastes_sum, focal_t = 120L) {
  df <- two_tastes_sum |>
    dplyr::filter(t == as.integer(focal_t))

  n_bands <- length(levels(df$p_band))
  cols <- grDevices::colorRampPalette(p_band_palette)(n_bands)
  names(cols) <- levels(df$p_band)

  p4a <- ggplot(df, aes(x = taste_mid, y = n_firms_mean, color = p_band, fill = p_band)) +
    geom_ribbon(aes(ymin = n_firms_lo, ymax = n_firms_hi), alpha = 0.14, color = NA) +
    geom_line(linewidth = 1.0) +
    facet_wrap(~taste_type) +
    scale_color_manual(values = cols, name = "Investor payment (p) band") +
    scale_fill_manual(values = cols, guide = "none") +
    labs(
      title = paste0("Panel A: Surviving Firms (t = ", focal_t, ")"),
      x     = "Taste focus parameter",
      y     = "Average Surviving Firms"
    ) +
    theme_icc()

  p4b <- ggplot(df, aes(x = taste_mid, y = mod_whole_mean, color = p_band, fill = p_band)) +
    geom_ribbon(aes(ymin = mod_whole_lo, ymax = mod_whole_hi), alpha = 0.14, color = NA) +
    geom_line(linewidth = 1.0) +
    facet_wrap(~taste_type) +
    scale_color_manual(values = cols, name = "Investor payment (p) band") +
    scale_fill_manual(values = cols, guide = "none") +
    labs(
      title = paste0("Panel B: Whole-Product Modularity (t = ", focal_t, ")"),
      x     = "Taste focus parameter",
      y     = "Whole-Product Modularity (M)"
    ) +
    theme_icc()

  (p4a / p4b) +
    patchwork::plot_layout(guides = "collect") +
    patchwork::plot_annotation(
      title = "Figure 4. Two Tastes Side by Side Across Investor Payment Bands (Batch C)"
    ) &
    theme(legend.position = "bottom")
}

#' Plot Figure 5: The Contest — Strength_beta(p) vs Strength_alpha(p) (Batch C)
#'
#' Main figure of the study: plots bias-corrected `Strength_beta(p)` and
#' `Strength_alpha(p)` with 95% bootstrap CI ribbons against `p`, with a
#' vertical dashed line at `p = 1` (equal per-agent money), across surviving
#' firms, unweighted whole-product modularity, and sales-weighted whole-product
#' modularity.
#'
#' @param contest_c_sum Tibble returned by `summarize_contest()` for Batch C.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @return A `ggplot` object.
plot_fig5 <- function(contest_c_sum, focal_t = 120L) {
  df <- contest_c_sum |>
    dplyr::filter(t == as.integer(focal_t)) |>
    dplyr::mutate(outcome_lab = .label_contest_outcome(outcome))

  ggplot(df, aes(x = p_mid, y = strength, color = taste, fill = taste)) +
    geom_vline(xintercept = 1.0, linetype = "dashed", color = "grey45") +
    geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.18, color = NA) +
    geom_line(linewidth = 1.15) +
    geom_point(size = 2.0) +
    facet_wrap(~outcome_lab, scales = "free_y") +
    scale_color_manual(values = taste_colors, name = "Taste") +
    scale_fill_manual(values = taste_colors, guide = "none") +
    labs(
      title    = paste0("Figure 5. The Contest: Customer vs. Investor Taste Strength (Batch C, t = ", focal_t, ")"),
      subtitle = "Bias-corrected sd(E[Y | taste, p]) with 95% bootstrap CIs; dashed line marks equal payment (p = 1)",
      x        = "Investor payment per period (p)",
      y        = "Taste Strength"
    ) +
    theme_icc()
}

#' Plot Figure 6: The Map — 2D (beta x alpha) interaction heatmap near p = 1 (Batch C)
#'
#' Displays side-by-side 2D binned heatmaps of `beta` vs `alpha` for worlds with
#' `p` near 1 (`ext_config$map_p_window`), colored by surviving firms (left) and
#' whole-product modularity (right).
#'
#' @param map_2d_sum Tibble returned by `summarize_map_2d()`.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @param map_p_window Numeric length-2 vector showing the `p` slice window.
#' @return A `patchwork` composite ggplot object (`p6a + p6b`).
plot_fig6 <- function(map_2d_sum, focal_t = 120L, map_p_window = c(0.8, 1.2)) {
  df <- map_2d_sum |>
    dplyr::filter(t == as.integer(focal_t))

  p_txt <- sprintf("p in [%.2f, %.2f], t = %d", map_p_window[[1L]], map_p_window[[2L]], as.integer(focal_t))

  p6a <- ggplot(df, aes(x = beta_mid, y = alpha_mid, fill = n_firms_mean)) +
    geom_tile() +
    scale_fill_viridis_c(option = "mako", name = "Firms") +
    coord_fixed() +
    labs(
      title = "Panel A: Surviving Firms",
      x     = expression("Customer focus (" * beta * ")"),
      y     = expression("Investor focus (" * alpha * ")")
    ) +
    theme_icc()

  p6b <- ggplot(df, aes(x = beta_mid, y = alpha_mid, fill = mod_whole_mean)) +
    geom_tile() +
    scale_fill_viridis_c(option = "viridis", name = "Modularity") +
    coord_fixed() +
    labs(
      title = "Panel B: Whole-Product Modularity",
      x     = expression("Customer focus (" * beta * ")"),
      y     = expression("Investor focus (" * alpha * ")")
    ) +
    theme_icc()

  (p6a + p6b) +
    patchwork::plot_annotation(
      title    = "Figure 6. The Map: Joint Effect of Customer and Investor Focus (Batch C)",
      subtitle = paste0("2D binned means for ", p_txt)
    )
}

#' Plot Figure 7: More money or different money? (Batches A, B, C)
#'
#' Compares surviving firms (Panel A) and customer-block modularity (Panel B)
#' against `p` across Batches A (baseline), B (self-funded `1 + p`), and C
#' (investors `p`).
#'
#' @param money_comp_sum Tibble returned by `summarize_money_comparison()`.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @return A `patchwork` composite ggplot object (`p7a / p7b`).
plot_fig7 <- function(money_comp_sum, focal_t = 120L) {
  df <- money_comp_sum |>
    dplyr::filter(t == as.integer(focal_t))

  p7a <- ggplot(df, aes(x = p_mid, y = n_firms_mean, color = batch_label, fill = batch_label)) +
    geom_ribbon(aes(ymin = n_firms_lo, ymax = n_firms_hi), alpha = 0.15, color = NA) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = money_batch_colors, name = "Batch") +
    scale_fill_manual(values = money_batch_colors, guide = "none") +
    labs(
      title = paste0("Panel A: Surviving Firms (t = ", focal_t, ")"),
      x     = "Payment parameter (p)",
      y     = "Average Surviving Firms"
    ) +
    theme_icc()

  p7b <- ggplot(df, aes(x = p_mid, y = mod_cust_mean, color = batch_label, fill = batch_label)) +
    geom_ribbon(aes(ymin = mod_cust_lo, ymax = mod_cust_hi), alpha = 0.15, color = NA) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = money_batch_colors, name = "Batch") +
    scale_fill_manual(values = money_batch_colors, guide = "none") +
    labs(
      title = paste0("Panel B: Customer-Block Modularity (t = ", focal_t, ")"),
      x     = "Payment parameter (p)",
      y     = "Customer-Block Modularity (M)"
    ) +
    theme_icc()

  (p7a / p7b) +
    patchwork::plot_layout(guides = "collect") +
    patchwork::plot_annotation(
      title    = "Figure 7. More Money (B - A) vs. Different Money (C - B)",
      subtitle = "World-level band means with 95% CIs across shared starting worlds"
    ) &
    theme(legend.position = "bottom")
}

#' Plot Figure 8: Can losers be saved? Early-loser fates & early-winner survival
#'
#' Left panel shows stacked bars of period-1 early losers' 3 fates (*Dead*,
#' *Alive without customers*, *Alive with customers*) in Batches A, B, and C.
#' Right panel shows period-1 early winners' survival rate (with 95% CIs).
#'
#' @param early_fates_sum List returned by `summarize_early_fates()`.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @return A `patchwork` composite ggplot object (`p8a + p8b`).
plot_fig8 <- function(early_fates_sum, focal_t = 120L) {
  losers_df <- early_fates_sum$losers |>
    dplyr::filter(t == as.integer(focal_t))

  winners_df <- early_fates_sum$winners |>
    dplyr::filter(t == as.integer(focal_t))

  p8a <- ggplot(losers_df, aes(x = batch_label, y = prop, fill = fate)) +
    geom_col(width = 0.62) +
    scale_fill_manual(values = fate_colors, name = "Fate of Period-1 Losers") +
    scale_y_continuous(labels = function(x) paste0(round(100 * x), "%")) +
    coord_cartesian(ylim = c(0, 1)) +
    labs(
      title = paste0("Panel A: Fate of Period-1 Losers (t = ", focal_t, ")"),
      x     = NULL,
      y     = "Mean Share of Early Losers"
    ) +
    theme_icc() +
    theme(axis.text.x = element_text(angle = 15, hjust = 1))

  p8b <- ggplot(winners_df, aes(x = batch_label, y = surv_mean)) +
    geom_col(fill = "#2c3e50", width = 0.55, alpha = 0.88) +
    geom_errorbar(aes(ymin = surv_lo, ymax = surv_hi), width = 0.18, linewidth = 0.8) +
    scale_y_continuous(labels = function(x) paste0(round(100 * x), "%")) +
    coord_cartesian(ylim = c(0, 1)) +
    labs(
      title = paste0("Panel B: Survival of Period-1 Winners (t = ", focal_t, ")"),
      x     = NULL,
      y     = "Mean Survival Rate (95% CI)"
    ) +
    theme_icc() +
    theme(axis.text.x = element_text(angle = 15, hjust = 1))

  (p8a + p8b) +
    patchwork::plot_annotation(
      title = "Figure 8. Can Early Losers Be Saved—And at What Cost to Early Winners?"
    )
}

#' Plot Figure 9: Does the product split in two? Architectural spillover vs p
#'
#' Plots mean cross-block spillover (other-side features touched by newly added
#' Gear 2 components) vs `p` across recorded periods in Batch C, with a
#' horizontal dashed reference line at `3.5` (pure chance).
#'
#' @param spillover_sum Tibble returned by `summarize_spillover()`.
#' @return A `ggplot` object.
plot_fig9 <- function(spillover_sum) {
  df <- spillover_sum |>
    dplyr::mutate(t_lab = .as_period_factor(t))

  ggplot(df, aes(x = p_mid, y = spillover_mean, color = t_lab, fill = t_lab)) +
    geom_hline(yintercept = 3.5, linetype = "dashed", color = "grey35", linewidth = 0.9) +
    geom_ribbon(aes(ymin = spillover_lo, ymax = spillover_hi), alpha = 0.15, color = NA, na.rm = TRUE) +
    geom_line(linewidth = 1.1, na.rm = TRUE) +
    scale_color_manual(values = period_colors, name = "Period Window Ending") +
    scale_fill_manual(values = period_colors, guide = "none") +
    labs(
      title    = "Figure 9. Does the Product Split in Two? Cross-Block Spillover (Batch C)",
      subtitle = "Other-side features touched per new component (95% CIs); dashed line = 3.5 (pure chance)",
      x        = "Investor payment per period (p)",
      y        = "Mean Cross-Block Spillover"
    ) +
    theme_icc()
}

#' Plot Figure 10: Patience — Contest plot comparing Batch C (3-period) vs Batch D (1-period)
#'
#' Compares `Strength_beta(p)` and `Strength_alpha(p)` side-by-side between
#' patient investors (Batch C, 3-period commitment) and impatient investors
#' (Batch D, 1-period commitment).
#'
#' @param contest_c_sum Tibble returned by `summarize_contest()` for Batch C.
#' @param contest_d_sum Tibble returned by `summarize_contest()` for Batch D.
#' @param focal_t Integer snapshot period to plot (default `120L`).
#' @return A `ggplot` object.
plot_fig10 <- function(contest_c_sum, contest_d_sum, focal_t = 120L) {
  df <- dplyr::bind_rows(contest_c_sum, contest_d_sum) |>
    dplyr::filter(t == as.integer(focal_t)) |>
    dplyr::mutate(
      outcome_lab = .label_contest_outcome(outcome),
      batch_lab   = factor(
        batch,
        levels = c(
          "C. Investors (3-period commitment)",
          "D. Impatient investors (1-period)"
        )
      )
    )

  ggplot(df, aes(x = p_mid, y = strength, color = taste, fill = taste)) +
    geom_vline(xintercept = 1.0, linetype = "dashed", color = "grey45") +
    geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.18, color = NA) +
    geom_line(linewidth = 1.1) +
    geom_point(size = 1.8) +
    facet_grid(outcome_lab ~ batch_lab, scales = "free_y") +
    scale_color_manual(values = taste_colors, name = "Taste") +
    scale_fill_manual(values = taste_colors, guide = "none") +
    labs(
      title    = paste0("Figure 10. Patience: Taste-Strength Contest in Batch C vs. Batch D (t = ", focal_t, ")"),
      subtitle = "Bias-corrected sd(E[Y | taste, p]) with 95% bootstrap CIs; dashed line marks p = 1",
      x        = "Investor payment per period (p)",
      y        = "Taste Strength"
    ) +
    theme_icc()
}
