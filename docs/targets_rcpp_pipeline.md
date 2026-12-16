# Co-Evolution Simulation Pipeline: `{targets}` + `{crew}` + `{Rcpp}` Technical Documentation

This document provides a complete, standalone technical specification of the `{targets}` + `{crew}` + `{Rcpp}` translation of [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R). It covers the translation philosophy, repository layout, target DAG, C++17 data structure trade-offs, a line-by-line crosswalk against the original R implementation, a rigorous numerical and RNG alignment audit, and static usage instructions.

---

## 1. Overview & Translation Philosophy

### Strictly Faithful 1:1 Translation ("Nothing More, Nothing Less")

The refactored pipeline is a **strictly faithful 1:1 translation** of [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) into a reproducible, parallelized `{targets}` workflow backed by a compiled `{Rcpp}` (C++17) simulation engine and a 10-worker `{crew}` local controller (`crew_controller_local(name = "co_evolution_workers", workers = 10L)`).

- **Zero algorithmic alteration**: Every model equation, state transition, tie-breaking rule, metric timing convention, experimental regime, transition schedule, and `ggplot2` / `patchwork` figure specification in [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) is preserved verbatim.
- **Zero omitted intermediate artifacts**: Every top-level data object (`exp1_raw`, `exp1_sum`, `exp2_raw`, `exp2_sum`) and every publication figure (`fig3` through `fig7`) exists as an explicit, inspectable `{targets}` target.
- **Performance and reproducibility**: Moving the inner NK-landscape simulation loop from pure R into C++17 eliminates interpreter and R environment-hashing overhead across $40{,}000 \times 30 + 30{,}000 \times 120 = 4.8 \times 10^6$ firm-market periods, while `{targets}` provides cryptographic invalidation, incremental caching, and deterministic per-branch seeding.

### Repository File Map

| Path | Role | Touched by Pipeline? |
|---|---|---|
| [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) | Original monolithic reference script (526 lines, `future`/`furrr`). Preserved untouched as the canonical specification. | **No** (explicitly excluded from `tar_source()`) |
| [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | Pipeline definition: `tar_option_set()`, `crew` controller (10 workers), `seed = 2026L`, explicit `tar_source()`, and all 19 targets. | Entry point |
| [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | C++17 `{Rcpp}` simulation engine exporting `run_simulation_cpp()` (single replication) and `run_simulation_batch_cpp()` (chunked batch). | Tracked via `format = "file"` |
| [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R) | Two-stage race-free Rcpp build and per-worker memoized loader (`compile_sim_engine()`, `load_sim_engine()`). | Sourced by `_targets.R` |
| [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R) | Regime/schedule definitions, chunked branching grid builders, worker chunk runners, and summary aggregators. | Sourced by `_targets.R` |
| [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R) | Verbatim `theme_icc()`, `regime_colors`, `sched_colors`, and `plot_fig3()`–`plot_fig7()`. | Sourced by `_targets.R` |
| [docs/targets_rcpp_pipeline.md](file:///home/bmh/Research/co_evolution/docs/targets_rcpp_pipeline.md) | This standalone technical documentation and alignment audit. | Documentation only |

### Why `R/co_evolution_replication.R` Is Excluded from `tar_source()`

Calling `tar_source("R")` (the default `{targets}` convention that sources every `.R` file under `R/`) is **unsafe** in this repository because [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) is a top-level executable script rather than a pure function library:

1. Sourcing it immediately executes `pacman::p_load(...)` and spawns a 6-worker `future::plan(multisession, workers = 6L)`.
2. It immediately launches all `N_REPS = 10000L` pure-R replications for Experiment 1 (`exp1_raw`, L333–L348) and Experiment 2 (`exp2_raw`, L454–L467) during pipeline parsing, before `{targets}` can even build its dependency graph.

To prevent accidental execution while keeping the original script intact in `R/`, [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) explicitly enumerates only the modular pipeline helper files:

```r
tar_source(c(
  "R/tar_sim_engine.R",
  "R/tar_simulation.R",
  "R/tar_plotting.R"
))
```

---

## 2. Pipeline Architecture & Target DAG

### Target Dependency Graph

```mermaid
flowchart TD
    f_chars["f_chars (7L)"]
    n_cons["n_cons (10L * f_chars)"]
    n_reps["n_reps (10000L)"]
    n_chunks["n_chunks (10L)"]

    sim_engine_cpp["sim_engine_cpp (file: src/sim_engine.cpp)"]
    sim_engine_spec["sim_engine_spec (compile_sim_engine, main)"]

    exp1_regimes["exp1_regimes (4 demand regimes)"]
    exp1_grid["exp1_grid (40 chunk rows)"]
    exp1_raw["exp1_raw (40 dynamic branches, crew worker)"]
    exp1_sum["exp1_sum (regime x t means)"]
    fig3["fig3 (Surviving Firms & Modularity)"]
    fig4["fig4 (Resources & Components)"]
    fig5["fig5 (Attempts & New Pleiotropy)"]

    exp2_schedules["exp2_schedules (3 transition schedules)"]
    exp2_grid["exp2_grid (30 chunk rows)"]
    exp2_raw["exp2_raw (30 dynamic branches, crew worker)"]
    exp2_sum["exp2_sum (schedule x t means)"]
    fig6["fig6 (Baseline 30-60-90 & Leader Share)"]
    fig7["fig7 (Schedule Comparison: Firms & Modularity)"]

    f_chars --> n_cons
    sim_engine_cpp --> sim_engine_spec

    f_chars --> exp1_regimes
    exp1_regimes --> exp1_grid
    n_reps --> exp1_grid
    n_chunks --> exp1_grid

    sim_engine_spec --> exp1_raw
    exp1_grid --> exp1_raw
    f_chars --> exp1_raw
    exp1_raw --> exp1_sum
    exp1_sum --> fig3
    exp1_sum --> fig4
    exp1_sum --> fig5

    f_chars --> exp2_schedules
    exp2_schedules --> exp2_grid
    n_reps --> exp2_grid
    n_chunks --> exp2_grid

    sim_engine_spec --> exp2_raw
    exp2_grid --> exp2_raw
    f_chars --> exp2_raw
    exp2_raw --> exp2_sum
    exp2_sum --> fig6
    exp2_sum --> fig7
```

### Target-by-Target Reference Table

| Target | Producer / Expression | Pattern | Deployment | Output Shape / Role |
|---|---|---|---|---|
| `f_chars` | `7L` | Static | `main` | Number of product characteristics $F = 7$. |
| `n_cons` | `10L * f_chars` | Static | `main` | Number of consumers $I = 10F = 70$ (retained for 1:1 parity with `N_CONS`). |
| `n_reps` | `10000L` | Static | `main` | Monte Carlo replications per scenario. |
| `n_chunks` | `10L` | Static | `main` | Replication chunks per regime/schedule for dynamic branching. |
| `sim_engine_cpp` | `"src/sim_engine.cpp"` (`format = "file"`) | Static | `main` | Content-hashed file target; edits invalidate `sim_engine_spec` and all simulation branches. |
| `sim_engine_spec` | `compile_sim_engine(sim_engine_cpp)` | Static | `main` | Compiles C++17 engine once on master into `_targets/user/rcpp_cache`; returns serializable `list(cpp_path, cache_dir, cpp_hash)`. |
| `exp1_regimes` | `build_exp1_regimes(f_chars)` | Static | `main` | 4-row tibble of factor `label` and numeric `beta_mode` (`1/7`, `0.5`, `0.7`, `1.0`). |
| `exp1_grid` | `build_exp1_grid(exp1_regimes, n_reps, n_chunks)` | Static | `main` | 40-row tibble (`4 regimes x 10 chunks`) with `(regime, beta_mode, chunk_id, rep_start, n_reps)`. |
| `exp1_raw` | `run_exp1_chunk(engine_spec = sim_engine_spec, grid_row = exp1_grid, T_periods = 30L, F_chars = f_chars)` | `map(exp1_grid)` | `worker` | 40 dynamic branches (1,000 reps each), combining to $4 \times 10{,}000 \times 30 = 1{,}200{,}000$ rows. |
| `exp1_sum` | `summarize_exp1(exp1_raw)` | Static | `worker` | 120-row tibble (`4 regimes x 30 periods`) with `n_firms`, `modularity`, `resources`, `components`, `attempts`, `new_pleio`. |
| `fig3` | `plot_fig3(exp1_sum)` | Static | `worker` | `patchwork` object (`p3a / p3b`): Surviving Firms & Modularity across regimes. |
| `fig4` | `plot_fig4(exp1_sum)` | Static | `worker` | `patchwork` object (`p4a / p4b`): Accumulated Resources & Components ($N$). |
| `fig5` | `plot_fig5(exp1_sum)` | Static | `worker` | `patchwork` object (`p5a / p5b`): Architectural Attempts & New Component Pleiotropy ($P$). |
| `exp2_schedules` | `build_exp2_schedules(T_tot = 120L, F_chars = f_chars)` | Static | `main` | Named list of 3 length-120 numeric vectors: Baseline (`30-60-90`), Early (`15-60-105`), Late (`45-60-75`). |
| `exp2_grid` | `build_exp2_grid(exp2_schedules, n_reps, n_chunks)` | Static | `main` | 30-row tibble (`3 schedules x 10 chunks`) with list-column `beta_schedule` and `(schedule, chunk_id, rep_start, n_reps)`. |
| `exp2_raw` | `run_exp2_chunk(engine_spec = sim_engine_spec, grid_row = exp2_grid, T_periods = 120L, n_entrants = 3L, F_chars = f_chars)` | `map(exp2_grid)` | `worker` | 30 dynamic branches (1,000 reps each; unwraps `grid_row$beta_schedule[[1]]`), combining to $3 \times 10{,}000 \times 120 = 3{,}600{,}000$ rows. |
| `exp2_sum` | `summarize_exp2(exp2_raw)` | Static | `worker` | 360-row tibble (`3 schedules x 120 periods`) with `n_firms`, `leader_share`, `modularity`. |
| `fig6` | `plot_fig6(exp2_sum)` | Static | `worker` | `patchwork` object (`p6a / p6b`): Baseline (30-60-90) Surviving Firms & Leader Share (%). |
| `fig7` | `plot_fig7(exp2_sum)` | Static | `worker` | `patchwork` object (`p7a / p7b`): Schedule Comparison of Surviving Firms & Modularity. |

### Dynamic Branching & `deployment = "main"` vs. `crew` Workers

- **Why chunked dynamic branching (`pattern = map(...)`)**: Branching per individual replication ($70{,}000$ branches) would overwhelm `{targets}` metadata tracking and IPC scheduling. Splitting each scenario into `n_chunks = 10L` chunks yields **40 branches** for Experiment 1 and **30 branches** for Experiment 2—an exact multiple of the **10 `crew` workers** (`co_evolution_workers`), keeping all workers saturated with minimal scheduling overhead and bounded per-branch memory.
- **Deployment split**: The 10 lightweight configuration, file-tracking, C++ compilation, and grid-construction targets (`f_chars`, `n_cons`, `n_reps`, `n_chunks`, `sim_engine_cpp`, `sim_engine_spec`, `exp1_regimes`, `exp1_grid`, `exp2_schedules`, `exp2_grid`) run strictly on `deployment = "main"` so `src/sim_engine.cpp` compiles exactly once with zero worker races. The remaining 9 targets (`exp1_raw`, `exp1_sum`, `fig3`–`fig5`, `exp2_raw`, `exp2_sum`, `fig6`–`fig7`) run on `crew` workers (`deployment = "worker"`, paired with `storage = "worker"` and `retrieval = "worker"` in `tar_option_set()`) so workers read and write large raw tibbles directly to `_targets/objects/` without routing them through the master process.
- **List-column unwrapping in `exp2_raw`**: When `{targets}` maps over rows of `exp2_grid`, each branch receives a 1-row tibble whose `beta_schedule` column is a 1-element list. `run_exp2_chunk()` explicitly extracts `grid_row$beta_schedule[[1]]` before passing the length-120 numeric vector to `run_simulation_batch_cpp()`.

### Two-Stage Race-Free `{Rcpp}` Compilation & Loading

Using `Rcpp::sourceCpp()` directly inside `_targets.R` or inside worker functions fails under `{crew}` for two distinct reasons:

1. **Invalid external pointers across processes**: `Rcpp::sourceCpp()` binds `NativeSymbolInfo` external pointers valid only in the process that loaded the shared library. Serializing those functions from `main` to `crew` workers causes `NULL value passed as symbol address` crashes.
2. **Concurrent compilation races**: If 10 `crew` workers call `Rcpp::sourceCpp(..., cacheDir = ...)` simultaneously on a cold cache, concurrent `g++` invocations race on intermediate object files and shared library writes inside `cacheDir`.

The pipeline solves both issues with a two-stage pattern in [R/tar_sim_engine.R](file:///home/bmh/Research/co_evolution/R/tar_sim_engine.R):

1. **Stage 1 — Compile once on `main` (`sim_engine_cpp` $\to$ `sim_engine_spec`)**:
   - `sim_engine_cpp` tracks `"src/sim_engine.cpp"` with `format = "file"`.
   - `sim_engine_spec` runs `compile_sim_engine(sim_engine_cpp)` with `deployment = "main"`. It initializes the project-local cache directory `_targets/user/rcpp_cache`, allocates a throwaway environment `build_env <- new.env(parent = baseenv())` (never `emptyenv()`, which lacks `<-`, `function`, and `.Call` and would crash `sourceCpp()`), invokes `Rcpp::sourceCpp(file = cpp_path, cacheDir = cache_dir, rebuild = TRUE, env = build_env)` strictly once on the master process, and returns a plain, serializable list `list(cpp_path, cache_dir, cpp_hash)`.
   - Any modification to [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) changes `sim_engine_cpp`'s file hash, automatically invalidating `sim_engine_spec`, `exp1_raw`, `exp2_raw`, and all downstream summaries and figures.
2. **Stage 2 — Read-only memoized load on each `crew` worker (`load_sim_engine()`)**:
   - Every simulation chunk receives `sim_engine_spec` and calls `eng <- load_sim_engine(sim_engine_spec)`.
   - `load_sim_engine()` maintains a per-worker private cache store (`.sim_engine_cache`, keyed on both `cpp_hash` and `cache_dir`). On the first branch executed by a worker (or if either `engine_spec$cpp_hash` or `engine_spec$cache_dir` changed), it allocates `worker_env <- new.env(parent = baseenv())`, calls `Rcpp::sourceCpp(file = engine_spec$cpp_path, cacheDir = engine_spec$cache_dir, rebuild = FALSE, env = worker_env)`, and memoizes `.sim_engine_cache$env <- worker_env` along with `cpp_hash` and `cache_dir`.
   - Because `main` already compiled that exact source hash into `cache_dir`, `rebuild = FALSE` takes `{Rcpp}`'s **read-only cache-hit path** (`dyn.load()` + wrapper binding, zero compiler invocation, zero disk writes). All subsequent branches on that worker reuse `.sim_engine_cache$env` in $O(1)$ time.

---

## 3. Rcpp Design Justification & Trade-Off Analysis

### Core Data Structures in `src/sim_engine.cpp`

Each firm in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) is represented by a lightweight C++17 `Firm` struct:

```cpp
using LookupTable = std::unordered_map<std::string, double>;

struct Firm {
  int N = 1;
  std::vector<uint8_t> x;
  std::vector<std::vector<int>> poly_idx;           // size F_chars; ascending component indices per trait
  std::vector<int> pleio;                           // size N; column sums P_n = colSums(A)
  std::vector<std::shared_ptr<LookupTable>> tables; // size F_chars; shared mutable NK lookup tables
  std::vector<double> w;                            // size F_chars; current characteristic performances
  int resources = 0;
  int zero_streak = 0;
  bool alive = true;
  std::vector<double> last_beta;                    // size F_chars; mean preference of last-period buyers
  int attempts_cur = 0;                             // failed Gear 2 attempts since last success
};
```

### Why `std::shared_ptr<std::unordered_map<std::string, double>>` Wins Over Bit-Packed Keys

| Criterion | Selected: `std::shared_ptr<unordered_map<std::string, double>>` | Alternative: `uint64_t` bit-packed key | Alternative: `__uint128_t` bit-packed key | Alternative: `std::vector<uint8_t>` bit-packed key |
|---|---|---|---|---|
| **Max polygeny $K_f$** | **Unbounded** ($N = 121+$ in Exp 2 and arbitrary $T$) | Overflows at $K_f > 64$ (**disqualified**) | Non-standard extension; caps at $K_f = 128$ (**disqualified**) | Unbounded |
| **Imitation reference semantics (`imitate_firm`)** | **Exact 1:1** via $O(F)$ `shared_ptr` refcount copy | Possible with `shared_ptr`, same wrapper | Possible with `shared_ptr`, same wrapper | Possible with `shared_ptr`, same wrapper |
| **Gear 2 table replacement (`innovate_firm`)** | **Exact 1:1** copy-on-Gear-2 (`std::make_shared` for `f in affected` only) | Same | Same | Same |
| **Heap allocations on lookup** | **Zero** for $K_f \le 15$ (libstdc++ SSO) / $K_f \le 22$ (libc++ SSO); **zero on cache hits** for all $K_f$ via reused `key_buf` | Zero | Zero | **Heap-allocates on every lookup** (no SSO) |
| **Hash function** | Standard `std::hash<std::string>` | Standard `std::hash<uint64_t>` | Requires custom hash | Requires custom hash |
| **Parity with R** | 1:1 mirror of `paste0(x_vec[poly_idx], collapse = "")` | Bit-order abstraction | Bit-order abstraction | Bit-order abstraction |

#### Key Architectural Justifications

1. **Exact 1:1 Shared Mutable Environment Reference Semantics (`imitate_firm`)**:
   In [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L114-L120), `init_firm()` creates `F_chars` independent R hash environments (`new.env(hash = TRUE, parent = emptyenv())`). When an entrant imitates an incumbent in `imitate_firm()`, R copies the list of environment pointers (`tables = incumbent$tables`). Because R environments have reference semantics, whenever *either* the incumbent or the entrant evaluates a previously unvisited bitstring on a shared trait, the newly drawn `runif(1)` value is inserted into the shared environment and becomes immediately visible to the other firm.
   In C++, `entrant.tables = incumbent.tables;` copies `F_chars` `std::shared_ptr<LookupTable>` handles in $O(F)$ time. Both firms hold shared ownership of the exact same mutable `std::unordered_map` instances, reproducing R's shared-environment semantics without manual lifetime management.

2. **Copy-on-Gear-2 Table Replacement (`innovate_firm`)**:
   When architectural innovation succeeds ([co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L188-L194)), only the characteristics $f \in \text{affected}$ receive a brand-new lookup table (`firm.tables[f] = std::make_shared<LookupTable>()`) seeded with `key_f -> w_new[f]`.
   - Unaffected characteristics ($f \notin \text{affected}$) keep their existing `shared_ptr` (mathematically valid because `poly_idx[f]` is unchanged).
   - Parent and sibling firms that previously shared the old `tables[f]` are completely unaffected because the innovating firm only reassigns its own `shared_ptr` slot.
   - C++ RAII automatically deallocates orphaned lookup tables once the last referencing firm either exits or innovates away from them.

3. **Immunity to Bit-Width Overflow ($N > 64$ Across $T = 120+$ Periods)**:
   A firm lineage begins with $N = 1$ component and can add up to 1 component per period via Gear 2 architectural innovation, giving $N \le 1 + T$. In Experiment 2 ($T = 120$), $N$ can reach $121$ (and is unbounded if $T$ is extended). Fixed-width `uint64_t` keys silently overflow whenever a characteristic's polygeny $K_f$ exceeds 64, and `__uint128_t` is both non-portable and still capped at 128. `std::string` keys of `'0'`/`'1'` characters never overflow.

4. **Small String Optimization (SSO) & Reusable `key_buf`**:
   `std::string` stores short keys inline without heap allocation via SSO (up to 15 bytes on GCC/libstdc++, up to 22 bytes on Clang/libc++), which covers virtually all of Experiment 1 ($T = 30$) and early-to-mid Experiment 2. In addition, the engine threads a single reusable `std::string key_buf` through `eval_char_perf()` and `eval_all_perf()`, eliminating per-lookup heap allocation on hash-table cache hits even when $K_f > 15$.

5. **Sparse `poly_idx` + `pleio` Isomorphism for Matrix $A$**:
   In [co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R), the dense $F \times N$ binary architecture matrix $A$ is accessed in only three ways:
   - `which(A[f, ] == 1L)` (polygeny indices of trait $f$),
   - `colSums(A)` (pleiotropy $P_n$ of each component $n$, used exclusively in `calc_modularity()`), and
   - `ncol(A)` (component count $N$).
   
   Storing `poly_idx[f]` (ascending 0-based component indices) and `pleio[n]` (`int` column sum) alongside `int N` is 100% isomorphic to $A$, avoids $O(N)$ row scans in every `eval_char_perf()` and Gear 1 neighbor check, and updates in $O(|\text{affected}|)$ time upon Gear 2 success.

6. **Vector Reallocation Safety During Entry**:
   In Experiment 2 Step 5 (`allow_entry == true`), `firms` grows dynamically via `push_back`. The engine explicitly constructs `Firm entrant = imitate_firm(firms[parent_idx], ...);` *before* calling `firms.push_back(std::move(entrant));` so that vector reallocation cannot invalidate the `const Firm&` reference to `firms[parent_idx]`.

---

## 4. Line-by-Line / Function-by-Function Crosswalk

### Master Crosswalk Table

| Original Chunk & Lines in `R/co_evolution_replication.R` | Translated File(s) | Translated Symbol(s) / Target(s) | Behavioral Notes |
|---|---|---|---|
| `# ---- setup ----` ([L1–L26](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L1-L26)) | [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `tar_option_set()`, `crew_controller_local()`, `f_chars`, `n_cons`, `n_reps`, `n_chunks` | Replaces `future::plan(multisession, 6L)` with 10-worker `crew` controller and `seed = 2026L`. |
| `theme_icc()`, `regime_colors` ([L28–L46](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L28-L46)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R) | `theme_icc()`, `regime_colors` | Verbatim copy. |
| `calc_modularity()` ([L50–L54](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L50-L54)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `calc_modularity(const Firm&, int)` | $M = 1 - \frac{1}{N} \sum_{n=1}^{N} \log_F(P_n)$ via `std::log(pleio[n]) / std::log(F_chars)`. |
| `eval_char_perf()` ([L58–L69](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L58-L69)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `eval_char_perf(Firm&, int, const std::vector<uint8_t>&, std::string&)` | Lazy `unordered_map` lookup using `poly_idx[f]`; draws `R::unif_rand()` on miss and inserts. |
| `eval_all_perf()` ([L72–L74](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L72-L74)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `eval_all_perf(Firm&, int, std::string&)` | Loops `f = 0 .. F_chars - 1` in ascending order, updating `firm.w[f]`. |
| `init_firm()` ([L77–L95](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L77-L95)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `init_firm(int, std::string&)` | $N = 1$, `pleio = {F_chars}`, `poly_idx[f] = {0}`, 1 random bit, `F_chars` fresh `LookupTable`s, `last_beta = 1/F`, `attempts_cur = 0`, evaluates `w`. |
| `build_beta_matrix()` ([L98–L104](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L98-L104)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `build_beta_matrix(const std::vector<int>&, double, int, std::vector<double>&)` | $B_{i, f_i} = \beta^{\text{mode}}_t$; $B_{i, f \ne f_i} = (1 - \beta^{\text{mode}}_t)/(F - 1)$. |
| `imitate_firm()` ([L107–L129](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L107-L129)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `imitate_firm(const Firm&, int, std::string&)` | Copies `N`, `poly_idx`, `pleio`, and `shared_ptr` `tables`; draws fresh `x` of length `N`; resets `resources = 0`, `zero_streak = 0`, `last_beta = 1/F`, `attempts_cur = 0`; evaluates `w`. |
| `innovate_firm()` ([L133–L210](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L133-L210)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `innovate_firm(Firm&, int, std::string&)` | Focal trait selection (`1e-12` tolerance), Gear 1 greedy 1-bit flip on `poly_idx[f_star]`, Gear 2 Altenberg constructional selection while `resources > 0`. |
| `run_simulation()` ([L213–L322](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L213-L322)) | [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) | `run_simulation_cpp()`, `run_simulation_batch_cpp()` | Core simulation loop writing directly into pre-allocated output vectors; batch runner adds `rep` column and periodic `Rcpp::checkUserInterrupt()`. |
| `# ---- run-exp1 ----` ([L324–L361](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L324-L361)) | [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `build_exp1_regimes()`, `build_exp1_grid()`, `run_exp1_chunk()`, `summarize_exp1()`; targets `exp1_regimes`, `exp1_grid`, `exp1_raw`, `exp1_sum` | 4 regimes, $T = 30$, `allow_entry = FALSE`, 40 dynamic branches $\to$ `exp1_sum`. |
| `# ---- fig3 ----` ([L363–L388](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L363-L388)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `plot_fig3(exp1_sum)`; target `fig3` | Panel A: `n_firms` vs `t`; Panel B: `modularity` across regimes at $t \in \{5, 15, 30\}$. |
| `# ---- fig4 ----` ([L390–L415](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L390-L415)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `plot_fig4(exp1_sum)`; target `fig4` | Panel A: `resources` vs `t`; Panel B: `components` ($N$) across regimes at $t \in \{5, 15, 30\}$. |
| `# ---- fig5 ----` ([L417–L436](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L417-L436)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `plot_fig5(exp1_sum)`; target `fig5` | Panel A: `attempts` vs `t`; Panel B: `new_pleio` vs `t` (`na.rm = TRUE`). |
| `# ---- run-exp2 ----` ([L438–L476](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L438-L476)) | [R/tar_simulation.R](file:///home/bmh/Research/co_evolution/R/tar_simulation.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `make_schedule()`, `build_exp2_schedules()`, `build_exp2_grid()`, `run_exp2_chunk()`, `summarize_exp2()`; targets `exp2_schedules`, `exp2_grid`, `exp2_raw`, `exp2_sum` | 3 schedules, $T = 120$, `allow_entry = TRUE`, `n_entrants = 3L`, 30 dynamic branches $\to$ `exp2_sum`. |
| `# ---- fig6 ----` ([L478–L499](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L478-L499)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `plot_fig6(exp2_sum)`; target `fig6` | Baseline (`30-60-90`) with dashed vertical lines at $t \in \{30, 60, 90\}$: `n_firms` & `leader_share`. |
| `# ---- fig7 ----` ([L501–L526](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L501-L526)) | [R/tar_plotting.R](file:///home/bmh/Research/co_evolution/R/tar_plotting.R), [_targets.R](file:///home/bmh/Research/co_evolution/_targets.R) | `sched_colors`, `plot_fig7(exp2_sum)`; target `fig7` | Schedule comparison across `Baseline`, `Early`, `Late`: `n_firms` & `modularity`. |

### Period-by-Period State Transition Mechanics (`run_simulation` $\to$ `src/sim_engine.cpp`)

Within each replication, the engine initializes $I = 10F$ consumers with fixed minimum utility thresholds $W^i \sim U(0, 1)$ ([L221](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L221)) and deterministic modal traits $f_i = ((i - 1) \bmod F) + 1$ ([L222](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L222)), followed by $F$ initial firms via `init_firm()` ([L225](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L225)). All 7 metric output columns are pre-initialized to `NA_REAL`. For each period $t = 1, \dots, T$:

1. **Consumer Preferences & Active Firms** ([L241–L245](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L241-L245)):
   Constructs $B^{(t)}$ from `beta_schedule[t]`. Collects `alive_idx`; if no firms are alive, breaks out of the period loop (leaving remaining periods as `NA_REAL`).
2. **Market Selection** ([L248–L260](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L248-L260)):
   Computes consumer utility $U_{i,k} = \sum_{f=1}^{F} B^{(t)}_{i,f} \, w_{k,f}$ for each active firm $k$. Each consumer $i$ selects the highest-utility firm `best_pos[i]` with random tie-breaking, and buys if and only if $U_{i,\text{best\_pos}[i]} \ge W^i$. Sales $s_k$ are tallied across buyers.
3. **Resources, Customer Preferences & Bankruptcy** ([L263–L278](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L263-L278)):
   For each active firm $k$: `resources += s_k`. If $s_k > 0$, resets `zero_streak = 0` and updates `last_beta` to the mean preference vector of its buyers. If $s_k = 0$, increments `zero_streak`; if `zero_streak >= 3`, marks `alive = false`.
4. **Pre-Innovation Metric Recording** ([L281–L290](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L281-L290)):
   Re-collects surviving firms `surv_idx`. If `n_surv > 0`, records `n_firms`, mean `modularity`, mean `resources`, mean `components`, and `leader_share` (`100 * max(sales) / sum(sales)` if `sum(sales) > 0`, else `0`). If `n_surv == 0`, the period's metrics remain `NA_REAL`.
5. **Two-Gear Firm Innovation** ([L293–L308](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L293-L308)):
   For each surviving firm in `surv_idx`:
   - *Search direction*: selects `f_star` uniformly at random from $\{f : |\bar{\beta}_f - \max_g \bar{\beta}_g| < 10^{-12}\}$.
   - *Gear 1 (Component innovation)*: iterates over `n` in `poly_idx[f_star]` in ascending order, flipping `x[n]` in-place, evaluating `eval_char_perf(firm, f_star, x)`, and flipping back. Tracks the strictly improving neighbor (`w_cand > best_w`). If any neighbor improves `w[f_star]`, commits the best 1-bit flip, recomputes all traits via `eval_all_perf()`, and ends innovation for this period without resetting `attempts_cur`.
   - *Gear 2 (Architectural innovation)*: if Gear 1 finds no improvement, computes `old_score = sum(last_beta * w)` and loops while `resources > 0`: decrements `resources`, increments `attempts_cur`, draws `F_chars` independent $\text{Bernoulli}(0.5)$ flags via `R::rbinom(1.0, 0.5)`, forces `new_col[f_star] = 1`, redraws `w_new[f] ~ U(0, 1)` for `f in affected`, and checks `new_score > old_score`. On first success, appends a random bit `new_bit` to `x`, updates `N`, `poly_idx`, and `pleio`, allocates fresh `LookupTable`s only for `f in affected` with `key_f -> w_new[f]`, records `attempts = attempts_cur` and `new_pleio = |affected|`, resets `attempts_cur = 0`, and stops.
   
   Across all surviving firms that achieved a Gear 2 success in period $t$, records the mean `attempts` and mean `new_pleio` (otherwise both remain `NA_REAL`).
6. **Entry via Imperfect Imitation** ([L311–L318](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L311-L318)):
   When `allow_entry == true` and `sum(sales) > 0`, draws `n_entrants` parent firms with replacement from `alive_idx` with probabilities proportional to `sales`, and appends `imitate_firm(firms[parent_idx])` to `firms`.

---

## 5. Alignment & Possible Misalignment Audit vs. `R/co_evolution_replication.R`

### Core RNG Hygiene Rule

All C++ exports in [src/sim_engine.cpp](file:///home/bmh/Research/co_evolution/src/sim_engine.cpp) rely on `{Rcpp}`'s automatic `RNGScope` and invoke **exclusively** R's single-threaded C RNG API (`R::unif_rand()`, `R::rbinom()`). The engine never uses C++ `<random>` (`std::mt19937`), `std::rand()`, or OpenMP multithreading over R's RNG. This guarantees full compatibility with R's `"L'Ecuyer-CMRG"` generator and `{targets}` per-branch deterministic seeding.

### Catalog of Subtle Numerical & RNG Trajectory Differences

Because of low-level implementation differences between base R's internal C routines, BLAS, and standalone C++17, individual replication trajectories are **not** bit-for-bit identical to [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R), even under the same seed `2026`. Every known source of trajectory divergence is cataloged below; all five preserve the exact theoretical probability distributions and Monte Carlo expectations across `N_REPS = 10000L`.

| # | Mechanism | Pure R (`R/co_evolution_replication.R`) | `{targets}` + `{Rcpp}` Translation | Impact on Monte Carlo Curves |
|---|---|---|---|---|
| **1** | **Parallel RNG stream partitioning** | `furrr_options(seed = TRUE)` assigns one L'Ecuyer-CMRG substream per replication (`rep_i`). | `tar_option_set(seed = 2026L)` seeds each dynamic chunk branch (`exp1_raw`, `exp2_raw`) deterministically from the target/branch name and global seed; replications within a chunk consume that branch's stream sequentially. | **None** (identical i.i.d. sampling distribution across $10{,}000$ replications; fully reproducible across runs). |
| **2** | **Discrete uniform sampling (`sample(0:1, ...)` & `sample.int(k, 1L)`)** | R 3.6+ `sample.int(k)` uses `R_unif_index(k)` (rejection-sampled bit/modulo extraction on 32-bit scaled `unif_rand()`, extracting the lowest bit for $k = 2$). | Binary draws ([L79](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L79), [L112](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L112), [L184](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L184)) use `R::unif_rand() < 0.5 ? 0 : 1` (highest bit); focal trait tie-breaking ([L140](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L140)) uses `floor(R::unif_rand() * size)` clamped `< size`. | **None** (exact uniform distribution on $\{0, 1\}$ and $\{1, \dots, k\}$; different draw-by-draw trajectory). |
| **3** | **Weighted entrant parent sampling (`sample(..., prob = probs)`)** | Base R's `ProbSampleReplace` ([L314](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L314)) sorts `probs` in descending order before inverse-CDF lookup. | C++ draws `double target = R::unif_rand() * total_sales` and scans cumulative integer `sales[k]` directly in `alive_idx` order. | **None** (exact probabilities $p_k = s_k / \sum_j s_j$; integer accumulation avoids division rounding and guarantees `sales[k] > 0`; different draw-by-draw trajectory). |
| **4** | **Floating-point accumulation (`B %*% W_prod` & `colMeans`)** | `B %*% W_prod` ([L249](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L249)) dispatches to BLAS `dgemm` (SIMD/FMA reordering); `colMeans()` ([L271](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L271)) accumulates in 80-bit `LDOUBLE` extended precision on x86_64. | C++ accumulates scalar IEEE-754 64-bit `double` inner products and buyer means in ascending loop order. | **Negligible** ($\sim 10^{-16}$ ULP rounding difference; cannot materially affect expectations, though theoretically capable of flipping a knife-edge comparison). |
| **5** | **`max.col(..., ties.method = "random")` tie tolerance & RNG consumption** | Base R's `src/appl/maxcol.c` ([L251](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L251)) treats two utilities as tied within a **relative tolerance of `1e-5`** (not exact equality) and resolves ties via reservoir sampling consuming `R::unif_rand()` per tie. | `src/sim_engine.cpp` explicitly reproduces base R's `1e-5` relative tolerance (`1e-5 * std::max(std::abs(row_max), std::abs(val))`) with reservoir sampling via `R::unif_rand()`. | **Matched by design** (critical for Experiment 2, where entrants imitating incumbents frequently draw identical bitstrings and utilities; only the $\sim 10^{-16}$ ULP difference from item 4 could ever alter a boundary case). |

### Verification of Verbatim Substantive Behavior Preservation

All substantive model behaviors of [R/co_evolution_replication.R](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R) are preserved **verbatim** with zero algorithmic alteration:

| Substantive Behavior | Original Reference | Preserved in Translation? |
|---|---|---|
| **Cross-period `attempts_cur` persistence**: increments on every Gear 2 attempt, persists across periods if resources hit 0, is **not** reset on Gear 1 success, and resets to `0` **only** on Gear 2 success | [L91](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L91), [L158–L162](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L158-L162), [L170](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L170), [L197–L198](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L197-L198) | **Yes (1:1)** |
| **Deterministic `modal_chars`**: `rep(seq_len(F_chars), length.out = I_cons)` assigning exactly 10 consumers to each characteristic | [L222](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L222) | **Yes (1:1)** |
| **Random tie-breaking**: focal trait selection with `1e-12` absolute tolerance and consumer utility maximization with `max.col` `1e-5` relative tolerance | [L138–L140](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L138-L140), [L251](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L251) | **Yes (1:1)** |
| **Pre-innovation & pre-entry metric recording**: `n_firms`, `modularity`, `resources`, `components`, and `leader_share` recorded after Step 3 (sales/bankruptcy) and **before** Step 4 (innovation) and Step 5 (entry); `attempts` and `new_pleio` recorded after Step 4; `NA_real_` retained when `n_surv == 0`, upon extinction `break`, or when no Gear 2 success occurs | [L245](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L245), [L280–L308](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L280-L308) | **Yes (1:1)** |
| **Leader market share formula**: `if (sum(sales) > 0) 100 * max(sales) / sum(sales) else 0`, recorded whenever `n_surv > 0` | [L289](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L289) | **Yes (1:1)** |
| **Transition schedule index intervals**: `1:t1 -> 1.0`, `(t1 + 1):t2 -> 0.7`, `(t2 + 1):t3 -> 0.5`, `(t3 + 1):T_tot -> 1 / F_chars` for Baseline (`30-60-90`), Early (`15-60-105`), and Late (`45-60-75`) | [L439–L452](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L439-L452) | **Yes (1:1)** |
| **Gear 1 greedy local search & caching**: ascending `poly_idx` scan, strict `w_cand > best_w`, winning `f_star` key already cached before `eval_all_perf()` | [L143–L162](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L143-L162) | **Yes (1:1)** |
| **Gear 2 `rbinom` draw order**: draws `F_chars` Bernoulli(0.5) values (including `f_star`) before overwriting `new_col[f_star] = 1` | [L173–L174](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L173-L174) | **Yes (1:1)** |
| **Bankruptcy rule**: `zero_streak` resets to `0` on any positive sale (`s_k > 0`) and increments on zero sales; firm exits (`alive = FALSE`) once `zero_streak >= 3` | [L268–L277](file:///home/bmh/Research/co_evolution/R/co_evolution_replication.R#L268-L277) | **Yes (1:1)** |

---

## 6. Usage Reference (Static)

> **Note**: The commands below are provided as a static reference for running and inspecting the pipeline from the project root (`/home/bmh/Research/co_evolution`).

### Inspecting the Pipeline Before Execution

```r
# List all targets, commands, dynamic branching patterns, and deployment modes
targets::tar_manifest(fields = c(name, command, pattern, deployment))

# Visualize the full target dependency graph (DAG)
targets::tar_visnetwork()

# Check which targets are currently outdated
targets::tar_outdated()
```

### Running the Pipeline

```r
# Execute the full pipeline (compiles src/sim_engine.cpp once on main,
# then dispatches 40 Exp 1 chunks and 30 Exp 2 chunks across 10 crew workers)
targets::tar_make()

# Monitor build progress or inspect metadata after completion
targets::tar_progress()
targets::tar_meta(fields = c(name, seconds, bytes, format))
```

### Reading Results and Publication Figures

```r
# Retrieve aggregated summary tables
exp1_sum <- targets::tar_read(exp1_sum)
exp2_sum <- targets::tar_read(exp2_sum)

# Retrieve and render publication figures (patchwork / ggplot2 objects)
targets::tar_read(fig3)
targets::tar_read(fig4)
targets::tar_read(fig5)
targets::tar_read(fig6)
targets::tar_read(fig7)
```
