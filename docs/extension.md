# Who shapes the product: customers or investors?

*Everything comes from the paper unless marked **[NEW 1]** (continuous tastes) or **[NEW 2]** (investors).*

## 1. The question

Frenken and Romagnoli (2026) ask why some industries lose most of their firms early, and why some products become modular. Their answer is **demand heterogeneity**: how customers spread their attention over a product's features.

In their model, customers do three jobs at once: they **select** firms, **fund** their search and **steer** it. We let a second group do the same three jobs.

> When customers and investors want different things from the same product, whose tastes shape the product and the market?

## 2. The model

### The product
A product has components (what the firm builds) and 7 customer features (what people judge). The **architecture** is the table of which component affects which feature. Each feature has a performance between 0 and 1, drawn at random for every combination of the components behind it.

A component that touches many features creates conflict. If components touch few features each, the product is **modular**. Every product starts with one component that touches everything.

**[NEW 2]** The table gets 7 more rows, the investor features. The *same* components affect both blocks, so pleasing one side can hurt the other.

### Customers
There are 70. Each gives weight $\beta$ to a favourite feature and splits the rest equally over the other six. Customer $i$ scores firm $j$:

$$W^i_j=\sum_{f=1}^{7}\beta^i_f\,w_{j,f}$$

Each period, a customer buys one unit of the best product that meets their own minimum standard.

**[NEW 1]** The paper tests four values of $\beta$. We draw one per world, and favourites are random too:

$$\beta\sim U\!\left(\tfrac17,1\right)$$

### Investors **[NEW 2]**
There are 70, built as a mirror of the customers, with focus $\alpha$:

$$V^k_j=\sum_{g=1}^{7}\alpha^k_g\,v_{j,g},\qquad \alpha\sim U\!\left(\tfrac17,1\right)$$

Two things set them apart:
- **Payment.** An investor pays $p$ per period, with $p\sim U(0,2)$ drawn per world. A customer pays 1, so $p=1$ means equal money.
- **Patience.** An investor stays with the chosen firm for 3 periods. Customers choose again every period.

### Firms
There are 7, and no new ones enter. With $S_j$ sales and $B_j$ backers, a firm's income is:

$$Y_j=S_j+p\,B_j$$

In the paper, income is only $S_j$. **[NEW 2]** changes two rules:

- **Survival.** A firm dies after 3 periods in a row with no *income*, instead of no sales.
- **Direction.** The firm listens to everyone who pays, in proportion to what they pay:

$$\omega_j=\frac{S_j\,\bar\beta_j+p\,B_j\,\bar\alpha_j}{Y_j}$$

Here $\bar\beta_j$ and $\bar\alpha_j$ are the average weights of its customers and backers, each covering its own 7 features.

**Example.** A firm has 10 customers and 10 backers, with $p=1$ and $\alpha=\beta=0.5$. Within each group, everyone shares the same favourite. A new idea raises the customers' favourite by 0.10 and lowers the investors' favourite by 0.20.

- **Customers alone:** $0.5\times0.10=+0.05$, accepted.
- **Both:** $0.25\times0.10-0.25\times0.20=-0.025$, rejected.

Same idea, different payers, different product.

## 3. How one period runs

1. **Investors choose [NEW 2].** A third start in each of periods 1, 2 and 3. After that, anyone not committed looks for a firm.
2. **Customers choose.**
3. **Money arrives** and is added to the firm's cash.
4. **Firms without income for 3 periods die.**
5. **Each firm picks its target:** the feature with the highest weight in $\omega_j$.
6. **Free search.** It tries changing one component linked to the target, and keeps the best improvement. If it finds one, it stops.
7. **Paid search.** Otherwise it tries adding a component, at 1 unit per try. The component touches the target, and every other feature with probability ½. The firm keeps the first one that raises its weighted score, or stops when its cash falls below 1.

## 4. The four batches

| Batch | Customer pays | Investor pays | Commitment | Worlds |
|---|---|---|---|---|
| **A. Original** [NEW 1] | 1 | none | none | 10,000 |
| **B. Self-funded** | $1+p$ | none | none | 10,000 |
| **C. Investors** [NEW 2] | 1 | $p$ | 3 periods | 30,000 |
| **D. Impatient investors** | 1 | $p$ | 1 period | 10,000 |

Each comparison answers one question:

- **B − A:** does *more* money matter?
- **C − B:** does it matter *whose* money it is?
- **C − D:** does *patience* matter?

Every world runs 120 periods, recorded at 15, 30, 60 and 120. Batches should share the same starting worlds, so differences come from the rules and not from the draw.

## 5. What we measure

**From the paper:** firms alive, components, cash, tries per new component, and modularity, where $P_n$ is the number of features component $n$ touches:

$$M=1-\frac1N\sum_{n=1}^{N}\log_F P_n$$

We need two versions of modularity:
- **Customer block** ($F=7$), to compare with the paper. It skips components that touch no customer feature.
- **Whole product** ($F=14$), to compare α with β fairly, since it treats both sides the same.

**New:**
- **Strength of a taste:** how far the average outcome $Y$ moves as that taste changes. A flat curve means zero.

$$\text{Strength}_\beta(p)=\operatorname{sd}_\beta\big(\mathbb{E}[\,Y\mid\beta,p\,]\big)$$

- **Fate of the early losers:** firms with no customers in period 1 end up *dead*, *alive without customers* (no sales in the last 3 periods), or *alive with customers*.
- **Spillover:** how many features of the *other* side a new component touches. Pure chance gives 3.5.

## 6. The figures and how to read them

### Part I: the paper, made continuous (batch A)

**Figure 1. Firms alive** *(paper's Figure 3A)*. β on the x-axis, one curve per recorded period, with the paper's four cases as dots.
- *Read:* the period-30 curve should pass through the dots. A rising curve means more niches keep more firms alive.

**Figure 2. Modularity** *(paper's Figure 3B)*. Same layout, with each curve's peak marked.
- *Read:* look at where the peak sits. In my pilot it moves from β = 0.4 at period 15 to 0.5, 0.6 and 0.7 at periods 30, 60 and 120. The paper's peak at 0.5 is a snapshot, not a constant.

**Figure 3. Why** *(paper's Figures 4 and 5)*. Cash, components, tries per success and features touched by new components, all against β.
- *Read:* the paper says the peak comes from cash pulling one way and search difficulty the other. Both should shift as the peak moves.

### Part II: investors (batches B, C, D)

**Figure 4. Two tastes side by side.** The outcome against β on the left and against α on the right, with one curve per band of $p$.
- *Read:* if the left curves flatten and the right ones steepen as $p$ rises, investors are taking over.

**Figure 5. The contest (the main figure).** $p$ on the x-axis, with two lines: strength of β and strength of α.
- *Read:* α starts at zero. Where the lines cross, investors matter as much as customers.
- *Crossing before $p=1$:* investors win with less money. *After:* they need more. *Never:* customers rule even against double the money.
- Draw it for firms and for whole-product modularity. Investors may win one and lose the other.

**Figure 6. The map.** β against α for $p$ near 1, coloured by outcome.
- *Read:* vertical bands mean only β matters, horizontal bands only α. Diagonal patterns or islands mean the two *interact*.

**Figure 7. More money or different money?** Firms alive against $p$ for A, B and C.
- *Read:* the gap from A to B is extra money, and from B to C is whose money. If B and C overlap, investors are only cash.

**Figure 8. Can losers be saved?** Stacked bars of the three fates in A, B and C. Beside them, the survival of firms that *did* sell in period 1.
- *Read:* more "alive with customers" means the early shakeout killed good firms. Mostly "alive without customers" means the market was right. If early winners now die more often, saving some firms costs others.

**Figure 9. Does the product split in two?** Spillover against $p$, with a line at 3.5.
- *Read:* below 3.5, firms learn to keep the two sides apart. Above it, they find components that please both.

**Figure 10. Patience.** Figure 5 again, for C and D.
- *Read:* if α is stronger in C, commitment itself gives investors power.

## 7. How to analyse the runs

- **One world is one observation**, not one firm and not one period.
- **Average within bands** of β, α and $p$, or fit a smooth curve, and show 95% bands.
- **Look at size, not p-values.** With 60,000 worlds almost everything is "significant".
- **Beware of survivors.** An average over living firms changes when weak firms are kept alive. Always add a version weighted by sales.

**Three tests before the big run:**
1. Batch A at the paper's four β values gives about 1.0, 1.4, 2.3 and 4.8 firms at period 30, and modularity of 0.38, 0.39, 0.35 and 0.25.
2. Batch C with $p=0$ matches batch A.
3. Batch D with $p=1$ gives the same curve for α and β, since the two sides are then identical.

## 8. What the model can't say

- Feature names have no effect: all 14 rows are identical random draws.
- Investors earn no return and never lose money.
- There are no prices, costs or new firms.
- The results describe mechanisms, not any real industry.

