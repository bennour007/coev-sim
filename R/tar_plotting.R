# ==============================================================================
# R/tar_plotting.R
# Verbatim Publication-Ready Plotting Theme, Palettes, and Figures 3-7
# ==============================================================================
# Purpose:
#   Encapsulates the ggplot2 theme, colorblind-safe palettes, and patchwork
#   figure constructors from `R/co_evolution_replication.R` as pure functions
#   for `{targets}` targets `fig3` through `fig7`.
#
# Correspondence to `R/co_evolution_replication.R`:
#   - `theme_icc()`   <-> lines 28-38  (custom publication-ready ggplot2 theme)
#   - `regime_colors` <-> lines 41-46  (Experiment 1 demand-regime palette)
#   - `sched_colors`  <-> lines 502-506 (Experiment 2 transition-schedule palette)
#   - `plot_fig3()`   <-> lines 363-388 (Figure 3: Surviving firms & modularity)
#   - `plot_fig4()`   <-> lines 390-415 (Figure 4: Resources & component count)
#   - `plot_fig5()`   <-> lines 417-436 (Figure 5: Arch. attempts & pleiotropy)
#   - `plot_fig6()`   <-> lines 478-499 (Figure 6: Baseline 30-60-90 dynamics)
#   - `plot_fig7()`   <-> lines 501-526 (Figure 7: Cross-schedule comparison)
#
# Note:
#   Requires `tidyverse` (specifically `ggplot2` and `dplyr`) and `patchwork`
#   (for the `/` vertical panel-stacking operator) to be attached, which is
#   configured in `_targets.R` via `tar_option_set(packages = ...)`.
# ==============================================================================

# Custom publication-ready ggplot2 theme
# Verbatim translation of `R/co_evolution_replication.R` lines 28-38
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

# Clean colorblind-safe palette for Experiment 1 demand regimes
# Verbatim translation of `R/co_evolution_replication.R` lines 41-46
regime_colors <- c(
  "1/F (Diffuse)"     = "#1b9e77",
  "0.5 (Moderate)"    = "#7570b3",
  "0.7 (High)"        = "#d95f02",
  "1.0 (Polarized)"   = "#e7298a"
)

# Clean colorblind-safe palette for Experiment 2 transition schedules
# Verbatim translation of `R/co_evolution_replication.R` lines 502-506
sched_colors <- c(
  "Baseline (30-60-90)" = "#2c3e50",
  "Early (15-60-105)"   = "#1b9e77",
  "Late (45-60-75)"     = "#d95f02"
)

# ==============================================================================
# EXPERIMENT 1 FIGURES (FIGURES 3, 4, 5)
# ==============================================================================

#' Plot Figure 3: Surviving firms and product modularity under constant demand
#'
#' Verbatim translation of `# ---- fig3 ----` in `R/co_evolution_replication.R`
#' lines 363-388.
#'
#' @param exp1_sum Summarized Experiment 1 tibble from `summarize_exp1()`.
#' @return A `patchwork` composite ggplot object (`p3a / p3b`).
plot_fig3 <- function(exp1_sum) {
  # Panel A: Surviving firms over time across constant beta_mode regimes (lines 364-371)
  p3a <- ggplot(exp1_sum, aes(x = t, y = n_firms, color = regime)) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
    labs(
      title = "Panel A: Surviving Firms (Constant Preferences)",
      x = "Time (t)", y = "Average Number of Firms"
    ) +
    theme_icc()

  # Panel B: Cross-regime modularity snapshots at t = 5, 15, 30 (lines 373-386)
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

  # Stack Panel A above Panel B via patchwork (line 388)
  p3a / p3b
}

#' Plot Figure 4: Accumulated resources and product component count
#'
#' Verbatim translation of `# ---- fig4 ----` in `R/co_evolution_replication.R`
#' lines 390-415.
#'
#' @param exp1_sum Summarized Experiment 1 tibble from `summarize_exp1()`.
#' @return A `patchwork` composite ggplot object (`p4a / p4b`).
plot_fig4 <- function(exp1_sum) {
  # Panel A: Average accumulated resources per surviving firm (lines 391-398)
  p4a <- ggplot(exp1_sum, aes(x = t, y = resources, color = regime)) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
    labs(
      title = "Panel A: Accumulated Resources per Surviving Firm",
      x = "Time (t)", y = "Average Resources"
    ) +
    theme_icc()

  # Panel B: Average component count N at t = 5, 15, 30 (lines 400-413)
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

  # Stack Panel A above Panel B via patchwork (line 415)
  p4a / p4b
}

#' Plot Figure 5: Architectural innovation attempts and newly added pleiotropy
#'
#' Verbatim translation of `# ---- fig5 ----` in `R/co_evolution_replication.R`
#' lines 417-436.
#'
#' @param exp1_sum Summarized Experiment 1 tibble from `summarize_exp1()`.
#' @return A `patchwork` composite ggplot object (`p5a / p5b`).
plot_fig5 <- function(exp1_sum) {
  # Panel A: Mean attempts before architectural innovation success (lines 418-425)
  # `na.rm = TRUE` omits periods with no architectural innovation successes
  p5a <- ggplot(exp1_sum, aes(x = t, y = attempts, color = regime)) +
    geom_line(linewidth = 1.0, na.rm = TRUE) +
    scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
    labs(
      title = "Panel A: Attempts Before Architectural Innovation Success",
      x = "Time (t)", y = "Mean Attempts"
    ) +
    theme_icc()

  # Panel B: Mean pleiotropy of newly added components (lines 427-434)
  p5b <- ggplot(exp1_sum, aes(x = t, y = new_pleio, color = regime)) +
    geom_line(linewidth = 1.0, na.rm = TRUE) +
    scale_color_manual(values = regime_colors, name = expression(beta^{mode})) +
    labs(
      title = "Panel B: Pleiotropy of Newly Added Component",
      x = "Time (t)", y = "Mean Pleiotropy (P)"
    ) +
    theme_icc()

  # Stack Panel A above Panel B via patchwork (line 436)
  p5a / p5b
}

# ==============================================================================
# EXPERIMENT 2 FIGURES (FIGURES 6, 7)
# ==============================================================================

#' Plot Figure 6: Industry shakeout and leader share under baseline evolution
#'
#' Verbatim translation of `# ---- fig6 ----` in `R/co_evolution_replication.R`
#' lines 478-499.
#'
#' @param exp2_sum Summarized Experiment 2 tibble from `summarize_exp2()`.
#' @return A `patchwork` composite ggplot object (`p6a / p6b`).
plot_fig6 <- function(exp2_sum) {
  # Filter to the Baseline (30-60-90) transition schedule (line 479)
  base_df <- exp2_sum %>% filter(schedule == "Baseline (30-60-90)")

  # Panel A: Surviving firms with dashed vertical lines at demand transitions (lines 481-488)
  p6a <- ggplot(base_df, aes(x = t, y = n_firms)) +
    geom_vline(xintercept = c(30, 60, 90), linetype = "dashed", color = "grey55") +
    geom_line(color = "#2c3e50", linewidth = 1.1) +
    labs(
      title = "Panel A: Surviving Firms Under Evolving Preferences (30-60-90)",
      x = "Time (t)", y = "Average Number of Firms"
    ) +
    theme_icc()

  # Panel B: Market leader share (%) with dashed transition markers (lines 490-497)
  p6b <- ggplot(base_df, aes(x = t, y = leader_share)) +
    geom_vline(xintercept = c(30, 60, 90), linetype = "dashed", color = "grey55") +
    geom_line(color = "#e7298a", linewidth = 1.1) +
    labs(
      title = "Panel B: Market Leader Share (%)",
      x = "Time (t)", y = "Leader Market Share (%)"
    ) +
    theme_icc()

  # Stack Panel A above Panel B via patchwork (line 499)
  p6a / p6b
}

#' Plot Figure 7: Surviving firms and modularity across transition schedules
#'
#' Verbatim translation of `# ---- fig7 ----` in `R/co_evolution_replication.R`
#' lines 501-526.
#'
#' @param exp2_sum Summarized Experiment 2 tibble from `summarize_exp2()`.
#' @return A `patchwork` composite ggplot object (`p7a / p7b`).
plot_fig7 <- function(exp2_sum) {
  # Panel A: Surviving firms across Baseline, Early, and Late schedules (lines 508-515)
  p7a <- ggplot(exp2_sum, aes(x = t, y = n_firms, color = schedule)) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = sched_colors, name = "Transition Schedule") +
    labs(
      title = "Panel A: Surviving Firms Across Transition Schedules",
      x = "Time (t)", y = "Average Number of Firms"
    ) +
    theme_icc()

  # Panel B: Product modularity index (M) across transition schedules (lines 517-524)
  p7b <- ggplot(exp2_sum, aes(x = t, y = modularity, color = schedule)) +
    geom_line(linewidth = 1.1) +
    scale_color_manual(values = sched_colors, name = "Transition Schedule") +
    labs(
      title = "Panel B: Degree of Product Modularity Across Transition Schedules",
      x = "Time (t)", y = "Modularity Index (M)"
    ) +
    theme_icc()

  # Stack Panel A above Panel B via patchwork (line 526)
  p7a / p7b
}
