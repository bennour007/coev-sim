// =============================================================================
// src/sim_engine.cpp
//
// C++17 Rcpp simulation engine for the Experiment 1 Extension:
//   "Who shapes the product: customers or investors?"
//   (Continuous tastes [NEW 1] & Dual-block investor extension [NEW 2])
//
// Specification:
//   - docs/extension.md
//   - docs/reports/coordinator_plan.md (Sections 3 & 4)
//
// Exports:
//   - generate_worlds_cpp() : generates shared starting worlds (CRN across A/B/C/D)
//   - run_batch_ext_cpp()   : runs Batches A, B, C, or D on shared starting worlds,
//                             returning the locked 30-column DataFrame
//
// RNG Hygiene & Numerical Notes:
//   1. All randomness uses R's single-threaded C RNG API (R::unif_rand(),
//      R::rbinom()), protected automatically by Rcpp's RNGScope in exported
//      wrappers. No <random>, std::mt19937, std::rand(), or OpenMP RNG calls
//      are used, guaranteeing compatibility with R's "L'Ecuyer-CMRG" and
//      {targets} per-branch deterministic seeding.
//   2. Market selection for both customers and investors matches base R's
//      max.col(..., ties.method = "random") relative tolerance of 1e-5 using
//      two-pass reservoir sampling via R::unif_rand().
//   3. Focal-trait tie-breaking uses 1e-12 absolute tolerance with uniform
//      selection among tied maxima.
//   4. Fixed J = F_chars = 7 firms with no firm entry or imitation.
// =============================================================================

// Enable C++17 compilation flags when built via Rcpp::sourceCpp()
// [[Rcpp::plugins(cpp17)]]

#include <Rcpp.h>        // Rcpp types, NA_REAL, NA_INTEGER, R::unif_rand, R::rbinom, checkUserInterrupt
#include <algorithm>     // std::fill, std::max, std::swap
#include <cmath>         // std::abs, std::floor, std::log
#include <cstddef>       // std::size_t
#include <cstdint>       // std::uint8_t
#include <limits>        // std::numeric_limits
#include <string>        // std::string (SSO for <= 15 chars on libstdc++)
#include <unordered_map> // std::unordered_map for O(1) lazy NK lookup tables
#include <utility>       // std::move
#include <vector>        // std::vector

namespace {

// Lazy NK lookup table mapping a feature's polygeny bitstring (e.g. "0101")
// to its performance value u_r in [0, 1].
using LookupTable = std::unordered_map<std::string, double>;

// Single firm state under the dual-block 2 * F_chars (14-feature) architecture.
// Rows 0 .. F_chars - 1 are customer features (w);
// Rows F_chars .. 2 * F_chars - 1 are investor features (v).
struct Firm {
  int N = 1;                              // Component count (starts at 1)
  std::vector<std::uint8_t> x;            // Binary component bitstring in {0, 1}^N
  std::vector<std::vector<int>> poly_idx; // Length 2*F_chars; ascending 0-based component indices per row
  std::vector<int> pleio_cust;            // Length N; count of customer rows (0..F-1) touched by component n
  std::vector<int> pleio_inv;             // Length N; count of investor rows (F..2F-1) touched by component n
  std::vector<LookupTable> tables;        // Length 2*F_chars; independent NK hash maps (no entry/imitation)
  std::vector<double> u;                  // Length 2*F_chars; u[0..F-1] = w, u[F..2F-1] = v
  double cash = 0.0;                      // Continuous R&D budget (must be double because p ~ U(0, 2))
  int no_income_streak = 0;               // Consecutive periods with Y_j <= 1e-12 (exit at >= 3)
  bool alive = true;                      // Survival flag
  std::vector<double> last_omega;         // Length 2*F_chars; revenue-weighted steering vector
  int attempts_cur = 0;                   // Cumulative Gear 2 attempts since last Gear 2 success
  bool is_early_loser = false;            // Set at t = 1: true iff period-1 customer sales S_{j,1} == 0
  int recent_cust_sales[3] = {0, 0, 0};   // Rolling 3-period customer sales ring buffer
};

// Return bundle from innovate_firm_ext() for Gear 2 architectural successes.
struct InnovateExtResult {
  bool arch_success = false;
  double tries_uncensored = NA_REAL;
  double tries_within_period = NA_REAL;
  double new_pleio_cust = NA_REAL;
  double new_pleio_whole = NA_REAL;
  double spillover = NA_REAL;
};

// Raw pointer view into the pre-allocated 30-column DataFrame buffers.
struct ExtOutputBuffers {
  int* world_id;
  int* t;
  double* beta;
  double* alpha;
  double* p;
  double* n_firms;
  int* total_sales;
  int* total_backers;
  double* mod_cust;
  double* mod_inv;
  double* mod_whole;
  double* cash;
  double* components;
  double* mod_cust_sw;
  double* mod_whole_sw;
  double* cash_sw;
  double* components_sw;
  int* n_arch_success;
  double* tries_uncensored;
  double* tries_within_period;
  double* new_pleio_cust;
  double* new_pleio_whole;
  double* spillover;
  int* n_early_losers;
  int* loser_dead;
  int* loser_alive_no_cust;
  int* loser_alive_with_cust;
  int* winner_dead;
  int* winner_alive_no_cust;
  int* winner_alive_with_cust;
};

// Interval-window accumulator for Gear 2 architectural innovation events in (t_prev, t].
struct WindowAccum {
  int n_arch = 0;
  double sum_tries_uncensored = 0.0;
  double sum_tries_within_period = 0.0;
  double sum_new_pleio_cust = 0.0;
  double sum_new_pleio_whole = 0.0;
  double sum_spillover = 0.0;

  inline void reset() {
    n_arch = 0;
    sum_tries_uncensored = 0.0;
    sum_tries_within_period = 0.0;
    sum_new_pleio_cust = 0.0;
    sum_new_pleio_whole = 0.0;
    sum_spillover = 0.0;
  }

  inline void add(const InnovateExtResult& res) {
    n_arch += 1;
    sum_tries_uncensored += res.tries_uncensored;
    sum_tries_within_period += res.tries_within_period;
    sum_new_pleio_cust += res.new_pleio_cust;
    sum_new_pleio_whole += res.new_pleio_whole;
    sum_spillover += res.spillover;
  }

  inline void flush_to(ExtOutputBuffers& out, R_xlen_t out_idx) const {
    out.n_arch_success[out_idx] = n_arch;
    if (n_arch > 0) {
      const double denom = static_cast<double>(n_arch);
      out.tries_uncensored[out_idx] = sum_tries_uncensored / denom;
      out.tries_within_period[out_idx] = sum_tries_within_period / denom;
      out.new_pleio_cust[out_idx] = sum_new_pleio_cust / denom;
      out.new_pleio_whole[out_idx] = sum_new_pleio_whole / denom;
      out.spillover[out_idx] = sum_spillover / denom;
    }
    // If n_arch == 0, the 5 Gear 2 averages remain at their NA_REAL defaults.
  }
};

// -----------------------------------------------------------------------------
// RNG Helpers (strictly R's C RNG API)
// -----------------------------------------------------------------------------
inline std::uint8_t draw_binary_bit() {
  return static_cast<std::uint8_t>(R::unif_rand() < 0.5 ? 0 : 1);
}

inline int draw_uniform_int(int k) {
  int pick = static_cast<int>(std::floor(R::unif_rand() * static_cast<double>(k)));
  if (pick >= k) {
    pick = k - 1;
  }
  if (pick < 0) {
    pick = 0;
  }
  return pick;
}

// -----------------------------------------------------------------------------
// Modularity Helpers (Dual-Block & Whole-Product)
//   M = 1 - (1 / N_active) * sum_{n: P_n > 0} log_F(P_n)
// -----------------------------------------------------------------------------
inline double calc_mod_cust(const Firm& firm, double log_F) {
  double sum_log = 0.0;
  int count = 0;
  for (int n = 0; n < firm.N; ++n) {
    const int p_c = firm.pleio_cust[n];
    if (p_c > 0) {
      sum_log += std::log(static_cast<double>(p_c)) / log_F;
      ++count;
    }
  }
  // Component 0 always has pleio_cust[0] == F_chars > 0, so count >= 1.
  return (count > 0) ? (1.0 - sum_log / static_cast<double>(count)) : NA_REAL;
}

inline double calc_mod_inv(const Firm& firm, double log_F) {
  double sum_log = 0.0;
  int count = 0;
  for (int n = 0; n < firm.N; ++n) {
    const int p_i = firm.pleio_inv[n];
    if (p_i > 0) {
      sum_log += std::log(static_cast<double>(p_i)) / log_F;
      ++count;
    }
  }
  // Component 0 always has pleio_inv[0] == F_chars > 0, so count >= 1.
  return (count > 0) ? (1.0 - sum_log / static_cast<double>(count)) : NA_REAL;
}

inline double calc_mod_whole(const Firm& firm, double log_2F) {
  double sum_log = 0.0;
  for (int n = 0; n < firm.N; ++n) {
    const int p_w = firm.pleio_cust[n] + firm.pleio_inv[n];
    // Every component touches at least f_star, so p_w >= 1.
    sum_log += std::log(static_cast<double>(p_w)) / log_2F;
  }
  return 1.0 - sum_log / static_cast<double>(firm.N);
}

// -----------------------------------------------------------------------------
// Lazy NK Performance Evaluation
// -----------------------------------------------------------------------------
inline double eval_char_perf(
    Firm& firm,
    int r,
    const std::vector<std::uint8_t>& x_vec,
    std::string& key_buf
) {
  const std::vector<int>& p_idx = firm.poly_idx[r];
  const std::size_t k_len = p_idx.size();
  key_buf.resize(k_len);
  for (std::size_t i = 0; i < k_len; ++i) {
    key_buf[i] = static_cast<char>('0' + x_vec[p_idx[i]]);
  }
  LookupTable& table_r = firm.tables[r];
  const auto it = table_r.find(key_buf);
  if (it != table_r.end()) {
    return it->second;
  }
  const double val = R::unif_rand();
  table_r.emplace(key_buf, val);
  return val;
}

inline void eval_all_perf(Firm& firm, int F_total, std::string& key_buf) {
  for (int r = 0; r < F_total; ++r) {
    firm.u[r] = eval_char_perf(firm, r, firm.x, key_buf);
  }
}

// -----------------------------------------------------------------------------
// Preference Matrix Builder (Customers or Investors)
// -----------------------------------------------------------------------------
inline void build_pref_matrix(
    const int* fav_col,
    int n_agents,
    double focus,
    int F_chars,
    std::vector<double>& M_out
) {
  const double other_w = (1.0 - focus) / static_cast<double>(F_chars - 1);
  std::fill(M_out.begin(), M_out.end(), other_w);
  for (int i = 0; i < n_agents; ++i) {
    M_out[static_cast<std::size_t>(i) * static_cast<std::size_t>(F_chars) +
          static_cast<std::size_t>(fav_col[i])] = focus;
  }
}

// -----------------------------------------------------------------------------
// Two-Pass max.col(..., ties.method = "random") with 1e-5 Relative Tolerance
// Returns index into [0, J_alive) of the chosen alive firm.
// -----------------------------------------------------------------------------
inline int choose_best_firm_maxcol(const double* scores, int J_alive, double row_max) {
  int chosen_pos = 0;
  int n_ties = 0;
  const double abs_row_max = std::abs(row_max);
  for (int pos = 0; pos < J_alive; ++pos) {
    const double val = scores[pos];
    const double tol = 1e-5 * std::max(abs_row_max, std::abs(val));
    if (std::abs(val - row_max) <= tol) {
      ++n_ties;
      if (n_ties == 1 || (R::unif_rand() * static_cast<double>(n_ties) < 1.0)) {
        chosen_pos = pos;
      }
    }
  }
  return chosen_pos;
}

// -----------------------------------------------------------------------------
// Steps 5-7: Target Selection, Gear 1 Free Search, Gear 2 Paid Search
// -----------------------------------------------------------------------------
InnovateExtResult innovate_firm_ext(
    Firm& firm,
    int F_chars,
    int F_total,
    std::string& key_buf,
    std::vector<int>& top_r,
    std::vector<int>& new_col,
    std::vector<int>& affected,
    std::vector<double>& u_new
) {
  const std::vector<double>& omega = firm.last_omega;

  // --- Step 5: Target selection (random uniform tie-breaking within 1e-12) ---
  double max_val = omega[0];
  for (int r = 1; r < F_total; ++r) {
    if (omega[r] > max_val) {
      max_val = omega[r];
    }
  }
  top_r.clear();
  for (int r = 0; r < F_total; ++r) {
    if (std::abs(omega[r] - max_val) < 1e-12) {
      top_r.push_back(r);
    }
  }
  int f_star = top_r[0];
  if (top_r.size() > 1) {
    f_star = top_r[draw_uniform_int(static_cast<int>(top_r.size()))];
  }

  // --- Step 6: Gear 1 — Free greedy 1-bit flip over poly_idx[f_star] ---
  const std::vector<int>& poly_fstar = firm.poly_idx[f_star];
  double best_u = firm.u[f_star];
  int best_n = -1;

  for (int n : poly_fstar) {
    firm.x[n] ^= static_cast<std::uint8_t>(1);
    const double u_cand = eval_char_perf(firm, f_star, firm.x, key_buf);
    firm.x[n] ^= static_cast<std::uint8_t>(1);
    if (u_cand > best_u) {
      best_u = u_cand;
      best_n = n;
    }
  }

  // If Gear 1 succeeds, commit winning flip, re-evaluate all 2*F_chars rows,
  // and stop for this period (intentionally leaving attempts_cur untouched).
  if (best_n != -1) {
    firm.x[best_n] ^= static_cast<std::uint8_t>(1);
    eval_all_perf(firm, F_total, key_buf);
    return InnovateExtResult{};
  }

  // --- Step 7: Gear 2 — Paid architectural search (while cash >= 1 - 1e-12) ---
  double old_score = 0.0;
  for (int r = 0; r < F_total; ++r) {
    old_score += omega[r] * firm.u[r];
  }

  int tries_this_period = 0;

  while (firm.cash >= 1.0 - 1e-12) {
    firm.cash = std::max(0.0, firm.cash - 1.0);
    firm.attempts_cur += 1;
    tries_this_period += 1;

    // Draw 2*F_chars independent Bernoulli(0.5) flags via R::rbinom before forcing f_star = 1.
    for (int r = 0; r < F_total; ++r) {
      new_col[r] = static_cast<int>(R::rbinom(1.0, 0.5));
    }
    new_col[f_star] = 1;

    affected.clear();
    int p_cust = 0;
    int p_inv = 0;
    for (int r = 0; r < F_total; ++r) {
      if (new_col[r] == 1) {
        affected.push_back(r);
        if (r < F_chars) {
          ++p_cust;
        } else {
          ++p_inv;
        }
      }
    }

    // Redraw affected rows ~ U(0, 1), keeping unaffected rows unchanged.
    u_new = firm.u;
    for (int r : affected) {
      u_new[r] = R::unif_rand();
    }

    double new_score = 0.0;
    for (int r = 0; r < F_total; ++r) {
      new_score += omega[r] * u_new[r];
    }

    // Accept iff candidate score strictly exceeds old_score.
    if (new_score > old_score) {
      const std::uint8_t new_bit = draw_binary_bit();
      const int new_comp_idx = firm.N;
      firm.N += 1;
      firm.x.push_back(new_bit);
      firm.pleio_cust.push_back(p_cust);
      firm.pleio_inv.push_back(p_inv);

      for (int r : affected) {
        firm.poly_idx[r].push_back(new_comp_idx);
        const std::vector<int>& poly_r = firm.poly_idx[r];
        const std::size_t k_len = poly_r.size();
        key_buf.resize(k_len);
        for (std::size_t i = 0; i < k_len; ++i) {
          key_buf[i] = static_cast<char>('0' + firm.x[poly_r[i]]);
        }
        firm.tables[r] = LookupTable();
        firm.tables[r].emplace(key_buf, u_new[r]);
      }
      firm.u = u_new;

      const double uncensored = static_cast<double>(firm.attempts_cur);
      firm.attempts_cur = 0;
      const double within_per = static_cast<double>(tries_this_period);
      const double spill = static_cast<double>((f_star < F_chars) ? p_inv : p_cust);

      return InnovateExtResult{
          true,
          uncensored,
          within_per,
          static_cast<double>(p_cust),
          static_cast<double>(p_cust + p_inv),
          spill
      };
    }
  }

  // Cash exhausted without Gear 2 success; attempts_cur persists to next period.
  return InnovateExtResult{};
}

// -----------------------------------------------------------------------------
// Early-loser / Early-winner 3-Fate Counter Helper
// -----------------------------------------------------------------------------
inline void write_fate_counts(
    const std::vector<Firm>& firms,
    int F_chars,
    ExtOutputBuffers& out,
    R_xlen_t out_idx
) {
  int n_losers = 0;
  int l_dead = 0;
  int l_alive_no = 0;
  int l_alive_with = 0;
  int w_dead = 0;
  int w_alive_no = 0;
  int w_alive_with = 0;

  for (int j = 0; j < F_chars; ++j) {
    const Firm& fm = firms[j];
    const int recent_sum =
        fm.recent_cust_sales[0] + fm.recent_cust_sales[1] + fm.recent_cust_sales[2];
    if (fm.is_early_loser) {
      ++n_losers;
      if (!fm.alive) {
        ++l_dead;
      } else if (recent_sum == 0) {
        ++l_alive_no;
      } else {
        ++l_alive_with;
      }
    } else {
      if (!fm.alive) {
        ++w_dead;
      } else if (recent_sum == 0) {
        ++w_alive_no;
      } else {
        ++w_alive_with;
      }
    }
  }

  out.n_early_losers[out_idx] = n_losers;
  out.loser_dead[out_idx] = l_dead;
  out.loser_alive_no_cust[out_idx] = l_alive_no;
  out.loser_alive_with_cust[out_idx] = l_alive_with;
  out.winner_dead[out_idx] = w_dead;
  out.winner_alive_no_cust[out_idx] = w_alive_no;
  out.winner_alive_with_cust[out_idx] = w_alive_with;
}

} // anonymous namespace

// =============================================================================
// Export 1: generate_worlds_cpp()
// Generates n_worlds shared starting worlds for Common Random Numbers (CRN)
// across Batches A, B, C, and D.
// =============================================================================
// [[Rcpp::export]]
Rcpp::List generate_worlds_cpp(
    int n_worlds,
    int world_start = 1,
    int F_chars = 7,
    int I_cons = 70,
    int K_inv = 70,
    bool random_favourites = true,
    std::string cohort_mode = "balanced_random"
) {
  if (n_worlds <= 0) {
    Rcpp::stop("n_worlds must be > 0.");
  }
  if (F_chars < 2) {
    Rcpp::stop("F_chars must be >= 2.");
  }
  if (I_cons <= 0) {
    Rcpp::stop("I_cons must be > 0.");
  }
  if (K_inv <= 0) {
    Rcpp::stop("K_inv must be > 0.");
  }
  if (cohort_mode != "balanced_random" && cohort_mode != "cyclic") {
    Rcpp::stop("cohort_mode must be 'balanced_random' or 'cyclic'.");
  }

  const int F_total = 2 * F_chars;
  const double inv_F = 1.0 / static_cast<double>(F_chars);
  const double span_focus = 1.0 - inv_F;
  const bool balanced_random = (cohort_mode == "balanced_random");

  Rcpp::IntegerVector world_id(n_worlds);
  Rcpp::NumericVector beta(n_worlds);
  Rcpp::NumericVector alpha(n_worlds);
  Rcpp::NumericVector p(n_worlds);

  Rcpp::NumericMatrix cust_thresh(I_cons, n_worlds);
  Rcpp::IntegerMatrix cust_fav(I_cons, n_worlds);
  Rcpp::NumericMatrix inv_thresh(K_inv, n_worlds);
  Rcpp::IntegerMatrix inv_fav(K_inv, n_worlds);
  Rcpp::IntegerMatrix inv_entry_period(K_inv, n_worlds);
  Rcpp::IntegerMatrix firm_x0(F_chars, n_worlds);

  const R_xlen_t u0_len =
      static_cast<R_xlen_t>(n_worlds) *
      static_cast<R_xlen_t>(F_chars) *
      static_cast<R_xlen_t>(F_total);
  Rcpp::NumericVector firm_u0(u0_len);

  std::vector<int> cohort_buf(K_inv);

  for (int w = 0; w < n_worlds; ++w) {
    if ((w & 63) == 0) {
      Rcpp::checkUserInterrupt();
    }

    world_id[w] = world_start + w;
    beta[w] = inv_F + span_focus * R::unif_rand();
    alpha[w] = inv_F + span_focus * R::unif_rand();
    p[w] = 2.0 * R::unif_rand();

    // Customers: thresholds ~ U(0, 1) and favourite feature in 0..F_chars-1
    for (int i = 0; i < I_cons; ++i) {
      cust_thresh(i, w) = R::unif_rand();
      cust_fav(i, w) = random_favourites ? draw_uniform_int(F_chars) : (i % F_chars);
    }

    // Investors: thresholds ~ U(0, 1), favourite feature in 0..F_chars-1, staggered cohorts in {1, 2, 3}
    for (int k = 0; k < K_inv; ++k) {
      inv_thresh(k, w) = R::unif_rand();
      inv_fav(k, w) = random_favourites ? draw_uniform_int(F_chars) : (k % F_chars);
      cohort_buf[k] = (k % 3) + 1;
    }
    if (balanced_random) {
      for (int k = K_inv - 1; k > 0; --k) {
        const int swap_idx = draw_uniform_int(k + 1);
        std::swap(cohort_buf[k], cohort_buf[swap_idx]);
      }
    }
    for (int k = 0; k < K_inv; ++k) {
      inv_entry_period(k, w) = cohort_buf[k];
    }

    // Initial firm 1-bit states and 2*F_chars initial feature performances
    // Indexed in firm_u0 as ((w * F_chars + j) * (2 * F_chars) + r)
    for (int j = 0; j < F_chars; ++j) {
      firm_x0(j, w) = static_cast<int>(draw_binary_bit());
      const R_xlen_t u0_base =
          (static_cast<R_xlen_t>(w) * static_cast<R_xlen_t>(F_chars) + static_cast<R_xlen_t>(j)) *
          static_cast<R_xlen_t>(F_total);
      for (int r = 0; r < F_total; ++r) {
        firm_u0[u0_base + r] = R::unif_rand();
      }
    }
  }

  return Rcpp::List::create(
      Rcpp::Named("world_id") = world_id,
      Rcpp::Named("beta") = beta,
      Rcpp::Named("alpha") = alpha,
      Rcpp::Named("p") = p,
      Rcpp::Named("cust_thresh") = cust_thresh,
      Rcpp::Named("cust_fav") = cust_fav,
      Rcpp::Named("inv_thresh") = inv_thresh,
      Rcpp::Named("inv_fav") = inv_fav,
      Rcpp::Named("inv_entry_period") = inv_entry_period,
      Rcpp::Named("firm_x0") = firm_x0,
      Rcpp::Named("firm_u0") = firm_u0,
      Rcpp::Named("n_worlds") = n_worlds,
      Rcpp::Named("F_chars") = F_chars,
      Rcpp::Named("I_cons") = I_cons,
      Rcpp::Named("K_inv") = K_inv
  );
}

// =============================================================================
// Export 2: run_batch_ext_cpp()
// Runs extended Experiment 1 batch ("A", "B", "C", or "D") on shared starting
// worlds and returns the locked 30-column DataFrame.
// =============================================================================
// [[Rcpp::export]]
Rcpp::DataFrame run_batch_ext_cpp(
    Rcpp::List worlds,
    std::string batch_mode,
    int T_periods = 120,
    Rcpp::IntegerVector record_periods = Rcpp::IntegerVector::create(15, 30, 60, 120),
    int commitment_periods = 3,
    bool reset_lock_on_exit = true,
    std::string prior_omega_mode = "pay_weighted",
    Rcpp::Nullable<Rcpp::NumericVector> override_beta = R_NilValue,
    Rcpp::Nullable<Rcpp::NumericVector> override_alpha = R_NilValue,
    Rcpp::Nullable<Rcpp::NumericVector> override_p = R_NilValue
) {
  // --- Validate scalar & mode arguments ---
  if (batch_mode != "A" && batch_mode != "B" && batch_mode != "C" && batch_mode != "D") {
    Rcpp::stop("batch_mode must be one of 'A', 'B', 'C', or 'D'.");
  }
  if (T_periods <= 0) {
    Rcpp::stop("T_periods must be > 0.");
  }
  if (commitment_periods < 1) {
    Rcpp::stop("commitment_periods must be >= 1.");
  }
  if (prior_omega_mode != "pay_weighted" && prior_omega_mode != "uniform_active") {
    Rcpp::stop("prior_omega_mode must be 'pay_weighted' or 'uniform_active'.");
  }

  const int n_rec = static_cast<int>(record_periods.size());
  if (n_rec <= 0) {
    Rcpp::stop("record_periods must have length >= 1.");
  }
  std::vector<int> rec_vec(n_rec);
  for (int m = 0; m < n_rec; ++m) {
    const int rp = record_periods[m];
    if (rp == NA_INTEGER || rp < 1 || rp > T_periods) {
      Rcpp::stop("All record_periods must be integers in [1, T_periods].");
    }
    if (m > 0 && rp <= rec_vec[m - 1]) {
      Rcpp::stop("record_periods must be strictly increasing.");
    }
    rec_vec[m] = rp;
  }

  // --- Unpack and validate shared worlds list ---
  const int n_worlds = Rcpp::as<int>(worlds["n_worlds"]);
  const int F_chars = Rcpp::as<int>(worlds["F_chars"]);
  const int I_cons = Rcpp::as<int>(worlds["I_cons"]);
  const int K_inv = Rcpp::as<int>(worlds["K_inv"]);

  if (n_worlds <= 0 || F_chars < 2 || I_cons <= 0 || K_inv <= 0) {
    Rcpp::stop("Invalid dimensions in worlds object.");
  }

  const int F_total = 2 * F_chars;

  Rcpp::IntegerVector w_world_id = worlds["world_id"];
  Rcpp::NumericVector w_beta = worlds["beta"];
  Rcpp::NumericVector w_alpha = worlds["alpha"];
  Rcpp::NumericVector w_p = worlds["p"];
  Rcpp::NumericMatrix w_cust_thresh = worlds["cust_thresh"];
  Rcpp::IntegerMatrix w_cust_fav = worlds["cust_fav"];
  Rcpp::NumericMatrix w_inv_thresh = worlds["inv_thresh"];
  Rcpp::IntegerMatrix w_inv_fav = worlds["inv_fav"];
  Rcpp::IntegerMatrix w_inv_entry_period = worlds["inv_entry_period"];
  Rcpp::IntegerMatrix w_firm_x0 = worlds["firm_x0"];
  Rcpp::NumericVector w_firm_u0 = worlds["firm_u0"];

  const R_xlen_t expected_u0_len =
      static_cast<R_xlen_t>(n_worlds) *
      static_cast<R_xlen_t>(F_chars) *
      static_cast<R_xlen_t>(F_total);

  if (w_world_id.size() != n_worlds || w_beta.size() != n_worlds ||
      w_alpha.size() != n_worlds || w_p.size() != n_worlds ||
      w_cust_thresh.nrow() != I_cons || w_cust_thresh.ncol() != n_worlds ||
      w_cust_fav.nrow() != I_cons || w_cust_fav.ncol() != n_worlds ||
      w_inv_thresh.nrow() != K_inv || w_inv_thresh.ncol() != n_worlds ||
      w_inv_fav.nrow() != K_inv || w_inv_fav.ncol() != n_worlds ||
      w_inv_entry_period.nrow() != K_inv || w_inv_entry_period.ncol() != n_worlds ||
      w_firm_x0.nrow() != F_chars || w_firm_x0.ncol() != n_worlds ||
      w_firm_u0.size() != expected_u0_len) {
    Rcpp::stop("Dimension mismatch in worlds list elements.");
  }

  // --- Resolve optional scalar or per-world overrides ---
  auto resolve_override = [&](Rcpp::Nullable<Rcpp::NumericVector> ov,
                              const Rcpp::NumericVector& base_vec,
                              const char* name) -> std::vector<double> {
    std::vector<double> res(n_worlds);
    if (ov.isNull()) {
      for (int w = 0; w < n_worlds; ++w) {
        res[w] = base_vec[w];
      }
    } else {
      Rcpp::NumericVector v(ov.get());
      if (v.size() == 1) {
        std::fill(res.begin(), res.end(), v[0]);
      } else if (v.size() == n_worlds) {
        for (int w = 0; w < n_worlds; ++w) {
          res[w] = v[w];
        }
      } else {
        Rcpp::stop(std::string(name) + " must have length 1 or n_worlds.");
      }
    }
    return res;
  };

  const std::vector<double> eff_beta = resolve_override(override_beta, w_beta, "override_beta");
  const std::vector<double> eff_alpha = resolve_override(override_alpha, w_alpha, "override_alpha");
  const std::vector<double> eff_p = resolve_override(override_p, w_p, "override_p");

  // --- Resolve batch-mode structural flags ---
  const bool has_investors = (batch_mode == "C" || batch_mode == "D");
  const bool cust_gets_p = (batch_mode == "B");
  const int eff_commitment = (batch_mode == "D") ? 1 : commitment_periods;
  const bool pay_weighted_prior = (prior_omega_mode == "pay_weighted");

  // --- Pre-allocate all 30 output columns ---
  const R_xlen_t total_rows =
      static_cast<R_xlen_t>(n_worlds) * static_cast<R_xlen_t>(n_rec);
  if (total_rows > static_cast<R_xlen_t>(std::numeric_limits<int>::max())) {
    Rcpp::stop("Total output rows exceed 32-bit integer row.names limit.");
  }

  Rcpp::IntegerVector col_world_id(total_rows, 0);
  Rcpp::IntegerVector col_t(total_rows, 0);
  Rcpp::NumericVector col_beta(total_rows, NA_REAL);
  Rcpp::NumericVector col_alpha(total_rows, NA_REAL);
  Rcpp::NumericVector col_p(total_rows, NA_REAL);
  Rcpp::NumericVector col_n_firms(total_rows, NA_REAL);
  Rcpp::IntegerVector col_total_sales(total_rows, 0);
  Rcpp::IntegerVector col_total_backers(total_rows, 0);
  Rcpp::NumericVector col_mod_cust(total_rows, NA_REAL);
  Rcpp::NumericVector col_mod_inv(total_rows, NA_REAL);
  Rcpp::NumericVector col_mod_whole(total_rows, NA_REAL);
  Rcpp::NumericVector col_cash(total_rows, NA_REAL);
  Rcpp::NumericVector col_components(total_rows, NA_REAL);
  Rcpp::NumericVector col_mod_cust_sw(total_rows, NA_REAL);
  Rcpp::NumericVector col_mod_whole_sw(total_rows, NA_REAL);
  Rcpp::NumericVector col_cash_sw(total_rows, NA_REAL);
  Rcpp::NumericVector col_components_sw(total_rows, NA_REAL);
  Rcpp::IntegerVector col_n_arch_success(total_rows, 0);
  Rcpp::NumericVector col_tries_uncensored(total_rows, NA_REAL);
  Rcpp::NumericVector col_tries_within_period(total_rows, NA_REAL);
  Rcpp::NumericVector col_new_pleio_cust(total_rows, NA_REAL);
  Rcpp::NumericVector col_new_pleio_whole(total_rows, NA_REAL);
  Rcpp::NumericVector col_spillover(total_rows, NA_REAL);
  Rcpp::IntegerVector col_n_early_losers(total_rows, 0);
  Rcpp::IntegerVector col_loser_dead(total_rows, 0);
  Rcpp::IntegerVector col_loser_alive_no_cust(total_rows, 0);
  Rcpp::IntegerVector col_loser_alive_with_cust(total_rows, 0);
  Rcpp::IntegerVector col_winner_dead(total_rows, 0);
  Rcpp::IntegerVector col_winner_alive_no_cust(total_rows, 0);
  Rcpp::IntegerVector col_winner_alive_with_cust(total_rows, 0);

  ExtOutputBuffers out{
      col_world_id.begin(),
      col_t.begin(),
      col_beta.begin(),
      col_alpha.begin(),
      col_p.begin(),
      col_n_firms.begin(),
      col_total_sales.begin(),
      col_total_backers.begin(),
      col_mod_cust.begin(),
      col_mod_inv.begin(),
      col_mod_whole.begin(),
      col_cash.begin(),
      col_components.begin(),
      col_mod_cust_sw.begin(),
      col_mod_whole_sw.begin(),
      col_cash_sw.begin(),
      col_components_sw.begin(),
      col_n_arch_success.begin(),
      col_tries_uncensored.begin(),
      col_tries_within_period.begin(),
      col_new_pleio_cust.begin(),
      col_new_pleio_whole.begin(),
      col_spillover.begin(),
      col_n_early_losers.begin(),
      col_loser_dead.begin(),
      col_loser_alive_no_cust.begin(),
      col_loser_alive_with_cust.begin(),
      col_winner_dead.begin(),
      col_winner_alive_no_cust.begin(),
      col_winner_alive_with_cust.begin()
  };

  // Precomputed log constants for modularity
  const double log_F = std::log(static_cast<double>(F_chars));
  const double log_2F = std::log(static_cast<double>(F_total));

  // Reusable scratch buffers across worlds
  std::string key_buf;
  key_buf.reserve(static_cast<std::size_t>(1 + T_periods));

  std::vector<double> B_mat(static_cast<std::size_t>(I_cons) * static_cast<std::size_t>(F_chars));
  std::vector<double> A_mat(
      has_investors ? (static_cast<std::size_t>(K_inv) * static_cast<std::size_t>(F_chars)) : 0
  );
  std::vector<int> backed_firm(K_inv, -1);
  std::vector<int> lock_remaining(K_inv, 0);

  std::vector<int> alive_idx;
  alive_idx.reserve(F_chars);
  std::vector<int> surv_idx;
  surv_idx.reserve(F_chars);
  std::vector<double> score_row(F_chars);

  std::vector<int> sales(F_chars, 0);
  std::vector<int> backers(F_chars, 0);
  std::vector<double> beta_sum(static_cast<std::size_t>(F_chars) * static_cast<std::size_t>(F_chars));
  std::vector<double> alpha_sum(static_cast<std::size_t>(F_chars) * static_cast<std::size_t>(F_chars));

  // Scratch buffers for innovate_firm_ext()
  std::vector<int> top_r;
  top_r.reserve(F_total);
  std::vector<int> new_col(F_total);
  std::vector<int> affected;
  affected.reserve(F_total);
  std::vector<double> u_new(F_total);

  std::vector<Firm> firms(F_chars);

  // --- Main loop over worlds w = 0 .. n_worlds - 1 ---
  for (int w = 0; w < n_worlds; ++w) {
    if ((w & 63) == 0) {
      Rcpp::checkUserInterrupt();
    }

    const int wid = w_world_id[w];
    const double beta_w = eff_beta[w];
    const double alpha_w = eff_alpha[w];
    const double p_w = eff_p[w];

    const double cust_pay = cust_gets_p ? (1.0 + p_w) : 1.0;
    const double inv_pay = has_investors ? p_w : 0.0;

    // Populate metadata columns for all n_rec rows of world w
    const R_xlen_t row_offset = static_cast<R_xlen_t>(w) * static_cast<R_xlen_t>(n_rec);
    for (int m = 0; m < n_rec; ++m) {
      const R_xlen_t idx = row_offset + static_cast<R_xlen_t>(m);
      out.world_id[idx] = wid;
      out.t[idx] = rec_vec[m];
      out.beta[idx] = beta_w;
      out.alpha[idx] = alpha_w;
      out.p[idx] = p_w;
    }

    // Build initial steering prior vector (length 2*F_chars)
    std::vector<double> prior_omega(F_total, 0.0);
    if (pay_weighted_prior) {
      const double total_pay = cust_pay + inv_pay;
      const double w_c = cust_pay / (static_cast<double>(F_chars) * total_pay);
      const double w_i = inv_pay / (static_cast<double>(F_chars) * total_pay);
      for (int f = 0; f < F_chars; ++f) {
        prior_omega[f] = w_c;
        prior_omega[F_chars + f] = w_i;
      }
    } else {
      // "uniform_active": uniform over active paid blocks
      if (has_investors && inv_pay > 1e-12) {
        const double w_all = 1.0 / static_cast<double>(F_total);
        std::fill(prior_omega.begin(), prior_omega.end(), w_all);
      } else {
        const double w_c = 1.0 / static_cast<double>(F_chars);
        for (int f = 0; f < F_chars; ++f) {
          prior_omega[f] = w_c;
        }
      }
    }

    // Build constant-across-periods preference matrices for world w
    const double* cust_thresh_col = &w_cust_thresh(0, w);
    const int* cust_fav_col = &w_cust_fav(0, w);
    build_pref_matrix(cust_fav_col, I_cons, beta_w, F_chars, B_mat);

    const double* inv_thresh_col = &w_inv_thresh(0, w);
    const int* inv_fav_col = &w_inv_fav(0, w);
    const int* inv_entry_col = &w_inv_entry_period(0, w);
    if (has_investors) {
      build_pref_matrix(inv_fav_col, K_inv, alpha_w, F_chars, A_mat);
      std::fill(backed_firm.begin(), backed_firm.end(), -1);
      std::fill(lock_remaining.begin(), lock_remaining.end(), 0);
    }

    // Initialize J = F_chars firms from world w's shared initial states
    for (int j = 0; j < F_chars; ++j) {
      Firm& fm = firms[j];
      fm.N = 1;
      const std::uint8_t x0_bit = static_cast<std::uint8_t>(w_firm_x0(j, w) ? 1 : 0);
      fm.x.assign(1, x0_bit);
      fm.poly_idx.assign(F_total, std::vector<int>{0});
      fm.pleio_cust.assign(1, F_chars);
      fm.pleio_inv.assign(1, F_chars);
      fm.tables.clear();
      fm.tables.resize(F_total);
      fm.u.resize(F_total);

      const std::string init_key(1, static_cast<char>('0' + x0_bit));
      const R_xlen_t u0_base =
          (static_cast<R_xlen_t>(w) * static_cast<R_xlen_t>(F_chars) + static_cast<R_xlen_t>(j)) *
          static_cast<R_xlen_t>(F_total);
      for (int r = 0; r < F_total; ++r) {
        const double val = w_firm_u0[u0_base + r];
        fm.u[r] = val;
        fm.tables[r].emplace(init_key, val);
      }

      fm.cash = 0.0;
      fm.no_income_streak = 0;
      fm.alive = true;
      fm.last_omega = prior_omega;
      fm.attempts_cur = 0;
      fm.is_early_loser = false;
      fm.recent_cust_sales[0] = 0;
      fm.recent_cust_sales[1] = 0;
      fm.recent_cust_sales[2] = 0;
    }

    WindowAccum win;
    int rec_idx = 0;

    // --- Period loop t = 1 .. T_periods ---
    for (int t = 1; t <= T_periods; ++t) {
      alive_idx.clear();
      for (int j = 0; j < F_chars; ++j) {
        if (firms[j].alive) {
          alive_idx.push_back(j);
        }
      }

      // Total extinction: record extinction state at all remaining record_periods and exit loop
      if (alive_idx.empty()) {
        while (rec_idx < n_rec) {
          const R_xlen_t out_idx = row_offset + static_cast<R_xlen_t>(rec_idx);
          out.n_firms[out_idx] = 0.0;
          out.total_sales[out_idx] = 0;
          out.total_backers[out_idx] = 0;
          write_fate_counts(firms, F_chars, out, out_idx);
          win.flush_to(out, out_idx);
          win.reset();
          ++rec_idx;
        }
        break;
      }

      const int J_alive = static_cast<int>(alive_idx.size());

      // Reset per-period tallies
      std::fill(sales.begin(), sales.end(), 0);
      std::fill(backers.begin(), backers.end(), 0);
      std::fill(beta_sum.begin(), beta_sum.end(), 0.0);
      if (has_investors) {
        std::fill(alpha_sum.begin(), alpha_sum.end(), 0.0);
      }

      // --- Step 1: Investors choose (Batches C and D only) ---
      if (has_investors) {
        for (int k = 0; k < K_inv; ++k) {
          const int act_t = (eff_commitment >= 3) ? inv_entry_col[k] : 1;
          if (t < act_t) {
            continue;
          }

          const double* a_row =
              &A_mat[static_cast<std::size_t>(k) * static_cast<std::size_t>(F_chars)];

          const int cur_firm = backed_firm[k];
          const bool is_locked =
              (lock_remaining[k] > 0) &&
              (!reset_lock_on_exit || (cur_firm >= 0 && firms[cur_firm].alive));

          if (is_locked) {
            lock_remaining[k] -= 1;
            if (cur_firm >= 0 && firms[cur_firm].alive) {
              backers[cur_firm] += 1;
              double* a_acc =
                  &alpha_sum[static_cast<std::size_t>(cur_firm) * static_cast<std::size_t>(F_chars)];
              for (int g = 0; g < F_chars; ++g) {
                a_acc[g] += a_row[g];
              }
            }
          } else {
            double row_max = -1.0;
            for (int pos = 0; pos < J_alive; ++pos) {
              const std::vector<double>& u_j = firms[alive_idx[pos]].u;
              double v_kj = 0.0;
              for (int g = 0; g < F_chars; ++g) {
                v_kj += a_row[g] * u_j[F_chars + g];
              }
              score_row[pos] = v_kj;
              if (pos == 0 || v_kj > row_max) {
                row_max = v_kj;
              }
            }

            const int chosen_pos = choose_best_firm_maxcol(score_row.data(), J_alive, row_max);
            const double best_val = score_row[chosen_pos];

            if (best_val >= inv_thresh_col[k]) {
              const int chosen_j = alive_idx[chosen_pos];
              backed_firm[k] = chosen_j;
              lock_remaining[k] = std::max(0, eff_commitment - 1);
              backers[chosen_j] += 1;
              double* a_acc =
                  &alpha_sum[static_cast<std::size_t>(chosen_j) * static_cast<std::size_t>(F_chars)];
              for (int g = 0; g < F_chars; ++g) {
                a_acc[g] += a_row[g];
              }
            } else {
              backed_firm[k] = -1;
              lock_remaining[k] = 0;
            }
          }
        }
      }

      // --- Step 2: Customers choose ---
      for (int i = 0; i < I_cons; ++i) {
        const double* b_row =
            &B_mat[static_cast<std::size_t>(i) * static_cast<std::size_t>(F_chars)];

        double row_max = -1.0;
        for (int pos = 0; pos < J_alive; ++pos) {
          const std::vector<double>& u_j = firms[alive_idx[pos]].u;
          double w_ij = 0.0;
          for (int f = 0; f < F_chars; ++f) {
            w_ij += b_row[f] * u_j[f];
          }
          score_row[pos] = w_ij;
          if (pos == 0 || w_ij > row_max) {
            row_max = w_ij;
          }
        }

        const int chosen_pos = choose_best_firm_maxcol(score_row.data(), J_alive, row_max);
        const double best_val = score_row[chosen_pos];

        if (best_val >= cust_thresh_col[i]) {
          const int chosen_j = alive_idx[chosen_pos];
          sales[chosen_j] += 1;
          double* b_acc =
              &beta_sum[static_cast<std::size_t>(chosen_j) * static_cast<std::size_t>(F_chars)];
          for (int f = 0; f < F_chars; ++f) {
            b_acc[f] += b_row[f];
          }
        }
      }

      // Record period-1 early losers and update 3-period rolling customer sales buffer
      if (t == 1) {
        for (int j = 0; j < F_chars; ++j) {
          firms[j].is_early_loser = (sales[j] == 0);
        }
      }
      const int ring_slot = (t - 1) % 3;
      for (int j : alive_idx) {
        firms[j].recent_cust_sales[ring_slot] = sales[j];
      }

      // --- Steps 3 & 4: Money arrives, steering vector updates, and bankruptcy ---
      for (int j : alive_idx) {
        Firm& fm = firms[j];
        const double r_cust = cust_pay * static_cast<double>(sales[j]);
        const double r_inv = has_investors ? (inv_pay * static_cast<double>(backers[j])) : 0.0;
        const double Y_j = r_cust + r_inv;
        fm.cash += Y_j;

        if (Y_j > 1e-12) {
          fm.no_income_streak = 0;
          const double* b_acc =
              &beta_sum[static_cast<std::size_t>(j) * static_cast<std::size_t>(F_chars)];
          for (int f = 0; f < F_chars; ++f) {
            fm.last_omega[f] = (cust_pay * b_acc[f]) / Y_j;
          }
          if (has_investors) {
            const double* a_acc =
                &alpha_sum[static_cast<std::size_t>(j) * static_cast<std::size_t>(F_chars)];
            for (int g = 0; g < F_chars; ++g) {
              fm.last_omega[F_chars + g] = (inv_pay * a_acc[g]) / Y_j;
            }
          } else {
            for (int g = 0; g < F_chars; ++g) {
              fm.last_omega[F_chars + g] = 0.0;
            }
          }
        } else {
          fm.no_income_streak += 1;
          if (fm.no_income_streak >= 3) {
            fm.alive = false;
          }
          // last_omega persists unchanged across zero-income periods.
        }
      }

      // Collect surviving firms after Step 4 bankruptcy
      surv_idx.clear();
      for (int j = 0; j < F_chars; ++j) {
        if (firms[j].alive) {
          surv_idx.push_back(j);
        }
      }

      // --- Pre-Innovation State Snapshot (if t is in record_periods) ---
      const bool is_record_t = (rec_idx < n_rec && t == rec_vec[rec_idx]);
      if (is_record_t) {
        const R_xlen_t out_idx = row_offset + static_cast<R_xlen_t>(rec_idx);
        const int n_surv = static_cast<int>(surv_idx.size());

        out.n_firms[out_idx] = static_cast<double>(n_surv);
        write_fate_counts(firms, F_chars, out, out_idx);

        if (n_surv > 0) {
          int sum_surv_sales = 0;
          int sum_surv_backers = 0;
          double sum_mc = 0.0;
          double sum_mi = 0.0;
          double sum_mw = 0.0;
          double sum_cash = 0.0;
          double sum_comp = 0.0;

          double sw_mc = 0.0;
          double sw_mw = 0.0;
          double sw_cash = 0.0;
          double sw_comp = 0.0;

          for (int j : surv_idx) {
            const Firm& fm = firms[j];
            const double mc = calc_mod_cust(fm, log_F);
            const double mi = calc_mod_inv(fm, log_F);
            const double mw = calc_mod_whole(fm, log_2F);
            const double c_val = fm.cash;
            const double n_val = static_cast<double>(fm.N);

            sum_mc += mc;
            sum_mi += mi;
            sum_mw += mw;
            sum_cash += c_val;
            sum_comp += n_val;

            const int s_j = sales[j];
            sum_surv_sales += s_j;
            sum_surv_backers += backers[j];

            if (s_j > 0) {
              const double wt = static_cast<double>(s_j);
              sw_mc += wt * mc;
              sw_mw += wt * mw;
              sw_cash += wt * c_val;
              sw_comp += wt * n_val;
            }
          }

          const double denom_surv = static_cast<double>(n_surv);
          out.total_sales[out_idx] = sum_surv_sales;
          out.total_backers[out_idx] = sum_surv_backers;
          out.mod_cust[out_idx] = sum_mc / denom_surv;
          out.mod_inv[out_idx] = sum_mi / denom_surv;
          out.mod_whole[out_idx] = sum_mw / denom_surv;
          out.cash[out_idx] = sum_cash / denom_surv;
          out.components[out_idx] = sum_comp / denom_surv;

          if (sum_surv_sales > 0) {
            const double denom_sales = static_cast<double>(sum_surv_sales);
            out.mod_cust_sw[out_idx] = sw_mc / denom_sales;
            out.mod_whole_sw[out_idx] = sw_mw / denom_sales;
            out.cash_sw[out_idx] = sw_cash / denom_sales;
            out.components_sw[out_idx] = sw_comp / denom_sales;
          }
          // If sum_surv_sales == 0, sales-weighted columns remain NA_REAL.
        } else {
          out.total_sales[out_idx] = 0;
          out.total_backers[out_idx] = 0;
          // Per-survivor metrics remain NA_REAL when n_surv == 0.
        }
      }

      // --- Steps 5-7: Target Selection, Gear 1 Free Search, Gear 2 Paid Search ---
      for (int j : surv_idx) {
        const InnovateExtResult res = innovate_firm_ext(
            firms[j], F_chars, F_total, key_buf, top_r, new_col, affected, u_new
        );
        if (res.arch_success) {
          win.add(res);
        }
      }

      // Flush interval-windowed Gear 2 metrics at record_periods and reset for next window
      if (is_record_t) {
        const R_xlen_t out_idx = row_offset + static_cast<R_xlen_t>(rec_idx);
        win.flush_to(out, out_idx);
        win.reset();
        ++rec_idx;
      }
    }
  }

  // --- Construct 30-column DataFrame via Rcpp::List(30) (Rcpp::DataFrame::create caps at 20) ---
  Rcpp::List cols(30);
  cols[0]  = col_world_id;
  cols[1]  = col_t;
  cols[2]  = col_beta;
  cols[3]  = col_alpha;
  cols[4]  = col_p;
  cols[5]  = col_n_firms;
  cols[6]  = col_total_sales;
  cols[7]  = col_total_backers;
  cols[8]  = col_mod_cust;
  cols[9]  = col_mod_inv;
  cols[10] = col_mod_whole;
  cols[11] = col_cash;
  cols[12] = col_components;
  cols[13] = col_mod_cust_sw;
  cols[14] = col_mod_whole_sw;
  cols[15] = col_cash_sw;
  cols[16] = col_components_sw;
  cols[17] = col_n_arch_success;
  cols[18] = col_tries_uncensored;
  cols[19] = col_tries_within_period;
  cols[20] = col_new_pleio_cust;
  cols[21] = col_new_pleio_whole;
  cols[22] = col_spillover;
  cols[23] = col_n_early_losers;
  cols[24] = col_loser_dead;
  cols[25] = col_loser_alive_no_cust;
  cols[26] = col_loser_alive_with_cust;
  cols[27] = col_winner_dead;
  cols[28] = col_winner_alive_no_cust;
  cols[29] = col_winner_alive_with_cust;

  Rcpp::CharacterVector col_names(30);
  col_names[0]  = "world_id";
  col_names[1]  = "t";
  col_names[2]  = "beta";
  col_names[3]  = "alpha";
  col_names[4]  = "p";
  col_names[5]  = "n_firms";
  col_names[6]  = "total_sales";
  col_names[7]  = "total_backers";
  col_names[8]  = "mod_cust";
  col_names[9]  = "mod_inv";
  col_names[10] = "mod_whole";
  col_names[11] = "cash";
  col_names[12] = "components";
  col_names[13] = "mod_cust_sw";
  col_names[14] = "mod_whole_sw";
  col_names[15] = "cash_sw";
  col_names[16] = "components_sw";
  col_names[17] = "n_arch_success";
  col_names[18] = "tries_uncensored";
  col_names[19] = "tries_within_period";
  col_names[20] = "new_pleio_cust";
  col_names[21] = "new_pleio_whole";
  col_names[22] = "spillover";
  col_names[23] = "n_early_losers";
  col_names[24] = "loser_dead";
  col_names[25] = "loser_alive_no_cust";
  col_names[26] = "loser_alive_with_cust";
  col_names[27] = "winner_dead";
  col_names[28] = "winner_alive_no_cust";
  col_names[29] = "winner_alive_with_cust";

  cols.attr("names") = col_names;
  cols.attr("class") = "data.frame";
  cols.attr("row.names") = Rcpp::IntegerVector::create(NA_INTEGER, -static_cast<int>(total_rows));

  return Rcpp::DataFrame(cols);
}
