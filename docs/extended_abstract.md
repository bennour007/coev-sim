# Who Shapes the Product: Customers or Investors?
## Continuous Demand Heterogeneity and Dual-Stakeholder Governance in the Co-Evolution of Market Structure and Product Architecture

### Abstract

In evolutionary models of industry lifecycles, consumers typically perform three coupled governance functions at once: they *select* surviving firms, *fund* R&D budgets, and *steer* architectural search. Building on an Overview, Design concepts, and Details (ODD) replication of Frenken and Romagnoli (2026), we extend their closed-cohort baseline (Experiment 1) along two dimensions to ask: *when customers and investors want different things from the same product, whose preferences govern market concentration and product modularity?* First, we generalize consumer preference heterogeneity from four discrete regimes to a continuous world-level parameter $\beta \sim U(1/7, 1)$ with randomized niche sizes over an extended $T = 120$ horizon, uncovering a shifting modularity peak and correcting a right-censoring artifact in reported R&D search costs. Second, we introduce 70 investors with preference concentration $\alpha \sim U(1/7, 1)$, relative payment $p \sim U(0, 2)$, and multi-period commitment over seven investor-specific features coupled to the same underlying components as seven customer features. Across 60,000 matched Common-Random-Number worlds spanning four experimental batches, we isolate pure liquidity effects from stakeholder steering conflict and investor patience.

---

## 1. Background and Departure from Frenken & Romagnoli (2026)

Frenken and Romagnoli (2026) (*Industrial and Corporate Change*, doi:10.1093/icc/dtag047) demonstrate that industry shakeouts and product modularity can co-evolve endogenously without economies of scale, price competition, or forward-looking architectural foresight. In their generalized NK framework, demand heterogeneity—how strongly consumers concentrate weight $\beta^{\text{mode}}$ on a single focal characteristic rather than spreading attention across all $F = 7$ attributes—governs both submarket survival and constructional selection. Under diffuse preferences ($\beta^{\text{mode}} = 1/F$), generalist competition triggers severe shakeouts while abundant monopoly revenues fund low-pleiotropy component additions that modularize the product; under polarized preferences ($\beta^{\text{mode}} = 1$), fragmented niches sustain multiple specialist firms that accept high-pleiotropy side effects on non-focal traits.

Crucially, customers in Frenken and Romagnoli (2026) hold an uncontested monopoly over firm governance: buying a unit simultaneously **selects** the firm against bankruptcy, **funds** one trial of architectural innovation, and **steers** internal search toward the buyer's preferred traits. In technology-intensive ventures, however, external investors share all three functions while evaluating distinct criteria—such as scalability, platform defensibility, or technical elegance—implemented through the *same* physical or software components that deliver end-user utility.

To isolate how dual-stakeholder governance reshapes survival and architecture without confounding turnover from exogenous firm entry and imitation, we scope our study to **Experiment 1** (an initial cohort of $J = 7$ firms with no subsequent entry) and introduce two cumulative extensions:

1. **Continuous Preference Heterogeneity and Extended Horizon ([NEW 1]):** Rather than evaluating four discrete values $\beta^{\text{mode}} \in \{1/7, 0.5, 0.7, 1.0\}$ over $T = 30$ periods with deterministic 10-customer niches, each simulated world draws $\beta \sim U(1/7, 1)$ continuously, assigns customer focal traits uniformly at random, and runs for $T = 120$ periods recorded at $t \in \{15, 30, 60, 120\}$.
2. **Dual-Stakeholder Governance and 14-Feature Architecture ([NEW 2]):** We expand the generalized NK architecture from $F = 7$ customer features to $2F = 14$ features—seven customer attributes and seven investor attributes—mapped to the *same* component bit-string. Alongside 70 customers paying $1$ per period, 70 investors with preference concentration $\alpha \sim U(1/7, 1)$, per-period payment $p \sim U(0, 2)$, and multi-period commitment jointly fund survival and steer search.

---

## 2. Model Overview and Experimental Design (ODD Framework)

### 2.1 Entities, State Variables, and Scales

The model evolves in discrete periods $t = 1, \dots, 120$ over four entities:

- **Products (Dual-Block Generalized NK):** Each firm $j$ produces a variety with $N_j(t)$ binary components $x_j \in \{0, 1\}^{N_j}$ (initialized at $N_j(0) = 1$ maximally pleiotropic component linked to all 14 rows). A $14 \times N_j$ binary architecture matrix $A_j$ maps components into $F = 7$ customer performances $w_{j,1}, \dots, w_{j,7} \in [0, 1]$ and $F = 7$ investor performances $v_{j,1}, \dots, v_{j,7} \in [0, 1]$, each drawn independently from $U(0, 1)$ for every distinct bit configuration of its polygeny set.
- **Customers ($I = 70$):** Each customer $i$ holds a reservation threshold $\underline{W}^i \sim U(0, 1)$, a randomly drawn focal feature $f_i \in \{1, \dots, 7\}$, and weights $\beta_f^i = \beta$ for $f = f_i$ and $(1 - \beta)/(F - 1)$ otherwise, scoring firm $j$ as $W_j^i = \sum_{f=1}^7 \beta_f^i w_{j,f}$. Customers re-evaluate active firms every period and pay $c_{\text{cust}}$ per purchase.
- **Investors ($K = 70$):** Mirroring customers on rows $8, \dots, 14$, each investor $k$ holds threshold $\underline{V}^k \sim U(0, 1)$, focal feature $g_k \in \{1, \dots, 7\}$, and focus $\alpha \sim U(1/7, 1)$, scoring firm $j$ as $V_j^k = \sum_{g=1}^7 \alpha_g^k v_{j,g}$. Investors pay $c_{\text{inv}}$ per period and commit to a chosen firm for $L$ periods ($L = 3$ with staggered $24 / 23 / 23$ cohort activation in $t \in \{1, 2, 3\}$, or $L = 1$ with full activation at $t = 1$), unlocking immediately if their backed firm exits.
- **Firms ($J_0 = 7$, no entry):** Each firm maintains its private NK fitness tables, continuous cash stock $R_j(t) \ge 0$, consecutive zero-income counter $z_j(t)$, 14-element steering vector $\omega_j(t)$, cumulative architectural attempt counter, and period-1 commercial status ($S_{j,1} = 0$ marking early losers).

### 2.2 Process Overview and Scheduling

Each period $t$ executes seven sequential steps:

1. **Investor Selection:** Uncommitted active investors evaluate surviving firms and back $j^* = \arg\max_j V_j^k$ provided $V_{j^*}^k \ge \underline{V}^k$, locking in for $L$ periods (or remaining uncommitted if no firm clears $\underline{V}^k$).
2. **Customer Selection:** Every customer purchases one unit from $j^* = \arg\max_j W_j^i$ provided $W_{j^*}^i \ge \underline{W}^i$.
3. **Income Accounting:** With $S_j$ unit sales and $B_j$ investor backers, firm $j$ receives total income $Y_j = c_{\text{cust}} S_j + c_{\text{inv}} B_j$, increasing cash $R_j \leftarrow R_j + Y_j$.
4. **Survival and Exit:** Firms with $Y_j > 0$ reset $z_j = 0$; firms with $Y_j = 0$ increment $z_j$ and exit permanently when $z_j \ge 3$. (Pre-innovation market and architectural snapshots are recorded here at $t \in \{15, 30, 60, 120\}$, recording $0$ active firms on total extinction.)
5. **Target Selection:** Surviving firms with $Y_j > 0$ update their 14-element preference vector $\omega_j$ and pick the focal feature $f^* = \arg\max_{r \in \{1,\dots,14\}} \omega_{j,r}$ (retaining their last observed $\omega_j$, or a payment-weighted prior before first income, during zero-income grace periods).
6. **Component Innovation (Free Search):** Firm $j$ tests all 1-bit flips among components affecting $f^*$ and greedily adopts the single flip yielding the largest strict gain in $f^*$. If successful, search stops for period $t$.
7. **Architectural Innovation (Paid Constructional Selection):** If stuck on a local peak, firm $j$ spends $1$ cash unit per trial while $R_j \ge 1$ to test appending component $N_j + 1$, linked to $f^*$ with certainty and to each of the other 13 features independently with probability $0.5$. Affected feature performances are redrawn, and the component is adopted as soon as it strictly improves stakeholder-weighted quality $\sum_{r=1}^{14} \omega_{j,r} u_{j,r}$.

### 2.3 Key Design Mechanisms and Modularity Metrics

Search direction and constructional selection are governed by the revenue-weighted stakeholder vector:

$$
\omega_j = \frac{c_{\text{cust}} S_j \bar{\beta}_j + c_{\text{inv}} B_j \bar{\alpha}_j}{Y_j}, \qquad Y_j = c_{\text{cust}} S_j + c_{\text{inv}} B_j,
$$

where $\bar{\beta}_j$ (supported on rows $1\dots 7$) and $\bar{\alpha}_j$ (supported on rows $8\dots 14$) are the mean preference vectors of firm $j$'s current customers and backers. Because components touch both blocks simultaneously, an architectural addition that delights customers can be vetoed by investors—or vice versa—whenever cross-block pleiotropy degrades the other group's focal traits.

Following Frenken (2006), system modularity is $M = 1 - \frac{1}{N}\sum_{n=1}^N \log_F P_n$, where $P_n$ is component $n$'s pleiotropy. We track two complementary versions: **customer-block modularity** ($F = 7$, restricting to components touching at least one customer feature, directly comparable to the original paper) and **whole-product modularity** ($2F = 14$ across all $N_j$ components, treating $\beta$ and $\alpha$ symmetrically).

### 2.4 Matched-World Experimental Design and Statistical Safeguards

To separate liquidity, preference governance, and commitment without Monte Carlo noise, we pre-generate exogenous worlds (initial firm architectures, customer/investor thresholds and favourites, and world draws $\beta, \alpha, p$) under Common Random Numbers across four batches totaling 60,000 runs:

| Batch | Regime Description | Customer Pays ($c_{\text{cust}}$) | Investor Pays ($c_{\text{inv}}$) | Investor Commitment | Matched Worlds |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **A. Original [NEW 1]** | Continuous-$\beta$ customer baseline | $1$ | $0$ (inactive) | None | $1\dots 10{,}000$ |
| **B. Self-Funded** | Customers inject investor-equivalent cash | $1 + p$ | $0$ (inactive) | None | $1\dots 10{,}000$ |
| **C. Investors [NEW 2]** | Dual governance with patient backers | $1$ | $p$ | $3$ periods (staggered) | $1\dots 30{,}000$ |
| **D. Impatient Investors** | Dual governance with footloose backers | $1$ | $p$ | $1$ period | $1\dots 10{,}000$ |

Three pairwise contrasts isolate distinct mechanisms on identical starting worlds ($1\dots 10{,}000$): **B − A** measures *more money* (pure R&D liquidity with unchanged customer steering); **C − B** measures *whose money* (holding potential market budget fixed while splitting governance across conflicting feature blocks); and **C − D** measures *investor patience* (3-period lock-in versus 1-period re-contracting).

Before analyzing experimental effects, the engine is anchored by three pre-run validation benchmarks: (1) Batch A at discrete $\beta \in \{1/7, 0.5, 0.7, 1.0\}$ at $t = 30$ reproduces the paper's benchmark trajectories under both deterministic and randomized favourites; (2) Batch C at $p = 0$ identically matches Batch A; and (3) Batch D at $p = 1$ exhibits exact symmetry between $\beta$ and $\alpha$. Across all analyses, **one world constitutes one independent observation**; unweighted survivor averages are paired with **customer-sales-weighted means** so investor-subsidized non-sellers cannot masquerade as market-wide architectural shifts; and stakeholder influence is quantified via an ANOVA finite-sample bias-corrected taste-strength estimator across $B$ taste bins (accompanied by nonparametric bootstrap confidence intervals):

$$
\widehat{\text{Strength}}_\tau(p) = \sqrt{\max\!\left(0,\; \operatorname{Var}_k(\hat{\mu}_k) - \frac{1}{B}\sum_{k=1}^{B}\frac{s_k^2}{n_k}\right)}, \qquad \tau \in \{\beta, \alpha\},
$$

preventing finite-sample bin variance from artificially inflating $\widehat{\text{Strength}}_\alpha(0)$ or distorting comparisons between 30,000-world Batch C and 10,000-world Batch D.

---

## 3. How to Read the Results and Comparison to the Original Paper

### 3.1 Part I: The Original Paper Made Continuous (Batch A, Figures 1–3)

- **Figure 1 (Firms Alive vs. Paper Figure 3A):** Plots surviving firms across continuous $\beta \in [1/7, 1]$ at $t \in \{15, 30, 60, 120\}$. The $t = 30$ curve smoothly interpolates the paper's four discrete regimes, rising monotonically as sharper preference concentration carves out protected specialist submarkets. Overlaying deterministic 10-per-feature favourites ($\approx 1.25, 2.25, 2.75, 4.4$ firms) against Multinomial random favourites ($\approx 1.0, 1.4, 2.3, 4.8$ firms) reveals why demographic randomness slightly intensifies intermediate shakeouts: unevenly sampled niches starve undersized specializations early while reinforcing crowded ones.
- **Figure 2 (Modularity Dynamics vs. Paper Figure 3B):** Tracks unweighted and sales-weighted customer-block modularity alongside each horizon's peak $\beta^*(t)$. Whereas Frenken and Romagnoli (2026) report an inverted-U modularity peak at $\beta = 0.5$ at $t = 30$, viewing $t = 15, 30, 60, 120$ together shows that $\beta = 0.5$ is a transient cross-section rather than a structural constant: as cumulative cash allows narrower niche firms to complete low-pleiotropy architectural searches later in the lifecycle, $\beta^*(t)$ drifts rightward toward higher $\beta$. Comparing unweighted and sales-weighted panels confirms whether modular designs belong to market leaders or marginal survivors.
- **Figure 3 (Underlying Mechanisms and the Figure 5A Right-Censoring Correction):** Decomposes modularity into accumulated cash, component count, architectural search trials per added component, and new-component pleiotropy. Crucially, tracking **cumulative uncensored attempts** across periods overturns a secondary proposition in Frenken and Romagnoli's Figure 5A. Because the original paper reset its trial counter each period and recorded only periods containing a success, cash-rich monopolists at $\beta = 1/7$ (holding 400–800 cash units) completed roughly 39 uncensored trials inside one period, whereas cash-poor niche specialists at $\beta = 1.0$ (earning 10–15 units per period with near-zero savings) had roughly 200-trial searches truncated across ~15 consecutive failed periods—appearing in Figure 5A only when lucky enough to succeed within ~10 trials. Plotting uncensored cumulative trials exposes that *"ideas getting harder to find"* is actually steepest in specialized 1D niches where focal performance saturates near $w_{f^*} \to 1$.

### 3.2 Part II: Customers vs. Investors (Batches B, C, and D, Figures 4–10)

- **Figure 4 (Two Tastes Side by Side) and Figure 5 (The Contest — Main Result):** Figure 4 plots firm survival and whole-product modularity against $\beta$ (left) and $\alpha$ (right) across four bands of investor payment $p$; flattening $\beta$-slopes paired with steepening $\alpha$-slopes signal governance transfer from customers to backers. Figure 5 distills these slopes into $\widehat{\text{Strength}}_\beta(p)$ versus $\widehat{\text{Strength}}_\alpha(p)$ over $p \in [0, 2]$. At $p = 0$, $\widehat{\text{Strength}}_\alpha(0) \approx 0$. Where the curves cross defines the governance parity point: crossing at $p < 1$ implies investors dominate even as minority funders (via multi-period commitment or niche rescue); crossing at $p > 1$ implies investors require deeper pockets than customers to overcome commercial selection; never crossing implies enduring customer sovereignty. Evaluating survival and modularity side by side reveals whether investors can govern *who survives* without governing *how the product is built* (or vice versa).
- **Figure 6 (The $\beta \times \alpha$ Interaction Map near Equal Pay, $p \in [0.8, 1.2]$):** Two-dimensional heatmaps over $(\beta, \alpha)$ distinguish additive dominance—vertical bands when only $\beta$ matters, horizontal bands when only $\alpha$ matters—from non-linear stakeholder synergy or conflict visible as diagonal ridges or isolated islands (e.g., high modularity emerging only when both groups share intermediate or aligned concentration).
- **Figure 7 (More Money vs. Different Money, Batches A–B–C):** Plots survival and customer-block modularity over $p$. The vertical gap **B − A** isolates pure R&D liquidity (richer customer-steered firms), whereas **C − B** isolates governance divergence when the extra capital answers to $\alpha$ instead of $\beta$. Where B and C overlap, investors act merely as passive cash; where C separates from B, investor preferences actively redirect market and architectural evolution.
- **Figure 8 (Can Early Losers Be Saved?):** Tracks firms with zero period-1 sales across three mutually exclusive fates—*dead*, *alive without customers* (zero sales over the trailing three periods), and *alive with customers*—alongside the survival rate of period-1 commercial winners. A rise in *alive with customers* from A/B to C indicates that patient capital rescues viable late-blooming innovators from premature shakeout; a rise confined to *alive without customers* signals "zombie" investor subsidization; and any drop in early-winner survival quantifies crowding-out of commercially validated incumbents.
- **Figure 9 (Cross-Block Architectural Decoupling / Spillover):** Measures how many features of the *opposite* stakeholder block each newly accepted component touches, benchmarked against the pure-chance baseline of $7 \times 0.5 = 3.5$. Trajectories below $3.5$ demonstrate endogenous architectural decoupling—constructional selection weeding out cross-block interference so the product splits into separate customer-facing and investor-facing modules—whereas values above $3.5$ indicate selection for dual-purpose pleiotropic components.
- **Figure 10 (Investor Patience, Batch C vs. Batch D):** Overlays the Figure 5 contest curves for 3-period committed investors (Batch C) against 1-period footloose investors (Batch D). Whenever $\widehat{\text{Strength}}_\alpha(p)$ lies higher (and crosses $\widehat{\text{Strength}}_\beta(p)$ earlier) in Batch C than in Batch D, multi-period commitment itself grants investors structural leverage beyond the dollar size of their checks by stabilizing firm target selection $\omega_j$ across consecutive search cycles.

---

## 4. Limitations and Future Improvements

While our matched-world design cleanly separates liquidity, preference steering, and commitment, it inherits stylizations that motivate five high-value extensions:

1. **Re-Coupling with Experiment 2 Industry-Lifecycle Dynamics:** Our design intentionally freezes entry and holds $(p, \beta, \alpha)$ time-invariant within each world. Re-introducing endogenous entry via imperfect imitation alongside lifecycle governance schedules—where early venture stages are dominated by high-$p$, high-$\alpha$ investor exploration before transitioning toward mass-market customer selection ($p \to 0$)—would connect venture financing cycles directly to dominant-design emergence.
2. **Endogenous Investor Returns and Capital Budgets:** Investors currently supply exogenous per-period payments $p$ without earning commercial payoffs or exhausting finite funds. Tying investor capital replenishment or valuation expectations to downstream customer sales $S_j(t)$ would introduce realistic feedback costs against indefinitely subsidizing non-selling "zombie" firms.
3. **Tunable Cross-Block Alignment and Correlation:** All 14 feature landscapes are presently independent symmetric draws. Parameterizing positive or negative fitness correlation between customer and investor blocks would distinguish Aligned Deep-Tech markets (where investor technical metrics forecast future user quality) from Extractive/Divergent markets.
4. **Subtractive Modularization and Cost/Price NK Landscapes:** Addressing limitations noted in Frenken and Romagnoli (2026, §5), firms currently alter architecture only by *adding* components and compete solely on quality. Allowing component splitting or removal alongside a parallel process-cost NK landscape would capture architectural streamlining and price–quality competition.
5. **Heterogeneous Investor Horizons Within the Same Market:** Rather than contrasting patient (Batch C) and impatient (Batch D) capital across separate worlds, populating a single market with coexisting short-horizon and long-horizon investors would test whether patient backers specialize in modular deep-tech niches while impatient capital herds into established commercial leaders.
