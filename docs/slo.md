# Service level objectives

What we promise our users, how we measure it, and what we do when we break it.

| | Availability | Speed |
|---|---|---|
| **In words** | The share of requests that do not fail because of us | The share of task lists that arrive within 250 ms |
| **Query** | `1 - (sum(rate(http_requests_total{status=~"5.."}[5m])) or vector(0)) / sum(rate(http_requests_total[5m]))` | `sum(rate(http_request_duration_seconds_bucket{route="/tasks",method="GET",le="0.25"}[5m])) / sum(rate(http_request_duration_seconds_count{route="/tasks",method="GET"}[5m]))` |
| **Target (SLO)** | 99.9% over 30 days | 99% over 30 days |
| **Error budget** | 0.1%: 43.2 minutes of complete failure in 30 days | 1% of task lists may be slower |
| **Owner** | David | David |

## When the budget is used up

1. Feature work stops. Only repairs and reliability work are released.
2. The cause gets a post-mortem, with actions that change the system.
3. Feature work starts again when the 30-day window has recovered.

When half of the budget is gone, the next planning meeting decides what reliability work comes first.

## Why these numbers

- **99.9%, not 100%.** Every step closer to 100% costs more and slows every release, and users on a phone network
  can't tell the difference. The budget is there to be spent, on releases and experiments.
- **Percentiles, not averages.** An average of 200 ms can mean that half of the users wait 20 ms and the other half
  380 ms.
- **250 ms** feels immediate. It is also a limit between two of the histogram's buckets, so Prometheus can count it
  exactly instead of estimating.

## What these numbers cannot see

Both are measured inside the API. If no API copy is ready, the ingress answers 503 and the API counts nothing: no
requests, so no errors. That is why there is a separate alert for "no copy is ready", and why the query has
`or vector(0)`: without it, a period without errors gives no answer at all instead of 100%.
