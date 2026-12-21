# ==============================================================================
# R/next_plots.R
# Figures for next_steps.qmd. Inputs are aggregated pipeline tables only.
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Needs R/pipe_plots.R for the theme and colours.

CONTEXT_GREY <- "#9c9c9c"
BETA_LAB     <- c(`1.0` = "1.0\n(polarised)", `0.7` = "0.7", `0.5` = "0.5", `1/F` = "1/F\n(flat)",
                  mixed = "mixed")

#' Where noise lowers historical regret: phase ends of Exp 2 and constant demand
plot_where_noise_helps <- function(phase_effects, slow_exit_test) {
  shifting <- phase_effects |>
    filter(variant == "100", metric == "hist_regret") |>
    mutate(beta = c("1.0", "0.7", "0.5", "1/F")[phase],
           source = "Shifting demand: last period of each phase")
  constant <- slow_exit_test |>
    filter(setting == "entry", effect == "noise", metric == "final_hist_regret") |>
    mutate(beta = scenario, source = "Constant demand with entry: period 120")
  d <- bind_rows(shifting, constant) |>
    mutate(beta = factor(beta, names(BETA_LAB), BETA_LAB),
           source = fct_rev(factor(source)),
           across(c(mean, lo, hi), \(x) -x))
  ggplot(d, aes(beta, mean, colour = source, shape = source)) +
    geom_hline(yintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_linerange(aes(ymin = hi, ymax = lo), position = position_dodge(0.55), linewidth = 0.8) +
    geom_point(position = position_dodge(0.55), size = 2.8) +
    scale_colour_manual(values = c(SWITCH_COL[["S1"]], SWITCH_COL[["S2"]])) +
    scale_shape_manual(values = c(16, 17)) +
    labs(x = "Demand focus when measured", y = "Fall in historical regret\ndue to noise (95% CI)") +
    theme_report()
}

#' Leader-quality gain from noise, from slower exit, and from both
plot_noise_vs_patience <- function(slow_exit_test) {
  keep_rows <- tribble(
    ~setting, ~scenario,   ~label,
    "exp1",   "1/F",       "Exp 1, flat",
    "exp1",   "0.5",       "Exp 1, 0.5",
    "exp1",   "1.0",       "Exp 1, polarised",
    "exp2",   "30-60-90",  "Exp 2, 30-60-90",
    "exp2",   "15-60-105", "Exp 2, 15-60-105",
    "exp2",   "45-60-75",  "Exp 2, 45-60-75",
    "entry",  "1/F",       "Entry, constant flat",
    "entry",  "1.0",       "Entry, constant polarised"
  )
  eff_lab <- c(noise = "Noise", kept = "Exit after 10 periods, no noise", both = "Both")
  d <- slow_exit_test |>
    filter(metric == "leader_quality_T", effect %in% names(eff_lab)) |>
    inner_join(keep_rows, by = c("setting", "scenario")) |>
    mutate(label = factor(label, rev(keep_rows$label)),
           effect = factor(effect, names(eff_lab), eff_lab))
  ggplot(d, aes(mean, label, colour = effect, shape = effect)) +
    geom_vline(xintercept = 0, colour = INK_SOFT, linewidth = 0.4) +
    geom_linerange(aes(xmin = lo, xmax = hi), position = position_dodge(0.6), linewidth = 0.8) +
    geom_point(position = position_dodge(0.6), size = 2.6) +
    scale_colour_manual(values = c(SWITCH_COL[["S1"]], SWITCH_COL[["S2"]], INK)) +
    scale_shape_manual(values = c(16, 17, 18)) +
    guides(colour = guide_legend(reverse = FALSE), shape = guide_legend(reverse = FALSE)) +
    labs(x = "Gain in leader quality at T against S0 (95% CI)", y = NULL) +
    theme_report()
}

#' Killed-superior rate in S0 against the rate if exits were random
plot_benchmark <- function(bench_summary) {
  d <- bench_summary |>
    filter(variant == "000", metric %in% c("observed", "random")) |>
    mutate(scenario = fct_rev(scenario_factor(scenario)),
           metric = factor(metric, c("observed", "random"),
                           c("Observed", "If exits were random among eligible firms")))
  ggplot(d, aes(mean, scenario)) +
    geom_line(aes(group = scenario), colour = "#d9d9d9", linewidth = 2) +
    geom_linerange(aes(xmin = lo, xmax = hi, colour = metric), linewidth = 0.8) +
    geom_point(aes(colour = metric, shape = metric), size = 3, fill = "white", stroke = 1.2) +
    scale_colour_manual(values = c(SWITCH_COL[["S1"]], INK_SOFT)) +
    scale_shape_manual(values = c(16, 21)) +
    scale_x_continuous(limits = c(0.35, 1), labels = scales::label_percent()) +
    labs(x = "Share of exiting firms that were once superior (S0, 95% CI)", y = NULL) +
    theme_report()
}

#' Our S0 levels in Experiment 1 against the published Figure 3
plot_published <- function(cell_means, published) {
  keep <- c("n_firms_T", "modularity_T")
  ours <- cell_means |>
    filter(variant == "000", scenario %in% published$scenario, metric %in% keep) |>
    mutate(source = "This replication (200 worlds, 95% CI)")
  pub <- published |>
    pivot_longer(all_of(keep), names_to = "metric", values_to = "mean") |>
    mutate(source = "Published, read from Figure 3")
  d <- bind_rows(ours, pub) |>
    mutate(metric = metric_factor(metric, keep),
           scenario = factor(scenario, c("1/F", "0.5", "0.7", "1.0"),
                             BETA_LAB[c("1/F", "0.5", "0.7", "1.0")]),
           source = factor(source, c("This replication (200 worlds, 95% CI)",
                                     "Published, read from Figure 3")))
  ggplot(d, aes(scenario, mean, colour = source, shape = source)) +
    geom_linerange(aes(ymin = lo, ymax = hi), linewidth = 0.8, na.rm = TRUE,
                   position = position_dodge(0.4)) +
    geom_point(size = 2.8, stroke = 1.2, fill = "white", position = position_dodge(0.4)) +
    facet_wrap(~metric, scales = "free_y") +
    scale_colour_manual(values = c(SWITCH_COL[["S1"]], INK_SOFT)) +
    scale_shape_manual(values = c(16, 21)) +
    labs(x = "Demand focus (constant, t = 30)", y = NULL) +
    theme_report()
}

#' Leader entropy across replays: hidden starting design redrawn or frozen
plot_replays <- function(m3_frozen, lottery) {
  d <- m3_frozen |>
    filter(metric %in% c("redrawn", "frozen")) |>
    mutate(scenario = fct_rev(factor(scenario, names(BETA_LAB), str_replace(BETA_LAB, "\n", " "))),
           variant = factor(variant, c("000", "100"), c("S0", "S1 choice noise")),
           metric = factor(metric, c("redrawn", "frozen"),
                           c("Hidden starting design redrawn (current)", "Frozen")))
  ggplot(d, aes(mean, scenario)) +
    geom_vline(xintercept = lottery, colour = INK_SOFT, linetype = "dashed", linewidth = 0.4) +
    annotate("text", x = lottery, y = Inf, label = "pure lottery", hjust = 1.05, vjust = 1.3,
             colour = INK_SOFT, size = 3.2) +
    geom_line(aes(group = scenario), colour = "#d9d9d9", linewidth = 2) +
    geom_linerange(aes(xmin = lo, xmax = hi, colour = metric), linewidth = 0.8) +
    geom_point(aes(colour = metric, shape = metric), size = 3, fill = "white", stroke = 1.2) +
    facet_wrap(~variant) +
    scale_colour_manual(values = c(INK_SOFT, SWITCH_COL[["S1"]])) +
    scale_shape_manual(values = c(21, 16)) +
    scale_x_continuous(limits = c(0, 1)) +
    labs(x = "Leader entropy over 10 replays (0 = same leader every time; 40 worlds, 95% CI)",
         y = NULL) +
    theme_report()
}
