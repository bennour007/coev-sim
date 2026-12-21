// =============================================================================
// src/coev_engine.cpp
// C++ port of run_world() (R/core_engine.R) with the S1, S2 and S3 extensions
//
// The R core is the reference. This file must reproduce it bit for bit on the
// same seed: same draws on the same five L'Ecuyer streams, same order, same
// floating-point operations. tests/test_fast.R enforces this with identical().
// Two options are off unless asked for: the exit pool output (config element
// "exit_pool") and the M-3 frozen start (config element m3_freeze_init_1bit).
// Where R sums in extended precision (sum, mean, colMeans) so does this file.
// =============================================================================
#include <Rcpp.h>
#include <R_ext/BLAS.h>
#include <R_ext/Utils.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#ifndef FCONE
#define FCONE
#endif

using Rcpp::List;
typedef std::vector<double> dvec;
typedef std::vector<int> ivec;

namespace {

// ---- Random streams: R's L'Ecuyer-CMRG generator with rejection sampling ----

struct Stream {
  int s[6];
  int count = 0;

  double unif_rand() {
    const int64_t m1 = 4294967087LL, m2 = 4294944443LL;
    int64_t p1 = (1403580LL * (unsigned int)s[1] - 810728LL * (unsigned int)s[0]) % m1;
    if (p1 < 0) p1 += m1;
    s[0] = s[1]; s[1] = s[2]; s[2] = (int)(uint32_t)p1;
    int64_t p2 = (527612LL * (unsigned int)s[5] - 1370589LL * (unsigned int)s[3]) % m2;
    if (p2 < 0) p2 += m2;
    s[3] = s[4]; s[4] = s[5]; s[5] = (int)(uint32_t)p2;
    return (double)((p1 > p2) ? (p1 - p2) : (p1 - p2 + m1)) * 2.328306549295727688e-10;
  }
  // runif(1)
  double runif() {
    double u;
    do { u = unif_rand(); } while (u <= 0 || u >= 1);
    return u;
  }
  // sample.int(n, 1), returned 0-based
  int index(int n) {
    if (n <= 0) return 0;
    int bits = (int)std::ceil(std::log2((double)n));
    double dv;
    do {
      int_least64_t v = 0;
      for (int k = 0; k <= bits; k += 16) {
        int v1 = (int)std::floor(unif_rand() * 65536);
        v = 65536 * v + v1;
      }
      if (bits < 64) v &= ((int_least64_t)1 << bits) - 1;
      dv = (double)v;
    } while ((double)n <= dv);
    return (int)dv;
  }
  // rbinom(1, size = 1, prob = 0.5)
  int coin() { return unif_rand() < 0.5 ? 0 : 1; }
  // sample.int(n, 1, replace = TRUE, prob = p), returned 0-based
  int weighted(dvec p) {
    int n = (int)p.size();
    double sum = 0.0;
    for (double v : p) sum += v;
    for (double &v : p) v /= sum;
    ivec perm(n);
    for (int i = 0; i < n; i++) perm[i] = i + 1;
    revsort(p.data(), perm.data(), n);
    for (int i = 1; i < n; i++) p[i] += p[i - 1];
    double u = unif_rand();
    int j = 0;
    for (; j < n - 1; j++) if (u <= p[j]) break;
    return perm[j] - 1;
  }
};

enum { INIT = 0, NOISE = 1, ADD = 2, COOPT = 3, ENTRY = 4 };

// ---- Arithmetic matching R's internals ----

double r_mean(const dvec &x) {
  long double s = 0.0L, t = 0.0L;
  for (double v : x) s += v;
  s /= (long double)x.size();
  for (double v : x) t += (v - s);
  s += t / (long double)x.size();
  return (double)s;
}
double r_mean_int(const ivec &x) {
  long double s = 0.0L;
  for (int v : x) s += v;
  return (double)(s / (long double)x.size());
}
double weighted_score(const dvec &b, const dvec &w) {
  long double s = 0.0L;
  for (size_t f = 0; f < b.size(); f++) { double p = b[f] * w[f]; s += p; }
  return (double)s;
}
double round12(double x) { return Rf_fround(x, 12.0); }

// rank(round(sign * x, 12)), ties "average" or "min". Values further apart than
// 2e-12 cannot round to the same number, so rounding is only done when needed.
void rank_rounded(const double *x, int n, bool decreasing, bool average, double *out, ivec &ord) {
  ord.resize(n);
  for (int i = 0; i < n; i++) ord[i] = i;
  std::sort(ord.begin(), ord.end(), [&](int a, int b) {
    return decreasing ? x[a] > x[b] : x[a] < x[b];
  });
  int i = 0;
  while (i < n) {
    int j = i;
    while (j + 1 < n) {
      double a = x[ord[j]], b = x[ord[j + 1]];
      if (a == b || (std::fabs(a - b) <= 2e-12 && round12(a) == round12(b))) j++;
      else break;
    }
    double r = average ? (i + j + 2) / 2.0 : i + 1;
    for (int k = i; k <= j; k++) out[ord[k]] = r;
    i = j + 1;
  }
}

// ---- Firms ----

typedef std::unordered_map<std::string, double> Table;

struct Firm {
  int id, birth_t, exit_t = NA_INTEGER, parent_id = NA_INTEGER;
  std::vector<ivec> A;                       // A[g][f]: component g affects f
  ivec x;
  std::vector<std::shared_ptr<Table>> tables; // shared between parent and entrant
  dvec w, last_beta;
  int resources = 0, min_resources = 0, zero_streak = 0;
  bool alive = true, ever_sold = false;
  double p_c = 0.0;
  int attempts_cur = 0, cum_paid = 0, cum_sales = 0;

  std::string key(int f) const {
    std::string k;
    for (size_t g = 0; g < A.size(); g++) if (A[g][f]) k.push_back(x[g] ? '1' : '0');
    return k;
  }
  double eval(int f, Stream &rng) {
    std::string k = key(f);
    auto it = tables[f]->find(k);
    if (it != tables[f]->end()) return it->second;
    double v = rng.runif();
    tables[f]->emplace(std::move(k), v);
    return v;
  }
  void reset_table(int f, double v) {
    tables[f] = std::make_shared<Table>();
    tables[f]->emplace(key(f), v);
    w[f] = v;
  }
  double modularity() const {
    long double s = 0.0L;
    double lf = std::log((double)w.size());
    for (const ivec &col : A) {
      int p = 0;
      for (int a : col) p += a;
      s += std::log((double)p) / lf;
    }
    return 1.0 - (double)s / (double)A.size();
  }
};

struct Config {
  int F, I, J0, T, n_entrants, exit_threshold, D;
  double mu, theta, fixed_p_c;
  bool mixed, entry, observer, noise_on, inherit;
  dvec beta_schedule;
};

struct InnoResult {
  int comp = 0, paid = 0, add_tries = 0, add_acc = 0, co_tries = 0, co_acc = 0;
  bool arch = false;
  int att_unc = NA_INTEGER, att_win = NA_INTEGER, new_pleio = NA_INTEGER;
};

// ---- Step 4: innovation search of one firm ----

bool attempt_addition(Firm &fm, int fs, Stream &rng, int &new_pleio) {
  int F = (int)fm.w.size();
  rng.count++;
  double old_score = weighted_score(fm.last_beta, fm.w);
  ivec a(F, 0);
  a[fs] = 1;
  for (int f = 0; f < F; f++) if (f != fs) a[f] = rng.coin();
  dvec w_new = fm.w;
  int pleio = 0;
  for (int f = 0; f < F; f++) if (a[f]) { w_new[f] = rng.runif(); pleio++; }
  if (!(weighted_score(fm.last_beta, w_new) > old_score)) return false;
  int bit = rng.index(2);
  fm.A.push_back(a);
  fm.x.push_back(bit);
  for (int f = 0; f < F; f++) if (a[f]) fm.reset_table(f, w_new[f]);
  new_pleio = pleio;
  return true;
}

// Returns true if the try was a co-option; `accepted` and `new_pleio` are set
bool attempt_coopt(Firm &fm, int fs, double theta, Stream &rng, bool &accepted, int &new_pleio) {
  if (fm.p_c <= 0) return false;
  ivec C;
  for (size_t g = 0; g < fm.A.size(); g++) {
    if (fm.A[g][fs]) continue;
    double mb = 0.0;
    for (size_t f = 0; f < fm.w.size(); f++) if (fm.A[g][f]) mb = std::max(mb, fm.last_beta[f]);
    if (mb < theta - 1e-12) C.push_back((int)g);
  }
  if (C.empty()) return false;
  rng.count++;
  if (!(rng.runif() < fm.p_c)) return false;
  int g = C[rng.index((int)C.size())];
  double w_new = rng.runif();
  accepted = w_new > fm.w[fs];
  if (accepted) {
    fm.A[g][fs] = 1;
    fm.reset_table(fs, w_new);
    new_pleio = 0;
    for (int a : fm.A[g]) new_pleio += a;
  }
  return true;
}

InnoResult innovate(Firm &fm, const Config &cfg, Stream *rng) {
  InnoResult r;
  Stream &add = rng[ADD];
  int F = cfg.F;

  // Target characteristic f*
  double max_b = *std::max_element(fm.last_beta.begin(), fm.last_beta.end());
  ivec top;
  for (int f = 0; f < F; f++) if (fm.last_beta[f] >= max_b - 1e-12) top.push_back(f);
  int fs = top[0];
  if (top.size() > 1) { add.count++; fs = top[add.index((int)top.size())]; }

  // Free 1-bit component search
  add.count++;
  ivec poly;
  for (size_t g = 0; g < fm.A.size(); g++) if (fm.A[g][fs]) poly.push_back((int)g);
  dvec cand(poly.size());
  for (size_t m = 0; m < poly.size(); m++) {
    int &bit = fm.x[poly[m]];
    bit = 1 - bit;
    cand[m] = fm.eval(fs, add);
    bit = 1 - bit;
  }
  double best = R_NegInf;
  for (double c : cand) if (c > fm.w[fs] && c > best) best = c;
  if (best > R_NegInf) {
    ivec set;
    for (size_t m = 0; m < poly.size(); m++)
      if (cand[m] > fm.w[fs] && cand[m] >= best - 1e-12) set.push_back((int)m);
    int m = set.size() == 1 ? set[0] : set[add.index((int)set.size())];
    int g = poly[m];
    fm.x[g] = 1 - fm.x[g];
    for (int f = 0; f < F; f++) if (fm.A[g][f]) fm.w[f] = fm.eval(f, add);
    r.comp = 1;
    return r;
  }

  // Paid architectural search (S2, D-4 revised 2026-12-21): tries are paid
  // while R > 0; at R <= 0 one try on credit per period, never below -D
  bool credit_used = false;
  while (true) {
    if (fm.resources <= 0) {
      if (credit_used || fm.resources <= -cfg.D) break;
      credit_used = true;
    }
    fm.resources--;
    fm.min_resources = std::min(fm.min_resources, fm.resources);
    fm.attempts_cur++;
    fm.cum_paid++;
    r.paid++;
    bool acc = false;
    int np = NA_INTEGER;
    if (attempt_coopt(fm, fs, cfg.theta, rng[COOPT], acc, np)) {
      r.co_tries++;
      if (acc) r.co_acc = 1;
    } else {
      acc = attempt_addition(fm, fs, add, np);
      r.add_tries++;
      if (acc) r.add_acc = 1;
    }
    if (acc) {
      r.arch = true;
      r.att_unc = fm.attempts_cur;
      r.att_win = r.paid;
      r.new_pleio = np;
      fm.attempts_cur = 0;
      break;
    }
  }
  return r;
}

// ---- Observer (R/core_observer.R), zero random numbers ----

struct FirmObs {
  int seen = 0, birth_t = NA_INTEGER, initial_t = NA_INTEGER;
  double initial_W = NA_REAL, initial_borda = NA_REAL, initial_nb = NA_REAL;
  int initial_gr = NA_INTEGER, initial_nr = NA_INTEGER;
  double peak_W = R_NegInf, peak_borda = R_PosInf, peak_nb = R_PosInf;
  int peak_gr = NA_INTEGER, peak_nr = NA_INTEGER;
  double last_W = NA_REAL, last_borda = NA_REAL, last_nb = NA_REAL;
  int last_gr = NA_INTEGER, last_nr = NA_INTEGER;
  int ever_beat = 0, ever_topq = 0, ever_r1_gen = 0, ever_r1_niche = 0;
  int exited = 0, exit_t = NA_INTEGER, exit_n = NA_INTEGER;
  double exit_W = NA_REAL, exit_borda = NA_REAL, exit_nb = NA_REAL;
  int exit_gr = NA_INTEGER, exit_nr = NA_INTEGER;
  int beat_exit = 0, topq_exit = 0, ks_exit = 0, ks_ever = 0;
  double sh0 = 0, sh1 = 0, sh2 = 0;
};

struct Observer {
  std::vector<FirmObs> f;
  double max_hist = R_NegInf;
  ivec leader, n_exits, n_ks;
  // Exit pool for the random-exit benchmark: firms that could have exited at t
  // (on the market for at least `thr` periods) and how many were ever superior
  ivec n_elig, n_elig_sup;
  int thr = 0;
  dvec trail, leader_W, max_alive, max_hist_t, gap, regret, mean_pc;
  std::vector<SEXP> dummy;
  List surv_ids, surv_W_rank, surv_borda_rank;

  explicit Observer(int T)
    : leader(T, NA_INTEGER), n_exits(T, 0), n_ks(T, 0), trail(T, NA_REAL), leader_W(T, NA_REAL),
      max_alive(T, NA_REAL), max_hist_t(T, NA_REAL), gap(T, NA_REAL), regret(T, NA_REAL),
      mean_pc(T, NA_REAL), surv_ids(T), surv_W_rank(T), surv_borda_rank(T) {}

  void shift_shares(size_t n_total) {
    if (f.size() < n_total) f.resize(n_total);
    for (FirmObs &o : f) { o.sh2 = o.sh1; o.sh1 = o.sh0; o.sh0 = 0.0; }
  }

  void step(int t, const std::vector<Firm> &firms, const ivec &alive, const ivec &surv,
            const ivec &exited, const ivec &sales, const dvec &W, const dvec &Wp,
            const ivec &modal, const dvec &B, int I, int F) {
    shift_shares(firms.size());
    int J = (int)alive.size(), ti = t - 1;
    if (J == 0) { surv_ids[ti] = Rcpp::IntegerVector(0); return; }
    int tot = 0;
    for (int s : sales) tot += s;
    if (tot > 0) for (int k = 0; k < J; k++) f[alive[k]].sh0 = (double)sales[k] / (double)tot;

    // M-1 rankings on noiseless scores
    dvec W_bar(J), borda(J), rk(I * (size_t)J), row(J), out(J);
    ivec ord;
    for (int k = 0; k < J; k++) {
      long double s = 0.0L;
      for (int i = 0; i < I; i++) s += W[i + (size_t)I * k];
      W_bar[k] = (double)(s / I);
    }
    // Consumers with an identical W row get identical ranks, so each distinct
    // row is ranked once. Rows are looked up among earlier consumers with the
    // same modal feature, who usually share the row (review 3, change A).
    std::vector<ivec> reps(F + 1);
    for (int i = 0; i < I; i++) {
      const int m = (modal[i] >= 1 && modal[i] <= F) ? modal[i] : 0;
      int src = -1;
      for (int r : reps[m]) {
        bool same = true;
        for (int k = 0; k < J && same; k++) same = W[i + (size_t)I * k] == W[r + (size_t)I * k];
        if (same) { src = r; break; }
      }
      if (src >= 0) {
        for (int k = 0; k < J; k++) rk[i + (size_t)I * k] = rk[src + (size_t)I * k];
        continue;
      }
      for (int k = 0; k < J; k++) row[k] = W[i + (size_t)I * k];
      rank_rounded(row.data(), J, true, true, out.data(), ord);
      for (int k = 0; k < J; k++) rk[i + (size_t)I * k] = out[k];
      reps[m].push_back(i);
    }
    for (int k = 0; k < J; k++) {
      long double s = 0.0L;
      for (int i = 0; i < I; i++) s += rk[i + (size_t)I * k];
      borda[k] = (double)(s / I);
    }
    dvec gen_rank(J), niche_borda(J), niche_rank(J);
    rank_rounded(borda.data(), J, false, false, gen_rank.data(), ord);

    ivec strongest(J);
    for (int k = 0; k < J; k++) {
      int b = 0;
      for (int c = 1; c < F; c++) {
        double vb = Wp[b + (size_t)F * k], vc = Wp[c + (size_t)F * k];
        // which.max(round(w, 12)): a later value wins only if strictly larger
        if (vc > vb && (vc - vb > 2e-12 || round12(vc) > round12(vb))) b = c;
      }
      strongest[k] = b;
    }
    // Rank sums of every modal segment in one pass over consumers. Each sum
    // still adds consumers in increasing order, so its value is unchanged
    // (review 3, change D).
    ivec seg_n(F, 0);
    std::vector<long double> seg_s((size_t)F * J, 0.0L);
    for (int i = 0; i < I; i++) if (modal[i] >= 1 && modal[i] <= F) seg_n[modal[i] - 1]++;
    for (int k = 0; k < J; k++) {
      for (int i = 0; i < I; i++) {
        if (modal[i] >= 1 && modal[i] <= F) seg_s[(modal[i] - 1) + (size_t)F * k] += rk[i + (size_t)I * k];
      }
    }
    for (int c = 0; c < F; c++) {
      if (std::find(strongest.begin(), strongest.end(), c) == strongest.end()) continue;
      dvec seg(J), seg_rank(J);
      const int n_seg = seg_n[c];
      if (n_seg > 0) {
        for (int k = 0; k < J; k++) seg[k] = (double)(seg_s[c + (size_t)F * k] / n_seg);
      } else {
        // No consumer has this modal feature: rank by a synthetic consumer
        dvec mb(I);
        for (int i = 0; i < I; i++) mb[i] = B[i + (size_t)I * (modal[i] - 1)];
        double m = r_mean(mb);
        dvec syn(F, (1.0 - m) / (F - 1)), ws(J);
        syn[c] = m;
        double one = 1.0, zero = 0.0;
        int inc = 1;
        F77_CALL(dgemv)("T", &F, &J, &one, Wp.data(), &F, syn.data(), &inc, &zero, ws.data(),
                        &inc FCONE);
        rank_rounded(ws.data(), J, true, true, seg.data(), ord);
      }
      rank_rounded(seg.data(), J, false, false, seg_rank.data(), ord);
      for (int k = 0; k < J; k++) if (strongest[k] == c) {
        niche_borda[k] = seg[k];
        niche_rank[k]  = seg_rank[k];
      }
    }

    max_hist = std::max(max_hist, *std::max_element(W_bar.begin(), W_bar.end()));
    ivec pos(firms.size(), -1);
    for (int k = 0; k < J; k++) pos[alive[k]] = k;

    // Trailing market-share leader among survivors
    int n_surv = (int)surv.size(), w_len = std::min(3, t), leader_pos = -1;
    if (n_surv > 0) {
      dvec tr(n_surv), wb(n_surv), bo(n_surv), r1(n_surv);
      int b = 0;
      for (int s = 0; s < n_surv; s++) {
        const FirmObs &o = f[surv[s]];
        tr[s] = round12((o.sh0 + o.sh1 + o.sh2) / w_len);
        wb[s] = round12(W_bar[pos[surv[s]]]);
        if (s == 0) continue;
        int qs = sales[pos[surv[s]]], qb = sales[pos[surv[b]]];
        if (tr[s] > tr[b] || (tr[s] == tr[b] && (qs > qb || (qs == qb && wb[s] > wb[b])))) b = s;
      }
      leader_pos = pos[surv[b]];
      const FirmObs &ol = f[surv[b]];
      double lW = W_bar[leader_pos], mx = R_NegInf;
      dvec pc(n_surv);
      for (int s = 0; s < n_surv; s++) {
        double v = W_bar[pos[surv[s]]];
        mx    = std::max(mx, v);
        wb[s] = v;
        bo[s] = borda[pos[surv[s]]];
        pc[s] = firms[surv[s]].p_c;
      }
      leader[ti]     = surv[b] + 1;
      trail[ti]      = (ol.sh0 + ol.sh1 + ol.sh2) / w_len;
      leader_W[ti]   = lW;
      max_alive[ti]  = mx;
      max_hist_t[ti] = max_hist;
      gap[ti]        = mx - lW;
      regret[ti]     = max_hist - lW;
      mean_pc[ti]    = r_mean(pc);
      Rcpp::IntegerVector ids(n_surv), rw(n_surv), rb(n_surv);
      rank_rounded(wb.data(), n_surv, true, false, r1.data(), ord);
      for (int s = 0; s < n_surv; s++) { ids[s] = surv[s] + 1; rw[s] = (int)r1[s]; }
      rank_rounded(bo.data(), n_surv, false, false, r1.data(), ord);
      for (int s = 0; s < n_surv; s++) rb[s] = (int)r1[s];
      surv_ids[ti] = ids; surv_W_rank[ti] = rw; surv_borda_rank[ti] = rb;
    } else {
      max_hist_t[ti] = max_hist;
      surv_ids[ti]   = Rcpp::IntegerVector(0);
    }

    // Firm life histories and premature-exit indicators
    int cut = J <= 1 ? 1 : (int)std::floor(1.0 + 0.25 * (J - 1));
    auto beats = [&](int k) {
      return leader_pos >= 0 &&
        (gen_rank[k] < gen_rank[leader_pos] || niche_rank[k] < niche_rank[leader_pos]);
    };
    auto topq = [&](int k) { return gen_rank[k] <= cut || niche_rank[k] <= cut; };
    for (int k = 0; k < J; k++) {
      FirmObs &o = f[alive[k]];
      int gr = (int)gen_rank[k], nr = (int)niche_rank[k];
      if (!o.seen) {
        o.seen = 1; o.birth_t = firms[alive[k]].birth_t; o.initial_t = t;
        o.initial_W = W_bar[k]; o.initial_borda = borda[k]; o.initial_gr = gr;
        o.initial_nb = niche_borda[k]; o.initial_nr = nr; o.peak_gr = gr; o.peak_nr = nr;
      }
      o.peak_W     = std::max(o.peak_W, W_bar[k]);
      o.peak_borda = std::min(o.peak_borda, borda[k]);
      o.peak_gr    = std::min(o.peak_gr, gr);
      o.peak_nb    = std::min(o.peak_nb, niche_borda[k]);
      o.peak_nr    = std::min(o.peak_nr, nr);
      o.last_W = W_bar[k]; o.last_borda = borda[k]; o.last_gr = gr;
      o.last_nb = niche_borda[k]; o.last_nr = nr;
      if (beats(k)) o.ever_beat = 1;
      if (topq(k)) o.ever_topq = 1;
      if (gr == 1) o.ever_r1_gen = 1;
      if (nr == 1) o.ever_r1_niche = 1;
    }
    for (int id : exited) {
      int k = pos[id];
      FirmObs &o = f[id];
      o.exited = 1; o.exit_t = t; o.exit_n = J;
      o.exit_W = W_bar[k]; o.exit_borda = borda[k]; o.exit_gr = (int)gen_rank[k];
      o.exit_nb = niche_borda[k]; o.exit_nr = (int)niche_rank[k];
      o.beat_exit = beats(k); o.topq_exit = topq(k);
      o.ks_exit = o.beat_exit || o.topq_exit;
      o.ks_ever = o.ks_exit || o.ever_beat || o.ever_topq;
      n_ks[ti] += o.ks_ever;
    }
    n_exits[ti] = (int)exited.size();
    if (!n_elig.empty()) {
      for (int k = 0; k < J; k++) {
        const FirmObs &o = f[alive[k]];
        int b = firms[alive[k]].birth_t;
        if (b < t && t - b >= thr) {
          n_elig[ti]++;
          n_elig_sup[ti] += (o.ever_beat || o.ever_topq);
        }
      }
    }
  }
};

// ---- Named-list helpers ----

struct Out {
  std::vector<std::string> names;
  std::vector<Rcpp::RObject> vals;
  template <class V> void add(const char *nm, const V &v) {
    names.push_back(nm);
    vals.push_back(Rcpp::wrap(v));
  }
  void add_lgl(const char *nm, const ivec &v) {
    names.push_back(nm);
    vals.push_back(Rcpp::LogicalVector(v.begin(), v.end()));
  }
  List list() const {
    List l(vals.size());
    for (size_t i = 0; i < vals.size(); i++) l[i] = vals[i];
    l.attr("names") = Rcpp::wrap(names);
    return l;
  }
};

template <class T, class G> std::vector<T> pull(const std::vector<FirmObs> &f, G get) {
  std::vector<T> v(f.size());
  for (size_t i = 0; i < f.size(); i++) v[i] = get(f[i]);
  return v;
}

List run_world_impl(const List &c, const List &streams) {
  Config cfg;
  cfg.F = Rcpp::as<int>(c["F_chars"]);          cfg.I = Rcpp::as<int>(c["I_cons"]);
  cfg.J0 = Rcpp::as<int>(c["J0_firms"]);        cfg.T = Rcpp::as<int>(c["T_periods"]);
  cfg.n_entrants = Rcpp::as<int>(c["n_entrants"]);
  cfg.exit_threshold = Rcpp::as<int>(c["exit_threshold"]);
  cfg.D = Rcpp::as<int>(c["debt_limit"]);       cfg.mu = Rcpp::as<double>(c["mu"]);
  cfg.theta = Rcpp::as<double>(c["theta"]);     cfg.fixed_p_c = Rcpp::as<double>(c["fixed_p_c"]);
  cfg.mixed = Rcpp::as<bool>(c["is_mixed_regime"]);
  cfg.entry = Rcpp::as<bool>(c["allow_entry"]); cfg.observer = Rcpp::as<bool>(c["observer"]);
  cfg.noise_on = cfg.mu > 0 && Rcpp::as<double>(c["delta"]) > 0;
  cfg.inherit = Rcpp::as<bool>(c["inherit_propensity"]);
  cfg.beta_schedule = Rcpp::as<dvec>(c["beta_schedule"]);
  const int F = cfg.F, I = cfg.I, T = cfg.T;

  Stream rng[5];
  int kind = 0;
  for (int s = 0; s < 5; s++) {
    Rcpp::IntegerVector v = streams[s];
    kind = v[0];
    for (int k = 0; k < 6; k++) rng[s].s[k] = v[k + 1];
  }
  auto draw_pc = [&]() {
    if (!ISNAN(cfg.fixed_p_c)) return cfg.fixed_p_c;
    rng[COOPT].count++;
    return rng[COOPT].runif();
  };

  // Consumers and initial firms
  rng[INIT].count++;
  dvec thresh(I), bmix(I);
  ivec modal(I);
  for (double &v : thresh) v = rng[INIT].runif();
  for (int &v : modal) v = rng[INIT].index(F) + 1;
  double b_lo = 1.0 / F;
  for (double &v : bmix) v = b_lo + (1.0 - b_lo) * rng[INIT].runif();

  std::vector<Firm> firms;
  firms.reserve(cfg.J0 + (cfg.entry ? cfg.n_entrants * (size_t)T : 0));
  for (int j = 0; j < cfg.J0; j++) {
    Firm fm;
    fm.id = j + 1; fm.birth_t = 0;
    fm.A.assign(1, ivec(F, 1));
    for (int f = 0; f < F; f++) fm.tables.push_back(std::make_shared<Table>());
    rng[INIT].count++;
    fm.x.assign(1, rng[INIT].index(2));
    fm.w.resize(F);
    for (int f = 0; f < F; f++) fm.w[f] = fm.eval(f, rng[INIT]);
    fm.last_beta.assign(F, 1.0 / F);
    fm.p_c = draw_pc();
    firms.push_back(std::move(fm));
  }

  // M-3 frozen start, as in run_world() with m3_freeze_init_1bit = TRUE:
  // on the "init" stream, evaluate each initial firm's flipped design so that
  // its landscape values are fixed before the run
  if (c.containsElementNamed("m3_freeze_init_1bit") && Rcpp::as<bool>(c["m3_freeze_init_1bit"])) {
    rng[INIT].count++;
    for (int j = 0; j < cfg.J0; j++) {
      Firm &fm = firms[j];
      const ivec keep = fm.x;
      for (int &b : fm.x) b = 1 - b;
      for (int f = 0; f < F; f++) fm.eval(f, rng[INIT]);
      fm.x = keep;
    }
  }

  ivec o_firms(T), o_sales(T), o_comp(T), o_paid(T), o_at(T), o_aa(T), o_ct(T), o_ca(T);
  dvec o_beta(T), o_mod(T, NA_REAL), o_res(T, NA_REAL), o_ncomp(T, NA_REAL), o_lead(T),
       o_unc(T, NA_REAL), o_win(T, NA_REAL), o_pleio(T, NA_REAL);
  Observer obs(T);
  // The exit pool is filled only when asked for (config element "exit_pool")
  const bool want_pool = c.containsElementNamed("exit_pool") && Rcpp::as<bool>(c["exit_pool"]);
  if (want_pool) {
    obs.n_elig.assign(T, 0);
    obs.n_elig_sup.assign(T, 0);
    obs.thr = cfg.exit_threshold;
  }
  double hits = 0, n_buyers = 0;
  ivec log_rows;
  dvec B(I * (size_t)F), W, Wp;

  for (int t = 1; t <= T; t++) {
    if (t % 16 == 0) Rcpp::checkUserInterrupt();
    const int ti = t - 1;

    // Step 1: demand regime
    for (int i = 0; i < I; i++) {
      double bm = cfg.mixed ? bmix[i] : cfg.beta_schedule[ti];
      double other = (1.0 - bm) / (F - 1);
      for (int f = 0; f < F; f++) B[i + (size_t)I * f] = other;
      B[i + (size_t)I * (modal[i] - 1)] = bm;
    }
    o_beta[ti] = cfg.mixed ? r_mean(bmix) : cfg.beta_schedule[ti];

    ivec alive;
    for (size_t j = 0; j < firms.size(); j++) if (firms[j].alive) alive.push_back((int)j);
    const int J = (int)alive.size();
    if (J == 0) {
      if (cfg.observer) obs.step(t, firms, alive, alive, alive, ivec(), W, Wp, modal, B, I, F);
      continue;
    }

    // Step 2: market selection on W = B %*% W_prod (same BLAS calls as R)
    Wp.assign(F * (size_t)J, 0.0);
    for (int k = 0; k < J; k++)
      std::copy(firms[alive[k]].w.begin(), firms[alive[k]].w.end(), Wp.begin() + F * (size_t)k);
    W.assign(I * (size_t)J, 0.0);
    {
      double one = 1.0, zero = 0.0;
      int inc = 1;
      if (J == 1) {
        F77_CALL(dgemv)("N", &I, &F, &one, B.data(), &I, Wp.data(), &inc, &zero, W.data(),
                        &inc FCONE);
      } else if (I == 1) {
        F77_CALL(dgemv)("T", &F, &J, &one, Wp.data(), &F, B.data(), &inc, &zero, W.data(),
                        &inc FCONE);
      } else {
        F77_CALL(dgemm)("N", "N", &I, &J, &F, &one, B.data(), &I, Wp.data(), &F, &zero,
                        W.data(), &I FCONE FCONE);
      }
    }
    ivec choice(I, -1);
    if (cfg.noise_on) {
      dvec best(I, R_NegInf);
      bool any = false;
      for (int k = 0; k < J; k++) for (int i = 0; i < I; i++) {
        double w = W[i + (size_t)I * k];
        if (!(w >= thresh[i])) continue;
        any = true;
        double u = w + cfg.mu * -std::log(-std::log(rng[NOISE].runif()));
        if (choice[i] < 0 || u > best[i]) { best[i] = u; choice[i] = k; }
      }
      if (any) rng[NOISE].count++;
    } else {
      ivec tied;
      for (int i = 0; i < I; i++) {
        double mx = R_NegInf;
        for (int k = 0; k < J; k++) {
          double w = W[i + (size_t)I * k];
          if (w >= thresh[i] && w > mx) mx = w;
        }
        if (mx == R_NegInf) continue;
        tied.clear();
        for (int k = 0; k < J; k++) {
          double w = W[i + (size_t)I * k];
          if (w >= thresh[i] && w >= mx - 1e-12) tied.push_back(k);
        }
        choice[i] = tied[0];
        if (tied.size() > 1) {
          rng[NOISE].count++;
          choice[i] = tied[rng[NOISE].index((int)tied.size())];
        }
      }
    }
    ivec sales(J, 0);
    int tot = 0;
    for (int i = 0; i < I; i++) if (choice[i] >= 0) {
      sales[choice[i]]++;
      tot++;
      double mx = R_NegInf;
      for (int k = 0; k < J; k++) mx = std::max(mx, W[i + (size_t)I * k]);
      hits += W[i + (size_t)I * choice[i]] >= mx - 1e-12;
    }
    n_buyers += tot;

    // Step 3: accounting and exit
    ivec exited, surv;
    // Taste sums of each firm's buyers in one pass over consumers. Each sum
    // still adds buyers in increasing order, so its value is unchanged
    // (review 3, change B).
    std::vector<long double> buyer_beta((size_t)J * F, 0.0L);
    for (int i = 0; i < I; i++) {
      const int k = choice[i];
      if (k < 0 || k >= J) continue;
      for (int f = 0; f < F; f++) buyer_beta[f + (size_t)F * k] += B[i + (size_t)I * f];
    }
    for (int k = 0; k < J; k++) {
      Firm &fm = firms[alive[k]];
      fm.resources += sales[k];
      fm.cum_sales += sales[k];
      if (sales[k] > 0) {
        fm.zero_streak = 0;
        fm.ever_sold = true;
        for (int f = 0; f < F; f++) fm.last_beta[f] = (double)(buyer_beta[f + (size_t)F * k] / sales[k]);
      } else if (++fm.zero_streak >= cfg.exit_threshold) {
        fm.alive = false;
        fm.exit_t = t;
        exited.push_back(alive[k]);
      }
      if (fm.alive) surv.push_back(alive[k]);
    }
    const int n_surv = (int)surv.size();
    o_firms[ti] = n_surv;
    o_sales[ti] = tot;
    o_lead[ti]  = tot > 0 ? 100.0 * *std::max_element(sales.begin(), sales.end()) / tot : 0.0;
    if (n_surv > 0) {
      dvec a(n_surv), b(n_surv), d(n_surv);
      for (int s = 0; s < n_surv; s++) {
        const Firm &fm = firms[surv[s]];
        a[s] = fm.modularity(); b[s] = fm.resources; d[s] = (double)fm.A.size();
      }
      o_mod[ti] = r_mean(a); o_res[ti] = r_mean(b); o_ncomp[ti] = r_mean(d);
    }
    if (cfg.observer) obs.step(t, firms, alive, surv, exited, sales, W, Wp, modal, B, I, F);

    // Step 4: innovation
    ivec unc, win, ple;
    for (int j : surv) {
      int before = firms[j].resources;
      InnoResult r = innovate(firms[j], cfg, rng);
      o_comp[ti] += r.comp;     o_paid[ti] += r.paid;
      o_at[ti] += r.add_tries;  o_aa[ti] += r.add_acc;
      o_ct[ti] += r.co_tries;   o_ca[ti] += r.co_acc;
      if (r.arch) { unc.push_back(r.att_unc); win.push_back(r.att_win); ple.push_back(r.new_pleio); }
      if (cfg.D > 0)
        log_rows.insert(log_rows.end(), {t, j + 1, before, firms[j].resources, r.paid, r.comp, (int)r.arch});
    }
    if (!unc.empty()) {
      o_unc[ti] = r_mean_int(unc); o_win[ti] = r_mean_int(win); o_pleio[ti] = r_mean_int(ple);
    }

    // Step 5: entry by imperfect imitation
    if (cfg.entry && cfg.n_entrants > 0 && tot > 0) {
      dvec probs(J);
      for (int k = 0; k < J; k++) probs[k] = (double)sales[k] / (double)tot;
      for (int e = 0; e < cfg.n_entrants; e++) {
        rng[ENTRY].count++;
        int pj = alive[rng[ENTRY].weighted(probs)];
        Firm fm;
        fm.id = (int)firms.size() + 1; fm.birth_t = t; fm.parent_id = firms[pj].id;
        fm.A = firms[pj].A;
        fm.tables = firms[pj].tables;
        rng[ENTRY].count++;
        fm.x.resize(fm.A.size());
        for (int &b : fm.x) b = rng[ENTRY].index(2);
        fm.w.resize(F);
        for (int f = 0; f < F; f++) fm.w[f] = fm.eval(f, rng[ENTRY]);
        fm.last_beta.assign(F, 1.0 / F);
        fm.p_c = cfg.inherit ? firms[pj].p_c : draw_pc();
        firms.push_back(std::move(fm));
      }
    }
  }

  // ---- Results ----
  Out pm;
  ivec ts(T);
  for (int t = 0; t < T; t++) ts[t] = t + 1;
  pm.add("t", ts);                     pm.add("beta_mode", o_beta);
  pm.add("n_firms", o_firms);          pm.add("total_sales", o_sales);
  pm.add("modularity", o_mod);         pm.add("resources", o_res);
  pm.add("components", o_ncomp);       pm.add("leader_share", o_lead);
  pm.add("comp_innovations", o_comp);  pm.add("paid_tries", o_paid);
  pm.add("add_tries", o_at);           pm.add("add_accepted", o_aa);
  pm.add("coopt_tries", o_ct);         pm.add("coopt_accepted", o_ca);
  pm.add("attempts_uncensored", o_unc); pm.add("attempts_within_period", o_win);
  pm.add("new_pleio", o_pleio);

  size_t n = firms.size();
  ivec id(n), birth(n), ex(n), par(n), al(n), sold(n), res(n), mres(n), zs(n), cs(n), cp(n), nc(n);
  dvec mod(n), pc(n), mw(n);
  std::vector<std::string> bits(n);
  for (size_t j = 0; j < n; j++) {
    const Firm &fm = firms[j];
    id[j] = fm.id; birth[j] = fm.birth_t; ex[j] = fm.exit_t; par[j] = fm.parent_id;
    al[j] = fm.alive; sold[j] = fm.ever_sold; res[j] = fm.resources; mres[j] = fm.min_resources;
    zs[j] = fm.zero_streak; cs[j] = fm.cum_sales; cp[j] = fm.cum_paid; nc[j] = (int)fm.A.size();
    mod[j] = fm.modularity(); pc[j] = fm.p_c; mw[j] = r_mean(fm.w);
    for (int b : fm.x) bits[j].push_back(b ? '1' : '0');
  }
  Out fs;
  fs.add("firm_id", id);          fs.add("birth_t", birth);       fs.add("exit_t", ex);
  fs.add("parent_id", par);       fs.add_lgl("alive", al);        fs.add_lgl("ever_sold", sold);
  fs.add("resources", res);       fs.add("min_resources", mres);  fs.add("zero_streak", zs);
  fs.add("cum_sales", cs);        fs.add("cum_paid_tries", cp);   fs.add("n_components", nc);
  fs.add("modularity", mod);      fs.add("p_c", pc);              fs.add("mean_w", mw);
  fs.add("bitstring", bits);

  Out cons;
  cons.add("W_thresh", thresh); cons.add("modal_chars", modal); cons.add("beta_mode_mixed", bmix);

  List st(5);
  ivec counts(5);
  for (int s = 0; s < 5; s++) {
    Rcpp::IntegerVector v(7);
    v[0] = kind;
    for (int k = 0; k < 6; k++) v[k + 1] = rng[s].s[k];
    st[s] = v;
    counts[s] = rng[s].count;
  }

  Out ob;
  if (cfg.observer) {
    obs.f.resize(n);
    const std::vector<FirmObs> &f = obs.f;
    ob.add("period_leader_id", obs.leader);
    ob.add("period_leader_trailing_sh", obs.trail);
    ob.add("period_leader_W_bar", obs.leader_W);
    ob.add("period_max_alive_W_bar", obs.max_alive);
    ob.add("period_max_hist_W_bar", obs.max_hist_t);
    ob.add("period_active_gap", obs.gap);
    ob.add("period_hist_regret", obs.regret);
    ob.add("period_mean_p_c", obs.mean_pc);
    ob.add("period_n_exits", obs.n_exits);
    ob.add("period_n_killed_sup", obs.n_ks);
    ob.add("period_surv_ids", obs.surv_ids);
    ob.add("period_surv_gen_W_rank", obs.surv_W_rank);
    ob.add("period_surv_gen_borda_rank", obs.surv_borda_rank);
#define COL_D(nm, field) ob.add(nm, pull<double>(f, [](const FirmObs &o) { return o.field; }))
#define COL_I(nm, field) ob.add(nm, pull<int>(f, [](const FirmObs &o) { return o.field; }))
#define COL_L(nm, field) ob.add_lgl(nm, pull<int>(f, [](const FirmObs &o) { return o.field; }))
    COL_L("firm_seen", seen);                 COL_I("firm_birth_t", birth_t);
    COL_I("firm_initial_t", initial_t);       COL_D("firm_initial_W_bar", initial_W);
    COL_D("firm_initial_borda", initial_borda); COL_I("firm_initial_gen_rank", initial_gr);
    COL_D("firm_initial_niche_borda", initial_nb); COL_I("firm_initial_niche_rank", initial_nr);
    COL_D("firm_peak_W_bar", peak_W);         COL_D("firm_peak_borda", peak_borda);
    COL_I("firm_peak_gen_rank", peak_gr);     COL_D("firm_peak_niche_borda", peak_nb);
    COL_I("firm_peak_niche_rank", peak_nr);   COL_D("firm_last_W_bar", last_W);
    COL_D("firm_last_borda", last_borda);     COL_I("firm_last_gen_rank", last_gr);
    COL_D("firm_last_niche_borda", last_nb);  COL_I("firm_last_niche_rank", last_nr);
    COL_L("firm_ever_beat_leader", ever_beat); COL_L("firm_ever_top_quartile", ever_topq);
    COL_L("firm_ever_rank1_gen", ever_r1_gen); COL_L("firm_ever_rank1_niche", ever_r1_niche);
    COL_L("firm_exited", exited);             COL_I("firm_exit_t", exit_t);
    COL_I("firm_exit_n_active", exit_n);      COL_D("firm_exit_W_bar", exit_W);
    COL_D("firm_exit_borda", exit_borda);     COL_I("firm_exit_gen_rank", exit_gr);
    COL_D("firm_exit_niche_borda", exit_nb);  COL_I("firm_exit_niche_rank", exit_nr);
    COL_L("firm_beat_leader_at_exit", beat_exit); COL_L("firm_top_quartile_at_exit", topq_exit);
    COL_L("firm_killed_sup_at_exit", ks_exit); COL_L("firm_killed_sup_ever", ks_ever);
  }

  Out out;
  out.add("period_metrics", pm.list());
  out.add("firms_summary", fs.list());
  out.add("consumers", cons.list());
  out.add("streams", st);
  out.add("counts", counts);
  out.add("observer", ob.list());
  out.add("debt_log", log_rows);
  out.add("accuracy", dvec{hits, n_buyers});
  if (want_pool) {
    Out pool;
    pool.add("n_eligible", obs.n_elig);
    pool.add("n_eligible_superior", obs.n_elig_sup);
    out.add("exit_pool", pool.list());
  }
  return out.list();
}

}  // namespace

extern "C" SEXP coev_run_world(SEXP config, SEXP streams) {
  BEGIN_RCPP
  return run_world_impl(List(config), List(streams));
  END_RCPP
}
