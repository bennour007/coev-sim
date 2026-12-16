// =============================================================================
// src/sim_engine.cpp
//
// C++17 Rcpp translation of the simulation core from:
//   R/co_evolution_replication.R (lines 48-322)
//
// Translates:
//   - calc_modularity()    (R lines 50-54)
//   - eval_char_perf()     (R lines 58-69)
//   - eval_all_perf()      (R lines 72-74)
//   - init_firm()          (R lines 77-95)
//   - build_beta_matrix()  (R lines 98-104)
//   - imitate_firm()       (R lines 107-129)
//   - innovate_firm()      (R lines 133-210)
//   - run_simulation()     (R lines 213-322)
//
// Exports:
//   - run_simulation_cpp()       : single-replication entry point (8 columns)
//   - run_simulation_batch_cpp() : batched-replication entry point (9 columns)
//
// RNG & Behavioral Alignment Notes:
//   1. All randomness uses R's single-threaded C RNG API (R::unif_rand(),
//      R::rbinom()), protected automatically by Rcpp's RNGScope in exported
//      wrappers. No <random>, rand(), or OpenMP RNG calls are used, ensuring
//      full compatibility with R's "L'Ecuyer-CMRG" and {targets} seeding.
//   2. Bit draws (sample(0:1, ...)) use (R::unif_rand() < 0.5 ? 0 : 1):
//      identical Bernoulli(0.5) distribution, though individual trajectories
//      differ from R 3.6+ sample.int(2) which uses R_unif_index(2).
//   3. Focal-trait tie breaking (sample.int(length(top_f), 1L)) preserves the
//      exact 1e-12 tie tolerance and uses floor(R::unif_rand() * k) on ties
//      (clamped to k - 1).
//   4. Market selection max.col(U_mat, ties.method = "random") matches base R's
//      src/appl/maxcol.c relative tolerance of 1e-5 using two-pass reservoir
//      sampling via R::unif_rand().
//   5. Scalar inner products (B %*% W_prod) and sums (colMeans) may differ by
//      ~1e-16 ULP from R's BLAS dgemm / 80-bit LDOUBLE accumulators.
//   6. Parent sampling in Entry (Step 5) uses integer cumulative sales with
//      R::unif_rand() * total_sales: identical categorical distribution to R's
//      sample(..., prob = sales / sum(sales)), avoiding floating-point rounding
//      and guaranteeing zero-sales firms are never selected.
// =============================================================================

// Enable C++17 compilation flags when built via Rcpp::sourceCpp()
// [[Rcpp::plugins(cpp17)]]

#include <Rcpp.h>        // Rcpp types (DataFrame, NumericVector, IntegerVector), NA_REAL, R::unif_rand, R::rbinom, checkUserInterrupt
#include <algorithm>     // std::fill, std::max
#include <cmath>         // std::abs, std::floor, std::log
#include <cstddef>       // std::size_t for container indexing
#include <cstdint>       // std::uint8_t for compact {0, 1} component bitstrings
#include <memory>        // std::shared_ptr, std::make_shared for shared NK lookup tables
#include <string>        // std::string for arbitrary-length NK bitstring keys (SSO for <= 15 chars on libstdc++)
#include <unordered_map> // std::unordered_map for O(1) lazy NK lookup tables (mirrors R new.env(hash = TRUE))
#include <utility>       // std::move for safe entrant insertion into std::vector<Firm>
#include <vector>        // std::vector for dynamic firm state, sparse architecture, and scratch buffers

namespace {

// Hash table mapping a characteristic's polygeny bitstring (e.g. "0101") to its
// lazily drawn performance value w_f in [0, 1]. Mirrors R's new.env(hash = TRUE)
// in R/co_evolution_replication.R lines 58-69 and 80.
using LookupTable = std::unordered_map<std::string, double>;

// Internal representation of a single firm (mirrors the R list in init_firm(),
// R/co_evolution_replication.R lines 82-92).
// Instead of storing a dense F x N matrix A, we store the exact isomorphic
// sparse representation: row-wise ascending component indices poly_idx[f]
// (which(A[f, ] == 1L)) and per-component pleiotropy counts pleio[n] (colSums(A)).
struct Firm {
  int N = 1;                                        // Number of product components; mirrors ncol(firm$A) (R line 78)
  std::vector<std::uint8_t> x;                      // Binary component bitstring in {0, 1}^N; mirrors firm$x (R line 79)
  std::vector<std::vector<int>> poly_idx;           // Length F_chars; poly_idx[f] holds ascending 0-based n where A[f, n] == 1
  std::vector<int> pleio;                           // Length N; pleio[n] = sum_f A[f, n] = colSums(A)[n] (R line 51)
  std::vector<std::shared_ptr<LookupTable>> tables; // Length F_chars; shared mutable NK maps (R lines 80, 119, 193)
  std::vector<double> w;                            // Length F_chars; current performance vector w_f (R lines 86, 93)
  int resources = 0;                                // Cumulative unit sales / R&D budget; mirrors firm$resources (R line 87)
  int zero_streak = 0;                              // Consecutive periods with 0 sales; mirrors firm$zero_streak (R line 88)
  bool alive = true;                                // Survival flag (false once zero_streak >= 3); mirrors firm$alive (R line 89)
  std::vector<double> last_beta;                    // Length F_chars; mean preference of last buyers; mirrors firm$last_beta (R line 90)
  int attempts_cur = 0;                             // Failed Gear 2 attempts since last success; mirrors firm$attempts_cur (R line 91)
};

// Return bundle from innovate_firm() (mirrors R/co_evolution_replication.R
// lines 161, 200-205, 209). Firm itself is mutated in place by reference.
struct InnovateResult {
  bool arch_success = false;  // TRUE iff Gear 2 architectural innovation succeeded
  double attempts = NA_REAL;  // Cumulative Gear 2 attempts upon success, else NA_REAL
  double new_pleio = NA_REAL; // Pleiotropy of the newly added component upon success, else NA_REAL
};

// Raw pointer view into pre-allocated Rcpp output vectors so run_simulation_core()
// writes directly at row_offset with zero per-replication heap allocations.
struct OutputBuffers {
  double* n_firms;      // Output column: surviving firm count at period t (double, NA_REAL default)
  double* modularity;   // Output column: mean Frenken modularity index M across surviving firms
  double* resources;    // Output column: mean accumulated resources across surviving firms
  double* components;   // Output column: mean number of components N across surviving firms
  double* leader_share; // Output column: 100 * max(sales) / sum(sales) (0.0 if n_surv > 0 && sum(sales) == 0)
  double* attempts;     // Output column: mean Gear 2 attempts across firms succeeding in period t
  double* new_pleio;    // Output column: mean pleiotropy of newly added components in period t
};

// -----------------------------------------------------------------------------
// Helper: draw_binary_bit()
// Draws a single uniform bit in {0, 1}.
// Mirrors R's sample(0:1, 1) (R lines 79, 112, 184).
// RNG caveat: R 3.6+ sample.int(2) uses R_unif_index(2) (lowest bits of a
// 32-bit scaled draw), whereas R::unif_rand() < 0.5 uses the high bit.
// Distribution is identically Bernoulli(0.5), though trajectories differ.
// -----------------------------------------------------------------------------
inline std::uint8_t draw_binary_bit() {
  // Draw U ~ Uniform(0, 1) from R's RNG and map < 0.5 -> 0, >= 0.5 -> 1
  return static_cast<std::uint8_t>(R::unif_rand() < 0.5 ? 0 : 1);
}

// -----------------------------------------------------------------------------
// calc_modularity()
// Computes Frenken (2006) modularity index M in [0, 1] from firm.pleio and N.
// Mirrors calc_modularity(A, F_chars) in R/co_evolution_replication.R lines 50-54:
//   P_n <- colSums(A)                       # R line 51 (stored in firm.pleio)
//   N   <- ncol(A)                          # R line 52 (stored in firm.N)
//   1 - sum(log(P_n, base = F_chars)) / N   # R line 53
// -----------------------------------------------------------------------------
inline double calc_modularity(const Firm& firm, int F_chars) {
  // Precompute ln(F_chars) for base-F_chars logarithm conversion (F_chars >= 2)
  const double log_F = std::log(static_cast<double>(F_chars));
  // Accumulator for sum_{n=0}^{N-1} log_{F_chars}(P_n)
  double sum_log_base_F = 0.0;
  // Iterate over every component n = 0 .. N - 1 (R line 51-53)
  for (int n = 0; n < firm.N; ++n) {
    // firm.pleio[n] is always >= 1 (initial component has F_chars; added components include f_star)
    sum_log_base_F += std::log(static_cast<double>(firm.pleio[n])) / log_F;
  }
  // Return M = 1 - (1 / N) * sum log_{F_chars}(P_n) (R line 53)
  return 1.0 - sum_log_base_F / static_cast<double>(firm.N);
}

// -----------------------------------------------------------------------------
// eval_char_perf()
// Lazy lookup / draw of performance w_f for characteristic f given bitstring x_vec.
// Mirrors eval_char_perf(firm, f, x_vec) in R/co_evolution_replication.R lines 58-69.
// Reuses caller-owned key_buf to avoid heap allocations on cache hits.
// -----------------------------------------------------------------------------
inline double eval_char_perf(
    Firm& firm,
    int f,
    const std::vector<std::uint8_t>& x_vec,
    std::string& key_buf
) {
  // Retrieve ascending 0-based indices of components affecting trait f (R line 59: which(firm$A[f, ] == 1L))
  const std::vector<int>& p_idx = firm.poly_idx[f];
  // Resize reusable string buffer to match polygeny K_f of characteristic f
  const std::size_t k_len = p_idx.size();
  key_buf.resize(k_len);
  // Build bitstring key character-by-character (R line 60: paste0(x_vec[poly_idx], collapse = ""))
  for (std::size_t i = 0; i < k_len; ++i) {
    // Convert binary value 0/1 to ASCII '0'/'1'
    key_buf[i] = static_cast<char>('0' + x_vec[p_idx[i]]);
  }
  // Dereference shared mutable lookup table for trait f (R line 61: env_f <- firm$tables[[f]])
  LookupTable& table_f = *firm.tables[f];
  // Single hash-table lookup (R line 62: val <- env_f[[key]])
  const auto it = table_f.find(key_buf);
  if (it != table_f.end()) {
    // Cache hit: return previously drawn performance value (R line 68)
    return it->second;
  }
  // Cache miss: draw fresh U(0, 1) from R's RNG (R line 65: val <- runif(1))
  const double val = R::unif_rand();
  // Store in shared table so this firm and any imitating peers observe the same value (R line 66)
  table_f.emplace(key_buf, val);
  // Return newly drawn value (R line 68)
  return val;
}

// -----------------------------------------------------------------------------
// eval_all_perf()
// Evaluates all F_chars characteristics for firm's current bitstring firm.x,
// updating firm.w in place in ascending f = 0 .. F_chars - 1 order.
// Mirrors eval_all_perf(firm, x_vec = firm$x) in R/co_evolution_replication.R lines 72-74.
// -----------------------------------------------------------------------------
inline void eval_all_perf(Firm& firm, int F_chars, std::string& key_buf) {
  // Loop in ascending trait order 0 .. F_chars - 1 to match R's vapply(seq_len(F_chars), ...) RNG order (R line 73)
  for (int f = 0; f < F_chars; ++f) {
    firm.w[f] = eval_char_perf(firm, f, firm.x, key_buf);
  }
}

// -----------------------------------------------------------------------------
// init_firm()
// Initializes a new firm with N = 1 fully integrated component (pleiotropy = F_chars).
// Mirrors init_firm(F_chars) in R/co_evolution_replication.R lines 77-95.
// -----------------------------------------------------------------------------
Firm init_firm(int F_chars, std::string& key_buf) {
  // Construct firm with default scalar fields (N=1, resources=0, zero_streak=0, alive=true, attempts_cur=0)
  Firm firm;
  // Single component N = 1 (R line 78: matrix(1L, nrow = F_chars, ncol = 1L))
  firm.N = 1;
  // Draw initial 1-bit component state in {0, 1} (R line 79: sample(0:1, 1))
  firm.x.assign(1, draw_binary_bit());
  // Every characteristic f = 0 .. F_chars - 1 depends on component 0 (R line 78)
  firm.poly_idx.assign(F_chars, std::vector<int>{0});
  // Component 0 has pleiotropy equal to F_chars (R line 78)
  firm.pleio.assign(1, F_chars);
  // Allocate F_chars independent empty lookup tables (R line 80: replicate(F_chars, new.env(...)))
  firm.tables.resize(F_chars);
  for (int f = 0; f < F_chars; ++f) {
    firm.tables[f] = std::make_shared<LookupTable>();
  }
  // Initialize performance vector w to length F_chars (R line 86)
  firm.w.assign(F_chars, 0.0);
  // Initialize scalar state (R lines 87-89, 91)
  firm.resources = 0;
  firm.zero_streak = 0;
  firm.alive = true;
  firm.attempts_cur = 0;
  // Initialize diffuse prior preference vector 1 / F_chars (R line 90: rep(1 / F_chars, F_chars))
  firm.last_beta.assign(F_chars, 1.0 / static_cast<double>(F_chars));
  // Populate initial performance vector w via lazy lookup (R line 93: firm$w <- eval_all_perf(firm))
  eval_all_perf(firm, F_chars, key_buf);
  // Return initialized firm (R line 94)
  return firm;
}

// -----------------------------------------------------------------------------
// build_beta_matrix()
// Fills flat row-major consumer preference matrix B (I_cons x F_chars) for
// period t's beta_mode.
// Mirrors build_beta_matrix(modal_chars, beta_mode, F_chars) in
// R/co_evolution_replication.R lines 98-104.
// -----------------------------------------------------------------------------
inline void build_beta_matrix(
    const std::vector<int>& modal_chars,
    double beta_mode,
    int F_chars,
    std::vector<double>& B_out
) {
  // Number of consumers I = length(modal_chars) (R line 99)
  const int I_cons = static_cast<int>(modal_chars.size());
  // Off-modal characteristic weight (R line 100: (1 - beta_mode) / (F_chars - 1))
  const double other_w = (1.0 - beta_mode) / static_cast<double>(F_chars - 1);
  // Fill entire I_cons x F_chars matrix with other_w (R line 101)
  std::fill(B_out.begin(), B_out.end(), other_w);
  // Assign modal preference weight beta_mode for each consumer's modal trait (R line 102)
  for (int i = 0; i < I_cons; ++i) {
    // Row i, column modal_chars[i] (0-based equivalent of B[cbind(seq_len(I), modal_chars)])
    B_out[static_cast<std::size_t>(i) * static_cast<std::size_t>(F_chars) +
          static_cast<std::size_t>(modal_chars[i])] = beta_mode;
  }
}

// -----------------------------------------------------------------------------
// imitate_firm()
// Creates an entrant that imperfectly imitates an incumbent firm (Experiment 2).
// Mirrors imitate_firm(incumbent) in R/co_evolution_replication.R lines 107-129.
//
// Reference Semantics:
//   entrant.tables = incumbent.tables copies the F_chars std::shared_ptr handles,
//   so entrant and incumbent share the exact same mutable LookupTable objects.
//   Any unvisited bitstring evaluated by either firm is visible to both,
//   matching R's new.env(hash = TRUE) reference semantics 1:1.
//   This is safe because Gear 2 architectural innovation replaces firm.tables[f]
//   with a fresh std::make_shared<LookupTable>() ONLY for affected traits.
// -----------------------------------------------------------------------------
Firm imitate_firm(const Firm& incumbent, int F_chars, std::string& key_buf) {
  // Construct entrant firm
  Firm entrant;
  // Copy component count N_comp = ncol(incumbent$A) (R line 109)
  entrant.N = incumbent.N;
  // Draw random starting bitstring x_init in {0, 1}^N (R line 112: sample(0:1, N_comp, replace = TRUE))
  entrant.x.resize(entrant.N);
  for (int n = 0; n < entrant.N; ++n) {
    entrant.x[n] = draw_binary_bit();
  }
  // Value-copy sparse architecture (mirrors R's copy-on-modify A = incumbent$A, R line 117)
  entrant.poly_idx = incumbent.poly_idx;
  entrant.pleio = incumbent.pleio;
  // Share mutable lookup tables via shared_ptr copy (R line 119: tables = incumbent$tables)
  entrant.tables = incumbent.tables;
  // Initialize performance vector and fresh firm state (R lines 120-125)
  entrant.w.assign(F_chars, 0.0);
  entrant.resources = 0;
  entrant.zero_streak = 0;
  entrant.alive = true;
  entrant.last_beta.assign(F_chars, 1.0 / static_cast<double>(F_chars));
  entrant.attempts_cur = 0;
  // Evaluate performance on the shared landscape (R line 127: entrant$w <- eval_all_perf(entrant))
  eval_all_perf(entrant, F_chars, key_buf);
  // Return entrant (R line 128)
  return entrant;
}

// -----------------------------------------------------------------------------
// innovate_firm()
// Executes one period of innovation (Gear 1 component search, then Gear 2
// Altenberg architectural innovation) for a surviving firm.
// Mirrors innovate_firm(firm) in R/co_evolution_replication.R lines 133-210.
// -----------------------------------------------------------------------------
InnovateResult innovate_firm(Firm& firm, int F_chars, std::string& key_buf) {
  // Reference to firm's perceived customer preference weights (R line 135: beta_bar <- firm$last_beta)
  const std::vector<double>& beta_bar = firm.last_beta;

  // --- Step 1: Search direction (R lines 137-140) ---
  // Find maximum preference weight across all F_chars traits (R line 138: max_val <- max(beta_bar))
  double max_val = beta_bar[0];
  for (int f = 1; f < F_chars; ++f) {
    if (beta_bar[f] > max_val) {
      max_val = beta_bar[f];
    }
  }
  // Collect all traits tied for maximum within 1e-12 tolerance (R line 139: which(abs(beta_bar - max_val) < 1e-12))
  std::vector<int> top_f;
  top_f.reserve(F_chars);
  for (int f = 0; f < F_chars; ++f) {
    if (std::abs(beta_bar[f] - max_val) < 1e-12) {
      top_f.push_back(f);
    }
  }
  // Select focal trait f_star uniformly among tied maxima (R line 140: top_f[sample.int(length(top_f), 1L)])
  // RNG caveat: when top_f.size() > 1, floor(unif_rand() * k) has the exact same
  // uniform distribution as R 3.6+ sample.int(k, 1L) (R_unif_index), though trajectories differ.
  int f_star = top_f[0];
  if (top_f.size() > 1) {
    int pick = static_cast<int>(std::floor(R::unif_rand() * static_cast<double>(top_f.size())));
    // Clamp in case of the theoretical unif_rand() == 1.0 boundary
    if (pick >= static_cast<int>(top_f.size())) {
      pick = static_cast<int>(top_f.size()) - 1;
    }
    f_star = top_f[pick];
  }

  // --- Step 2: Gear 1 — Component innovation (R lines 142-162) ---
  // Greedy 1-bit local search over all components n in poly_idx[f_star] (R line 143)
  const std::vector<int>& poly_fstar = firm.poly_idx[f_star];
  // Baseline performance of focal trait f_star (R line 144: best_w <- firm$w[f_star])
  double best_w = firm.w[f_star];
  // Track index of best single-bit flip (-1 mirrors R's best_x <- NULL, R line 145)
  int best_n = -1;

  // Test flipping each component affecting f_star in ascending order (R lines 147-155)
  for (int n : poly_fstar) {
    // Flip bit n in place (mirrors x_cand <- firm$x; x_cand[n] <- 1L - x_cand[n], R lines 148-149)
    firm.x[n] ^= static_cast<std::uint8_t>(1);
    // Evaluate focal trait f_star under candidate bitstring (R line 150)
    const double w_cand = eval_char_perf(firm, f_star, firm.x, key_buf);
    // Restore bit n so firm.x remains unchanged for subsequent candidates
    firm.x[n] ^= static_cast<std::uint8_t>(1);
    // Strictly better improvement updates greedy best (R lines 151-154: if (w_cand > best_w))
    if (w_cand > best_w) {
      best_w = w_cand;
      best_n = n;
    }
  }

  // If component innovation succeeded, adopt winning bit flip and stop for this period (R lines 158-162)
  // Note: firm.attempts_cur is intentionally NOT reset on Gear 1 success (mirrors R lines 158-162).
  if (best_n != -1) {
    // Commit winning 1-bit flip (R line 159: firm$x <- best_x)
    firm.x[best_n] ^= static_cast<std::uint8_t>(1);
    // Re-evaluate all F_chars traits; f_star's winning key is already cached so only other affected traits draw RNG (R line 160)
    eval_all_perf(firm, F_chars, key_buf);
    // Return non-architectural result with NA_REAL attempts and new_pleio (R line 161)
    return InnovateResult{false, NA_REAL, NA_REAL};
  }

  // --- Step 3: Gear 2 — Architectural innovation (Altenberg constructional selection, R lines 164-209) ---
  // Compute current weighted product score sum(beta_bar * firm$w) (R line 166)
  double old_score = 0.0;
  for (int f = 0; f < F_chars; ++f) {
    old_score += beta_bar[f] * firm.w[f];
  }

  // Scratch buffers reused across Gear 2 while-loop iterations
  std::vector<int> new_col(F_chars);
  std::vector<int> affected;
  affected.reserve(F_chars);
  std::vector<double> w_new(F_chars);

  // Attempt architectural innovations while resources > 0, stopping at first success (R line 168)
  while (firm.resources > 0) {
    // Spend 1 unit of resources and increment persistent attempt counter (R lines 169-170)
    firm.resources -= 1;
    firm.attempts_cur += 1;

    // Draw pleiotropy column: call R::rbinom(1.0, 0.5) for all F_chars before forcing f_star = 1
    // to match R's exact RNG consumption (R lines 173-174: rbinom(F_chars, 1L, 0.5); new_col[f_star] <- 1L)
    for (int f = 0; f < F_chars; ++f) {
      new_col[f] = static_cast<int>(R::rbinom(1.0, 0.5));
    }
    new_col[f_star] = 1;

    // Collect ascending indices of affected traits (R line 175: affected <- which(new_col == 1L))
    affected.clear();
    for (int f = 0; f < F_chars; ++f) {
      if (new_col[f] == 1) {
        affected.push_back(f);
      }
    }

    // Copy current performance vector and redraw ONLY affected traits (R lines 178-179)
    w_new = firm.w;
    for (int f : affected) {
      w_new[f] = R::unif_rand();
    }

    // Compute candidate weighted score sum(beta_bar * w_new) (R line 180)
    double new_score = 0.0;
    for (int f = 0; f < F_chars; ++f) {
      new_score += beta_bar[f] * w_new[f];
    }

    // Accept new component iff candidate score strictly exceeds old_score (R line 182)
    if (new_score > old_score) {
      // Draw initial binary allele for the new component (R line 184: new_bit <- sample(0:1, 1))
      const std::uint8_t new_bit = draw_binary_bit();
      // Index of the newly appended component (0-based, equals old firm.N)
      const int new_comp_idx = firm.N;
      // Expand component count, bitstring x, and pleiotropy vector (R lines 185-186)
      firm.N += 1;
      firm.x.push_back(new_bit);
      const int new_pleio_val = static_cast<int>(affected.size());
      firm.pleio.push_back(new_pleio_val);

      // Update sparse architecture and allocate fresh LookupTables ONLY for affected traits (R lines 188-194)
      // Unaffected traits retain their existing shared_ptr tables (valid because poly_idx[f] is unchanged).
      for (int f : affected) {
        // Append new component index to poly_idx[f] (preserves ascending order)
        firm.poly_idx[f].push_back(new_comp_idx);
        // Allocate a brand-new lookup table (R line 189: new.env(hash = TRUE, parent = emptyenv()))
        auto fresh_tbl = std::make_shared<LookupTable>();
        // Construct key_f for firm.x restricted to updated poly_idx[f] (R lines 190-191)
        const std::vector<int>& poly_f = firm.poly_idx[f];
        const std::size_t k_len = poly_f.size();
        key_buf.resize(k_len);
        for (std::size_t i = 0; i < k_len; ++i) {
          key_buf[i] = static_cast<char>('0' + firm.x[poly_f[i]]);
        }
        // Seed fresh table with accepted performance w_new[f] (R line 192: assign(key_f, w_new[f], envir = env_f))
        fresh_tbl->emplace(key_buf, w_new[f]);
        // Replace firm's table handle for trait f without mutating parent/sibling tables (R line 193)
        firm.tables[f] = std::move(fresh_tbl);
      }
      // Commit accepted performance vector (R line 195: firm$w <- w_new)
      firm.w = w_new;

      // Record total cumulative attempts since last Gear 2 success and reset counter to 0 (R lines 197-198)
      const double attempts_needed = static_cast<double>(firm.attempts_cur);
      firm.attempts_cur = 0;

      // Return Gear 2 success metrics (R lines 200-205)
      return InnovateResult{true, attempts_needed, static_cast<double>(new_pleio_val)};
    }
  }

  // Resources exhausted without Gear 2 success; attempts_cur persists to next period (R line 209)
  return InnovateResult{false, NA_REAL, NA_REAL};
}

// -----------------------------------------------------------------------------
// run_simulation_core()
// Executes a single replication of the co-evolution model for T_periods,
// writing period metrics directly into pre-allocated OutputBuffers starting at
// row_offset.
// Mirrors run_simulation() in R/co_evolution_replication.R lines 213-322.
// -----------------------------------------------------------------------------
void run_simulation_core(
    int T_periods,
    const double* beta_schedule,
    bool allow_entry,
    int n_entrants,
    int F_chars,
    R_xlen_t row_offset,
    OutputBuffers& out
) {
  // Number of consumers I_cons = 10 * F_chars (R line 218)
  const int I_cons = 10 * F_chars;

  // Reusable string buffer for all NK lookup keys in this replication
  std::string key_buf;
  key_buf.reserve(static_cast<std::size_t>(1 + T_periods));

  // Initialize consumers: fixed minimum utility thresholds W^i ~ U(0, 1) (R line 221: runif(I_cons))
  std::vector<double> W_thresh(I_cons);
  for (int i = 0; i < I_cons; ++i) {
    W_thresh[i] = R::unif_rand();
  }

  // Deterministic modal traits cycling 0 .. F_chars - 1 (0-based mirror of R line 222: rep(seq_len(F_chars), length.out = I_cons))
  std::vector<int> modal_chars(I_cons);
  for (int i = 0; i < I_cons; ++i) {
    modal_chars[i] = i % F_chars;
  }

  // Initialize F_chars incumbent firms (R line 225: lapply(seq_len(F_chars), function(j) init_firm(F_chars)))
  std::vector<Firm> firms;
  firms.reserve(static_cast<std::size_t>(
      allow_entry ? (F_chars + T_periods * n_entrants) : F_chars
  ));
  for (int j = 0; j < F_chars; ++j) {
    firms.push_back(init_firm(F_chars, key_buf));
  }

  // Reusable per-period scratch buffers
  std::vector<double> B(static_cast<std::size_t>(I_cons) * static_cast<std::size_t>(F_chars));
  std::vector<int> alive_idx;
  std::vector<int> surv_idx;
  std::vector<double> u_row;
  std::vector<int> sales;
  std::vector<double> beta_sum;

  // Main simulation loop over periods t = 0 .. T_periods - 1 (R line 239: for (t in seq_len(T_periods)))
  for (int t = 0; t < T_periods; ++t) {
    // --- Step 1: Consumer preference weights for period t (R line 241) ---
    build_beta_matrix(modal_chars, beta_schedule[t], F_chars, B);

    // Identify active firms (R lines 244-245)
    alive_idx.clear();
    const int n_total_firms = static_cast<int>(firms.size());
    for (int idx = 0; idx < n_total_firms; ++idx) {
      if (firms[idx].alive) {
        alive_idx.push_back(idx);
      }
    }
    // If all firms have exited, terminate early (remaining rows stay NA_REAL, R line 245)
    if (alive_idx.empty()) {
      break;
    }

    const int J_alive = static_cast<int>(alive_idx.size());

    // --- Step 2: Market selection (R lines 247-260) ---
    // Prepare per-firm sales tallies and buyer preference sums for period t
    u_row.resize(J_alive);
    sales.assign(J_alive, 0);
    beta_sum.assign(static_cast<std::size_t>(J_alive) * static_cast<std::size_t>(F_chars), 0.0);

    // Evaluate each consumer i = 0 .. I_cons - 1
    for (int i = 0; i < I_cons; ++i) {
      const double* b_row = &B[static_cast<std::size_t>(i) * static_cast<std::size_t>(F_chars)];

      // Pass 1: compute utility U[i, k] = sum_f B[i, f] * w_k[f] for each active firm k
      // and track exact row maximum (mirrors U_mat <- B %*% W_prod, R line 249).
      // Floating-point caveat: scalar inner product may differ by ~1e-16 ULP from R's BLAS dgemm.
      double row_max = -1.0; // Utilities are in [0, 1], so -1.0 is strictly below any valid utility
      for (int k = 0; k < J_alive; ++k) {
        const std::vector<double>& w_k = firms[alive_idx[k]].w;
        double u_ik = 0.0;
        for (int f = 0; f < F_chars; ++f) {
          u_ik += b_row[f] * w_k[f];
        }
        u_row[k] = u_ik;
        if (k == 0 || u_ik > row_max) {
          row_max = u_ik;
        }
      }

      // Pass 2: base R max.col(U_mat, ties.method = "random") parity (R line 251).
      // Base R's src/appl/maxcol.c uses a relative tolerance of 1e-5 for random tie-breaking.
      // Any firm k with |u_row[k] - row_max| <= 1e-5 * max(|row_max|, |u_row[k]|) is treated as
      // tied for maximum; reservoir sampling via R::unif_rand() selects uniformly among all ties.
      int chosen_k = 0;
      int n_ties = 0;
      const double abs_row_max = std::abs(row_max);
      for (int k = 0; k < J_alive; ++k) {
        const double tol = 1e-5 * std::max(abs_row_max, std::abs(u_row[k]));
        if (std::abs(u_row[k] - row_max) <= tol) {
          ++n_ties;
          // First tied firm is taken deterministically; subsequent m-th tie replaces with prob 1/m
          if (n_ties == 1 || (R::unif_rand() * static_cast<double>(n_ties) < 1.0)) {
            chosen_k = k;
          }
        }
      }

      // Retrieve realized utility of chosen firm (R line 252: best_val <- U_mat[cbind(seq_len(I_cons), best_pos)])
      const double best_val_i = u_row[chosen_k];

      // Consumer buys iff realized utility meets or exceeds minimum threshold W_thresh[i] (R line 253)
      if (best_val_i >= W_thresh[i]) {
        // Increment unit sales for chosen active firm (R lines 256-260)
        sales[chosen_k] += 1;
        // Accumulate buyer's preference vector for Step 3 colMeans(B[cust_k, , drop = FALSE]) (R line 271)
        double* b_acc = &beta_sum[static_cast<std::size_t>(chosen_k) * static_cast<std::size_t>(F_chars)];
        for (int f = 0; f < F_chars; ++f) {
          b_acc[f] += b_row[f];
        }
      }
    }

    // --- Step 3: Update resources, customer preferences, and bankruptcy (R lines 262-278) ---
    int total_sales = 0;
    int max_sales = 0;
    for (int k = 0; k < J_alive; ++k) {
      const int idx = alive_idx[k];
      const int s_k = sales[k];
      // Track total and leader sales across active firms for leader_share and Entry
      total_sales += s_k;
      if (s_k > max_sales) {
        max_sales = s_k;
      }
      // Add current period sales to firm's cumulative resources (R line 266)
      firms[idx].resources += s_k;

      if (s_k > 0) {
        // Reset consecutive zero-sales streak (R line 269)
        firms[idx].zero_streak = 0;
        // Update firm's last_beta to mean preference of this period's customers (R line 271)
        // Floating-point caveat: double accumulation may differ by ~1e-16 ULP from R's 80-bit LDOUBLE colMeans.
        const double* b_acc = &beta_sum[static_cast<std::size_t>(k) * static_cast<std::size_t>(F_chars)];
        const double denom = static_cast<double>(s_k);
        for (int f = 0; f < F_chars; ++f) {
          firms[idx].last_beta[f] = b_acc[f] / denom;
        }
      } else {
        // Increment zero-sales streak; bankrupt firm upon reaching 3 consecutive zero-sales periods (R lines 273-276)
        firms[idx].zero_streak += 1;
        if (firms[idx].zero_streak >= 3) {
          firms[idx].alive = false;
        }
      }
    }

    // --- Record surviving firms & pre-innovation / pre-entry metrics (R lines 280-290) ---
    surv_idx.clear();
    for (int idx = 0; idx < n_total_firms; ++idx) {
      if (firms[idx].alive) {
        surv_idx.push_back(idx);
      }
    }
    const int n_surv = static_cast<int>(surv_idx.size());
    const R_xlen_t out_idx = row_offset + static_cast<R_xlen_t>(t);

    if (n_surv > 0) {
      // Accumulate modularity, resources, and component count across surviving firms (R lines 285-288)
      double sum_mod = 0.0;
      double sum_res = 0.0;
      double sum_comp = 0.0;
      for (int idx : surv_idx) {
        sum_mod += calc_modularity(firms[idx], F_chars);
        sum_res += static_cast<double>(firms[idx].resources);
        sum_comp += static_cast<double>(firms[idx].N);
      }
      const double denom_surv = static_cast<double>(n_surv);
      out.n_firms[out_idx] = denom_surv;
      out.modularity[out_idx] = sum_mod / denom_surv;
      out.resources[out_idx] = sum_res / denom_surv;
      out.components[out_idx] = sum_comp / denom_surv;
      // Market leader share (%): 100 * max(sales) / sum(sales), or 0.0 if n_surv > 0 && sum(sales) == 0 (R line 289)
      out.leader_share[out_idx] = (total_sales > 0)
          ? (100.0 * static_cast<double>(max_sales) / static_cast<double>(total_sales))
          : 0.0;
    }
    // Note: if n_surv == 0, all metrics for period t remain at their initialized NA_REAL values (R lines 284-290).

    // --- Step 4: Firm innovation step (R lines 292-308) ---
    double att_sum = 0.0;
    double pleio_sum = 0.0;
    int arch_count = 0;

    // Run innovation for each surviving firm in ascending firm index order (R lines 296-303)
    for (int idx : surv_idx) {
      const InnovateResult res = innovate_firm(firms[idx], F_chars, key_buf);
      if (res.arch_success) {
        att_sum += res.attempts;
        pleio_sum += res.new_pleio;
        arch_count += 1;
      }
    }

    // Record period mean attempts & pleiotropy only if at least one Gear 2 innovation succeeded (R lines 305-308)
    if (arch_count > 0) {
      const double denom_arch = static_cast<double>(arch_count);
      out.attempts[out_idx] = att_sum / denom_arch;
      out.new_pleio[out_idx] = pleio_sum / denom_arch;
    }

    // --- Step 5: Entry via imperfect imitation (Experiment 2, R lines 310-318) ---
    if (allow_entry && total_sales > 0 && n_entrants > 0) {
      for (int e = 0; e < n_entrants; ++e) {
        // Draw parent_pos proportional to sales[k] / total_sales via inverse-CDF on integer cumulative sales
        // (R line 314: sample(seq_along(alive_idx), size = 1L, prob = probs)).
        // RNG caveat: Base R's ProbSampleReplace sorts probabilities descending before inverse-CDF,
        // so individual trajectories differ while the categorical distribution is identical.
        const double target = R::unif_rand() * static_cast<double>(total_sales);
        int cum_sales = 0;
        int parent_pos = -1;
        for (int k = 0; k < J_alive; ++k) {
          // Skip zero-sales firms so they can never be chosen even when target == 0.0
          if (sales[k] > 0) {
            cum_sales += sales[k];
            if (target < static_cast<double>(cum_sales)) {
              parent_pos = k;
              break;
            }
          }
        }
        // Fallback for theoretical unif_rand() == 1.0 boundary: pick last positive-sales firm
        if (parent_pos < 0) {
          for (int k = J_alive - 1; k >= 0; --k) {
            if (sales[k] > 0) {
              parent_pos = k;
              break;
            }
          }
        }
        // Map active position back to firms vector index (R line 315)
        const int parent_idx = alive_idx[parent_pos];
        // CRITICAL C++ safety: construct entrant BEFORE push_back so vector reallocation cannot
        // invalidate the const Firm& incumbent reference inside imitate_firm() (R line 316).
        Firm entrant = imitate_firm(firms[parent_idx], F_chars, key_buf);
        firms.push_back(std::move(entrant));
      }
    }
  }
}

} // anonymous namespace

// =============================================================================
// Exported Rcpp Entry Point 1: run_simulation_cpp()
// 1:1 mirror of R's run_simulation() for single-replication runs & verification.
// Returns an 8-column DataFrame with T_periods rows:
//   t (int), n_firms, modularity, resources, components, leader_share,
//   attempts, new_pleio (all double, NA_REAL default).
// =============================================================================
// [[Rcpp::export]]
Rcpp::DataFrame run_simulation_cpp(
    int T_periods = 30,
    Rcpp::Nullable<Rcpp::NumericVector> beta_schedule = R_NilValue,
    bool allow_entry = false,
    int n_entrants = 3,
    int F_chars = 7
) {
  // Validate scalar parameters
  if (T_periods <= 0) {
    Rcpp::stop("T_periods must be > 0.");
  }
  if (F_chars < 2) {
    Rcpp::stop("F_chars must be >= 2.");
  }
  if (n_entrants < 0) {
    Rcpp::stop("n_entrants must be >= 0.");
  }

  // Resolve beta_schedule: NULL or empty vector defaults to rep(0.5, T_periods);
  // otherwise require length == T_periods. Keep sched_vec in function scope so
  // sched_ptr = sched_vec.begin() remains valid across run_simulation_core().
  std::vector<double> default_schedule;
  Rcpp::NumericVector sched_vec;
  const double* sched_ptr = nullptr;
  if (beta_schedule.isNull()) {
    default_schedule.assign(static_cast<std::size_t>(T_periods), 0.5);
    sched_ptr = default_schedule.data();
  } else {
    sched_vec = Rcpp::NumericVector(beta_schedule.get());
    if (sched_vec.size() == 0) {
      default_schedule.assign(static_cast<std::size_t>(T_periods), 0.5);
      sched_ptr = default_schedule.data();
    } else {
      if (sched_vec.size() != T_periods) {
        Rcpp::stop("beta_schedule length must equal T_periods.");
      }
      sched_ptr = sched_vec.begin();
    }
  }

  // Pre-allocate output columns (all numeric metrics default to NA_REAL, R lines 228-237)
  Rcpp::IntegerVector col_t(T_periods);
  Rcpp::NumericVector col_n_firms(T_periods, NA_REAL);
  Rcpp::NumericVector col_modularity(T_periods, NA_REAL);
  Rcpp::NumericVector col_resources(T_periods, NA_REAL);
  Rcpp::NumericVector col_components(T_periods, NA_REAL);
  Rcpp::NumericVector col_leader_share(T_periods, NA_REAL);
  Rcpp::NumericVector col_attempts(T_periods, NA_REAL);
  Rcpp::NumericVector col_new_pleio(T_periods, NA_REAL);

  // Fill 1-based period column t = 1 .. T_periods (R line 229)
  for (int t = 0; t < T_periods; ++t) {
    col_t[t] = t + 1;
  }

  // Bind raw pointers to pre-allocated output columns
  OutputBuffers out{
      col_n_firms.begin(),
      col_modularity.begin(),
      col_resources.begin(),
      col_components.begin(),
      col_leader_share.begin(),
      col_attempts.begin(),
      col_new_pleio.begin()
  };

  // Run single replication writing into row_offset = 0
  run_simulation_core(T_periods, sched_ptr, allow_entry, n_entrants, F_chars, 0, out);

  // Return DataFrame with exact column names and order matching R/co_evolution_replication.R lines 228-237
  return Rcpp::DataFrame::create(
      Rcpp::Named("t") = col_t,
      Rcpp::Named("n_firms") = col_n_firms,
      Rcpp::Named("modularity") = col_modularity,
      Rcpp::Named("resources") = col_resources,
      Rcpp::Named("components") = col_components,
      Rcpp::Named("leader_share") = col_leader_share,
      Rcpp::Named("attempts") = col_attempts,
      Rcpp::Named("new_pleio") = col_new_pleio
  );
}

// =============================================================================
// Exported Rcpp Entry Point 2: run_simulation_batch_cpp()
// Batched-replication runner for {targets} + crew dynamic chunks.
// Runs n_reps independent replications labeled rep_start .. rep_start + n_reps - 1
// in a single C++ call, checking Rcpp::checkUserInterrupt() periodically.
// Returns a 9-column DataFrame with n_reps * T_periods rows:
//   rep (int), t (int), n_firms, modularity, resources, components,
//   leader_share, attempts, new_pleio (all double, NA_REAL default).
// =============================================================================
// [[Rcpp::export]]
Rcpp::DataFrame run_simulation_batch_cpp(
    int n_reps,
    int rep_start,
    int T_periods,
    Rcpp::NumericVector beta_schedule,
    bool allow_entry = false,
    int n_entrants = 3,
    int F_chars = 7
) {
  // Validate batch and simulation parameters
  if (n_reps <= 0) {
    Rcpp::stop("n_reps must be > 0.");
  }
  if (T_periods <= 0) {
    Rcpp::stop("T_periods must be > 0.");
  }
  if (F_chars < 2) {
    Rcpp::stop("F_chars must be >= 2.");
  }
  if (n_entrants < 0) {
    Rcpp::stop("n_entrants must be >= 0.");
  }
  if (beta_schedule.size() != T_periods) {
    Rcpp::stop("beta_schedule length must equal T_periods.");
  }

  // Total number of output rows across the batch (use R_xlen_t to avoid 32-bit overflow)
  const R_xlen_t total_rows =
      static_cast<R_xlen_t>(n_reps) * static_cast<R_xlen_t>(T_periods);

  // Pre-allocate all 9 output columns once for the entire batch
  Rcpp::IntegerVector col_rep(total_rows);
  Rcpp::IntegerVector col_t(total_rows);
  Rcpp::NumericVector col_n_firms(total_rows, NA_REAL);
  Rcpp::NumericVector col_modularity(total_rows, NA_REAL);
  Rcpp::NumericVector col_resources(total_rows, NA_REAL);
  Rcpp::NumericVector col_components(total_rows, NA_REAL);
  Rcpp::NumericVector col_leader_share(total_rows, NA_REAL);
  Rcpp::NumericVector col_attempts(total_rows, NA_REAL);
  Rcpp::NumericVector col_new_pleio(total_rows, NA_REAL);

  // Bind raw pointers to pre-allocated metric columns
  OutputBuffers out{
      col_n_firms.begin(),
      col_modularity.begin(),
      col_resources.begin(),
      col_components.begin(),
      col_leader_share.begin(),
      col_attempts.begin(),
      col_new_pleio.begin()
  };

  // Pointer to period-level beta schedule
  const double* sched_ptr = beta_schedule.begin();
  int* rep_ptr = col_rep.begin();
  int* t_ptr = col_t.begin();

  // Execute n_reps replications sequentially in C++
  for (int r = 0; r < n_reps; ++r) {
    // Allow responsive cancellation from R every 64 replications
    if ((r & 63) == 0) {
      Rcpp::checkUserInterrupt();
    }

    // Compute starting row index and 1-based replication ID
    const R_xlen_t row_offset =
        static_cast<R_xlen_t>(r) * static_cast<R_xlen_t>(T_periods);
    const int rep_id = rep_start + r;

    // Populate rep and t columns for this replication slice
    for (int t = 0; t < T_periods; ++t) {
      rep_ptr[row_offset + static_cast<R_xlen_t>(t)] = rep_id;
      t_ptr[row_offset + static_cast<R_xlen_t>(t)] = t + 1;
    }

    // Run replication r writing directly into [row_offset, row_offset + T_periods)
    run_simulation_core(T_periods, sched_ptr, allow_entry, n_entrants, F_chars, row_offset, out);
  }

  // Return DataFrame with rep followed by the exact 8 columns of run_simulation_cpp()
  return Rcpp::DataFrame::create(
      Rcpp::Named("rep") = col_rep,
      Rcpp::Named("t") = col_t,
      Rcpp::Named("n_firms") = col_n_firms,
      Rcpp::Named("modularity") = col_modularity,
      Rcpp::Named("resources") = col_resources,
      Rcpp::Named("components") = col_components,
      Rcpp::Named("leader_share") = col_leader_share,
      Rcpp::Named("attempts") = col_attempts,
      Rcpp::Named("new_pleio") = col_new_pleio
  );
}
