### Replication Note: Right-Censoring Bias in Architectural Search Costs (Figure 5A)

**Frenken & Romagnoli (2026) mistook *resource censoring* for *low R&D search costs* in Figure 5A—and tracking cumulative attempts (`attempts_cur`) exposes the difference.**

1. **What the authors claim (pp. 14, 16, 21):**
   In Figure 5A, they plot the average number of trials before a successful architectural innovation and find $\beta^{\text{mode}} = 1.0$ flat at **~10 attempts** versus **~39 attempts** for $\beta^{\text{mode}} = 1/F$. From this, they argue that polarized preferences *"keep search costs low, requiring only few attempts"* (p. 14), and attribute declining R&D productivity (*"ideas getting harder to find"*, p. 21) primarily to multi-characteristic trade-offs under diffuse demand.

2. **The survivorship / right-censoring bias in their metric:**
   Their counter resets every period and only records firms *in the period they succeed*:
   - **Diffuse demand ($\beta^{\text{mode}} = 1/F$):** The surviving near-monopolist holds **400–800 unspent resources** (Fig. 4A). It can afford 40+ trials inside a single period until it hits a winner—so its `~39` attempts is **uncensored** (true geometric search cost $1/p$).
   - **Polarized demand ($\beta^{\text{mode}} = 1.0$):** Niche firms only earn **~10–15 resources per period** and carry almost zero savings (Fig. 4A). Once their single focal trait $w_{f^*}$ climbs to $\sim 0.995$, beating it with a $\text{Uniform}(0,1)$ draw takes **$1/p \approx 200$ true attempts**. So for ~15 periods in a row, the firm spends its ~12 resources, fails, and is omitted from Fig. 5A; in the one period it finally gets lucky within its ~15-trial budget, it necessarily succeeds on trial $1 \dots 15$ (mean **~10**).

3. **Why this matters (replication & extension insight):**
   - **Internal proof from the paper itself:** In Fig. 4A–4B, between $t = 15$ and $t = 30$, a $\beta^{\text{mode}} = 1.0$ firm retains no extra savings (spending all ~180–200 incoming sales on search) yet grows from $N = 3.8$ to only $N = 4.6$ (+0.8 components). That is **~230 true attempts per innovation**—nearly **6x costlier** than $\beta^{\text{mode}} = 1/F$, the exact opposite of Fig. 5A.
   - **Theoretical implication:** True R&D diminishing returns (*"ideas getting harder to find"*) are actually **strongest in specialized niches** (because 1D quality rapidly saturates near the upper bound $w_{f^*} \to 1$), whereas multi-attribute markets look costlier per period only because dominant firms have deep enough pockets to complete long searches inside a single period.

Plotting **both** curves side-by-side—*(a) within-period censored attempts (replicating Fig. 5A)* vs. *(b) cumulative uncensored attempts per discovery (`attempts_cur`)*—cleanly demonstrates the measurement artifact and reverses one of the paper's secondary propositions on R&D productivity.
