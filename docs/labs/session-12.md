# Session 12: alerts and incidents

| What we broke | The alert that came first | After | Healthy after the repair | Users noticed |
|---|---|---|---|---|
| Database gone | NobodyIsServing (page) | 91 s | 7 s | yes, all requests |
| Bad release | ErrorBudgetBurnFast (page) | 178 s | 10 s | yes, 194 errors |
| Too little memory | KilledForMemory (ticket) | 81 s | at once | no |
| Slow database | TooManySlowRequests (page) | 188 s | 12 s | yes, 52 slow answers |
| Wrong setting | NewCopiesDoNotStart (ticket) | 218 s | at once | no |
| Certificate expired | CertificateInvalid (page) | 71 s | 3 s | yes, 91 requests |
| Too many messages | QueueTooDeep (ticket) | 77 s | 115 s | no |
| Greedy neighbour | NodeCpuSaturated (ticket) | 247 s | 4 s | no |

Every fault raised exactly one of our alerts, and the right kind: a page when users noticed, a ticket when they didn't.

**The greedy neighbour is worth a second look.** Work waited for the processor 87% of the time, and users noticed nothing. When there isn't enough, Linux shares the processor by what each
pod *asked for*. The neighbour had asked for nothing, and so it got what was left over. That is what a CPU request is for.

**Three minutes until the alert for a bad release** is a choice. A shorter time would wake people for single errors. In those three minutes, about 0.1% of the month's budget is used for
each 1% of requests that fail.

## TC 12.1, 12.2 and 12.4

[on-call.md](../on-call.md)

## TC 12.3

[Post-mortem](../postmortems/2027-01-01-slow-database.md)
