# What it would cost to keep our metrics for 13 months

TC 11.5. Prices: Amazon Managed Service for Prometheus in Ireland, from AWS' own price list of 14 October 2026.

| | |
|---|---|
| Series in our Prometheus, measured | 38,729 |
| One value every | 30 seconds |
| Values in a month of 30 days | 3.35 billion |

| | Price | A month |
|---|---|---|
| Taking them in: the first 40 million | free | $0 |
| up to 2 billion | $0.90 for 10 million | $176 |
| the rest | $0.35 for 10 million | $47 |
| Keeping 13 months, about 65 GB at 1.5 bytes for each value | $0.03 for a GB, 10 GB free | $2 |
| **Together** | | **about $225** |

**The surprise:** keeping them for 13 months costs $2, and taking them in costs $223. So "keep them for a shorter time" saves
nothing. Only fewer series, or fewer values, help.

The cardinality incident ([post-mortem](postmortems/2027-01-01-cardinality.md)) would have raised this to about $550 a month,
for numbers nobody can use. 1.5 bytes for each value is an assumption: Prometheus' own documentation says 1 to 2.

## Two ways to pay less

| | Saves about | What we would no longer see |
|---|---|---|
| One value a minute instead of two | $75 a month | Peaks shorter than about two minutes. Our fast alerts would need longer to be sure |
| Keep only what a dashboard or an alert uses | To be measured. Most of the 38,729 series describe the cluster itself, and we use few of them | The answer to a question nobody has asked yet. During an incident, that is sometimes the one that matters |

We would begin with the second one: it takes nothing away that anybody looks at today. The rest can stay in our own Prometheus
for a few days, where it costs only disk space.
