# Post-mortem: one label filled the monitoring's memory

- **Date:** 1 January 2027
- **Where:** a planned exercise in the lab, written as if it had happened in production
- **Impact:** none for users. Prometheus needed 45% more memory within minutes. With real traffic it would have run out,
  and we would have been blind during the next incident
- **Author:** David

## Summary

A change made the request counter use the real address, such as `/tasks/4711/complete`, instead of the pattern
`/tasks/{task_id}/complete`. Prometheus keeps a separate series in memory for every different value of a label. So
every task made new series that are never used again.

## The numbers, for the same 6,000 requests

| | With the pattern | With the real address |
|---|---|---|
| Series for requests | 51 | 102,000 |
| All series in Prometheus | 38,729 | 144,620 |
| Memory of Prometheus | 271 MB | 393 MB |
| One answer of `/metrics` | 5 KB | 3,014 KB |

6,000 tasks became 102,000 series, because a histogram has one series for each of its steps. A label multiplies
everything it is attached to.

## How to find it

`prometheus_tsdb_head_series` shows that something grows. This query shows what:

```
topk(3, count by (__name__) ({__name__=~".+"}))
```

Here the answer was `http_request_duration_seconds_bucket`, with 72,000 series.

## Why it happened

The difference in the code is one word, both versions look right, and both work with the ten requests of a test. Nothing
on the way to production counted series.

## Actions

| Action | Owner | Until | State |
|---|---|---|---|
| Use the pattern of the address, never the address | David | 1 January 2027 | Done, in `src/main.py` |
| A rule for reviews: a label may only have values that we could list on one page. Never an ID, a name or an address | David | 1 January 2027 | Done, this document |
| A limit: Prometheus refuses the answer of a copy with more than 5,000 series (`sampleLimit`). Then we lose that copy's numbers, and not everybody's | David | 1 January 2027 | Done, in the chart |
| An alert when the number of series doubles within a day | David | 1 January 2027 | Done: `SeriesDoubled` |
