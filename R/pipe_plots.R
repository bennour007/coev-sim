# ==============================================================================
# R/pipe_plots.R
# Report Figures (ggplot2). Inputs are aggregated pipeline tables only.
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.

INK        <- "#191919"
INK_SOFT   <- "#666666"
SWITCH_COL <- c(S1 = "#257de0", S2 = "#f47230", S3 = "#00b894")
SWITCH_LAB <- c(S1 = "S1 choice noise", S2 = "S2 search debt", S3 = "S3 co-option")
SWITCH_OF  <- c(`100` = "S1", `010` = "S2", `001` = "S3")

REGIME_LAB <- c(`1/F` = "1/F (flat)", `0.5` = "0.5", `0.7` = "0.7", `1.0` = "1.0 (polarised)",
                mixed = "mixed")
REGIME_COL <- c(`1/F` = "#84b9f3", `0.5` = "#519ced", `0.7` = "#2370cd", `1.0` = "#0e3d7e",
                mixed = "#f47230")
SCENARIO_ORDER <- c("1/F", "0.5", "0.7", "1.0", "mixed", "30-60-90", "15-60-105", "45-60-75")

METRIC_LAB <- c(
  n_firms_T            = "Firms at T",
  modularity_T         = "Modularity at T",
  leader_share_T       = "Leader share at T (%)",
  killed_superior_rate = "Killed-superior rate",
  best_ever_killed     = "Best-ever killed rate",
  mean_active_gap      = "Active gap (mean over t)",
  final_active_gap     = "Active gap at T",
  mean_hist_regret     = "Historical regret (mean over t)",
  final_hist_regret    = "Historical regret at T",
  renewal_rate         = "Incumbent renewal rate",
  add_accepted         = "Accepted additions",
  n_firms              = "Firms",
  modularity           = "Modularity",
  leader_share         = "Leader share (%)",
  active_gap           = "Active gap",
  hist_regret          = "Historical regret",
  leader_entropy_norm  = "Leader entropy (0-1)",
  mean_survivor_jaccard = "Survivor overlap (Jaccard)"
)

metric_factor   <- function(x, keep) factor(x, levels = keep, labels = METRIC_LAB[keep])
scenario_factor <- function(x) factor(x, levels = SCENARIO_ORDER)
regime_factor   <- function(x) factor(x, levels = names(REGIME_LAB), labels = REGIME_LAB)

theme_report <- function() {
  theme_minimal(base_size = 12) +
    theme(
      text               = element_text(colour = INK),
      axis.text          = element_text(colour = INK_SOFT),
      axis.title         = element_text(colour = INK_SOFT),
      strip.text         = element_text(colour = INK, face = "bold", hjust = 0),
      panel.grid.minor   = element_blank(),
      panel.grid.major   = element_line(colour = "#ececec", linewidth = 0.3),
      panel.spacing      = unit(1.1, "lines"),
      legend.position    = "top",
      legend.justification = "left",
      legend.title       = element_blank(),
      plot.background    = element_rect(fill = "white", colour = NA)
    )
}

scale_switch <- function() {
  scale_colour_manual(values = SWITCH_COL, labels = SWITCH_LAB, aesthetics = c("colour", "fill"))
}

#' S0 time paths by demand regime
plot_regime_paths <- function(period_means) {
  keep <- c("n_firms", "leader_share", "modularity")
  d <- period_means |>
    filter(variant == "000", scenario %in% names(REGIME_LAB), metric %in% keep) |>
    mutate(metric = metric_factor(metric, keep), regime = factor(scenario, names(REGIME_LAB)))
  ggplot(d, aes(t, mean, colour = regime)) +
    geom_line(linewidth = 0.8) +
    facet_wrap(~metric, scales = "free_y") +
    scale_colour_manual(values = REGIME_COL, labels = REGIME_LAB) +
    scale_y_continuous(limits = c(0, NA)) +
    labs(x = "Period t", y = "Mean over worlds") +
    theme_report()
}

#' Cell means of S0 by scenario, one panel per metric
plot_s0_audit <- function(cell_means, scenarios) {
  keep <- c("killed_superior_rate", "best_ever_killed", "mean_active_gap", "final_hist_regret")
  d <- cell_means |>
    filter(variant == "000", scenario %in% scenarios, metric %in% keep) |>
    mutate(metric = metric_factor(metric, keep), scenario = fct_rev(scenario_factor(scenario)))
  ggplot(d, aes(mean, scenario)) +
    geom_linerange(aes(xmin = lo, xmax = hi), colour = SWITCH_COL[["S1"]], linewidth = 0.8) +
    geom_point(size = 2.6, colour = SWITCH_COL[["S1"]]) +
    facet_wrap(~metric, scales = "free_x", nrow = 1) +
    scale_x_continuous(limits = c(0, NA), breaks = scales::breaks_extended(3)) +
    labs(x = "Mean and 95% CI", y = NULL) +
    theme_report()
}

#' S0 time paths in Exp 2, one column per schedule
plot_exp2_paths <- function(period_means, shifts) {
  keep <- c("n_firms", "leader_share", "modularity")
  d <- period_means |>
    filter(variant == "000", scenario %in% shifts$scenario, metric %in% keep) |>
    mutate(metric = metric_factor(metric, keep), scenario = scenario_factor(scenario))
  ggplot(d, aes(t, mean)) +
    geom_vline(data = shifts, aes(xintercept = shift), colour = "#bdbdbd", linewidth = 0.4) +
    geom_line(linewidth = 0.8, colour = SWITCH_COL[["S1"]]) +
    facet_grid(metric ~ scenario, scales = "free_y") +
    labs(x = "Period t (grey lines: demand shifts)", y = "Mean over worlds") +
    theme_report()
}

#' Paired differences of the three single-switch cells against S0
plot_switch_diffs <- function(cell_diffs, scenarios, keep) {
  d <- cell_diffs |>
    filter(variant %in% names(SWITCH_OF), scenario %in% scenarios, metric %in% keep) |>
    mutate(switch   = SWITCH_OF[variant],
           metric   = metric_factor(metric, keep),
           scenario = fct_rev(scenario_factor(scenario)))
  dodge <- position_dodge(width = 0.6, reverse = TRUE)
  ggplot(d, aes(mean, scenario, colour = switch)) +
    geom_vline(xintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_linerange(aes(xmin = lo, xmax = hi), position = dodge, linewidth = 0.8) +
    geom_point(position = dodge, size = 2.2) +
    facet_wrap(~metric, scales = "free_x", nrow = 1) +
    scale_switch() +
    scale_x_continuous(breaks = scales::breaks_extended(3)) +
    labs(x = "Paired difference from S0 (95% CI)", y = NULL) +
    theme_report()
}

#' Paired differences over time in Exp 2
plot_period_diffs <- function(period_diffs, shifts, keep) {
  d <- period_diffs |>
    filter(variant %in% names(SWITCH_OF), scenario %in% shifts$scenario, metric %in% keep) |>
    mutate(switch = SWITCH_OF[variant], metric = metric_factor(metric, keep),
           scenario = scenario_factor(scenario))
  ggplot(d, aes(t, mean, colour = switch, fill = switch)) +
    geom_vline(data = shifts, aes(xintercept = shift), colour = "#bdbdbd", linewidth = 0.4) +
    geom_hline(yintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.15, colour = NA) +
    geom_line(linewidth = 0.7) +
    facet_grid(metric ~ scenario, scales = "free_y") +
    scale_switch() +
    labs(x = "Period t (grey lines: demand shifts)", y = "Paired difference from S0") +
    theme_report()
}

#' Dose-response of one switch at a time
plot_dose <- function(doses, keep) {
  d <- doses |>
    filter(metric %in% keep) |>
    mutate(metric = metric_factor(metric, keep), scenario = scenario_factor(scenario))
  ggplot(d, aes(dose, mean, colour = switch, group = switch)) +
    geom_hline(yintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_line(linewidth = 0.6) +
    geom_linerange(aes(ymin = lo, ymax = hi), linewidth = 0.7) +
    geom_point(size = 2) +
    facet_grid(metric ~ scenario, scales = "free_y",
               labeller = labeller(metric = label_wrap_gen(12))) +
    scale_switch() +
    scale_x_continuous(breaks = scales::breaks_extended(3)) +
    labs(x = unique(d$dose_label), y = "Paired difference from S0 (95% CI)") +
    theme_report() +
    theme(legend.position = "none")
}

#' Co-option share of paid tries over time
plot_coopt_share <- function(coopt_share, shifts) {
  ggplot(mutate(coopt_share, scenario = scenario_factor(scenario)), aes(t, share)) +
    geom_vline(data = shifts, aes(xintercept = shift), colour = "#bdbdbd", linewidth = 0.4) +
    geom_line(linewidth = 0.8, colour = SWITCH_COL[["S3"]]) +
    facet_wrap(~scenario) +
    scale_y_continuous(labels = scales::percent, limits = c(0, NA)) +
    labs(x = "Period t (grey lines: demand shifts)", y = "Co-option share of paid tries") +
    theme_report()
}

#' Mean propensity of surviving firms: redraw vs inherit
plot_propensity <- function(d7_period, shifts) {
  d <- d7_period |>
    filter(metric == "mean_p_c") |>
    mutate(rule     = if_else(variant == "001", "Redraw", "Inherit"),
           scenario = scenario_factor(scenario))
  ggplot(d, aes(t, mean, colour = rule, fill = rule)) +
    geom_vline(data = shifts, aes(xintercept = shift), colour = "#bdbdbd", linewidth = 0.4) +
    geom_hline(yintercept = 0.5, colour = INK_SOFT, linewidth = 0.4, linetype = "dashed") +
    geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.15, colour = NA) +
    geom_line(linewidth = 0.8) +
    facet_wrap(~scenario) +
    scale_colour_manual(values = c(Redraw = "#257de0", Inherit = "#f47230"),
                        aesthetics = c("colour", "fill")) +
    labs(x = "Period t (dashed: 0.5, the mean of a uniform draw)",
         y = "Mean propensity of surviving firms") +
    theme_report()
}

#' Forest plot of main effects and interactions
plot_contrasts <- function(contrasts, scenarios, keep) {
  effects <- c("S1", "S2", "S3", "S1:S2", "S1:S3", "S2:S3", "S1:S2:S3")
  d <- contrasts |>
    filter(scenario %in% scenarios, metric %in% keep) |>
    mutate(effect   = factor(effect, rev(effects)),
           clear    = if_else(lo > 0 | hi < 0, "CI excludes 0", "CI includes 0"),
           metric   = metric_factor(metric, keep),
           scenario = scenario_factor(scenario))
  ggplot(d, aes(mean, effect, colour = clear)) +
    geom_vline(xintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_linerange(aes(xmin = lo, xmax = hi), linewidth = 0.7) +
    geom_point(aes(shape = clear), size = 2, fill = "white") +
    facet_grid(scenario ~ metric, scales = "free_x") +
    scale_colour_manual(values = c(`CI excludes 0` = "#257de0", `CI includes 0` = "#9c9c9c")) +
    scale_shape_manual(values = c(`CI excludes 0` = 16, `CI includes 0` = 21)) +
    scale_x_continuous(breaks = scales::breaks_extended(3)) +
    labs(x = "Effect (95% CI)", y = NULL) +
    theme_report()
}

#' Efficiency-modularity map of the eight cells
plot_frontier <- function(cell_means, scenarios) {
  d <- cell_means |>
    filter(scenario %in% scenarios, metric %in% c("modularity_T", "final_hist_regret")) |>
    select(scenario, variant, metric, mean, lo, hi) |>
    pivot_wider(names_from = metric, values_from = c(mean, lo, hi)) |>
    mutate(scenario = scenario_factor(scenario),
           noise    = if_else(str_starts(variant, "1"), "S1 on", "S1 off"))
  ggplot(d, aes(mean_modularity_T, mean_final_hist_regret, colour = noise)) +
    geom_linerange(aes(ymin = lo_final_hist_regret, ymax = hi_final_hist_regret), alpha = 0.35) +
    geom_linerange(aes(xmin = lo_modularity_T, xmax = hi_modularity_T), alpha = 0.35) +
    geom_point(size = 2.6) +
    ggrepel::geom_text_repel(aes(label = variant), colour = INK, size = 3.1, seed = 1,
                             show.legend = FALSE, min.segment.length = 0.2) +
    facet_wrap(~scenario, scales = "free") +
    scale_y_reverse() +
    scale_x_continuous(breaks = scales::breaks_extended(3)) +
    scale_colour_manual(values = c(`S1 off` = "#257de0", `S1 on` = "#f47230")) +
    labs(x = "Modularity at T", y = "Historical regret at T (axis reversed: up is better)") +
    theme_report()
}

#' M-3 fixed-I diagnostics by regime
plot_m3 <- function(m3_summary) {
  keep <- c("leader_entropy_norm", "mean_survivor_jaccard")
  d <- m3_summary |>
    filter(metric %in% keep) |>
    mutate(metric   = metric_factor(metric, keep),
           scenario = fct_rev(scenario_factor(scenario)),
           cell     = factor(recode(variant, `000` = "S0", `100` = "S1", `010` = "S2", `001` = "S3"),
                             c("S0", "S1", "S2", "S3")))
  dodge <- position_dodge(width = 0.65, reverse = TRUE)
  ggplot(d, aes(mean, scenario, colour = cell)) +
    geom_linerange(aes(xmin = lo, xmax = hi), position = dodge, linewidth = 0.8) +
    geom_point(position = dodge, size = 2.2) +
    facet_wrap(~metric, scales = "free_x") +
    scale_colour_manual(values = c(S0 = "#666666", SWITCH_COL)) +
    labs(x = "Mean over worlds (95% CI)", y = NULL) +
    theme_report()
}

#' One firm's resources under the search-debt rule
#'
#' Each period shows resources after sales (open point) and after search
#' (filled point). Drops below zero are tries on credit; the dashed line is -D.
plot_debt_example <- function(ex) {
  d <- ex |>
    dplyr::select(t, after_sales = resources_before, after_search = resources_after, paid_tries) |>
    tidyr::pivot_longer(c(after_sales, after_search), names_to = "step", values_to = "R") |>
    dplyr::mutate(x = t + dplyr::if_else(step == "after_sales", -0.2, 0.2)) |>
    dplyr::arrange(x)
  floor_d <- -ex$debt_limit[1]
  ggplot(d, aes(x, R)) +
    geom_hline(yintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_hline(yintercept = floor_d, colour = SWITCH_COL[["S2"]], linetype = "dashed", linewidth = 0.6) +
    annotate("text", x = min(d$x), y = floor_d, label = str_glue("floor \u2212D = {floor_d}"),
             hjust = 0, vjust = 1.5, size = 3.2, colour = INK_SOFT) +
    geom_step(colour = INK_SOFT, linewidth = 0.5) +
    geom_point(aes(shape = step, fill = step), size = 2.6, colour = SWITCH_COL[["S2"]], stroke = 0.9) +
    scale_shape_manual(values = c(after_sales = 21, after_search = 21),
                       labels = c(after_sales = "After sales", after_search = "After search")) +
    scale_fill_manual(values = c(after_sales = "white", after_search = SWITCH_COL[["S2"]]),
                      labels = c(after_sales = "After sales", after_search = "After search")) +
    scale_x_continuous(breaks = scales::breaks_pretty()) +
    labs(x = "Period", y = "Resources R") +
    theme_report()
}
