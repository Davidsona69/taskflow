# Cost report

Steps 16.1 and 16.2, TC 16.1. Measured on 1 January 2027 in the lab cluster, with one day of work squeezed into 16 minutes: a quiet start, a busy morning, a peak of 100 requests a second, a quiet evening. 3 API copies, 2 workers, 44,618 requests.

*The manual asks for a week of real use. We have no real users, so this is one made-up day. It can show waste. It can't show what a Monday looks like.*

## Where the money goes

OpenCost takes the larger of "asked for" and "used", and multiplies it by a price: $0.0316 for a core and $0.0042 for a GB, each hour.

| | Share of the money | CPU asked for | CPU used | Memory asked for | Memory used |
|---|---|---|---|---|---|
| Kubernetes itself | 61% | 1.15 cores | 0.06 | 0.38 GB | 0.74 GB |
| TaskFlow with its databases | 34% | 0.55 cores | 0.20 | 0.88 GB | 0.34 GB |
| Monitoring | 4% | nothing | 0.02 | 0.50 GB | 0.28 GB |

**The largest part isn't our program.** It is Kubernetes, which reserves 18 times the CPU it uses. At AWS, this part is a fixed price of $73 a month, however small the program is. For one small service alone, Kubernetes is the expensive choice. It pays off when many services share it.

## Right-sizing

The rule: for the CPU, what 95% of the minutes needed, plus 20%. For memory, the most ever used, plus 25%.

| | CPU: asked → needed | Memory: asked → needed | Decision | The risk |
|---|---|---|---|---|
| API | 100m → **125m** | 128 MB → **80 MB** | Applied | A larger answer than in the test could need more memory. The limit stays at 256 MB, so there is room |
| Worker | 50m → **40m** | 96 MB → **56 MB** | Applied | The same. The limit stays at 192 MB |
| PostgreSQL | 100m → 175m | 256 MB → 72 MB | Not applied | It keeps data in memory. With more data than in the lab, it would become slow, or be killed in the middle of a write |
| Redis | 50m → 10m | 64 MB → 8 MB | Not applied | The queue lives in this memory. It grows exactly when something is wrong |

With all four applied, the same day ran once more:

| | Before | After |
|---|---|---|
| CPU asked for | 1.10 cores | 1.21 cores |
| Memory asked for | 1,792 MB | 1,344 MB |
| Requests, failed | 44,618, 0 | 44,623, 0 |
| 95% and 99% answered within | 4 and 47 ms | 4 and 33 ms |
| Killed for memory, restarted | | 0, 0 |
| Time in which work waited for the CPU | | 2.4% |

**What it saves: nothing.** By OpenCost's prices, all four together go from $30.80 to $31.98 a month. A quarter less memory is worth less than a tenth more CPU, because a core costs more than seven times as much as a GB.

We expected a saving, as the manual says that right-sizing is usually the largest one. That is true for programs that ask for far too much. Ours asked for too little CPU, so the right size was larger. It was still worth doing: the autoscaler counts in percent of what is asked for, so a wrong number there also means a wrong number of copies.

## What would really save money

In a cloud, we pay for machines. Asking for less only saves something when one machine fewer is needed. AWS prices for Ireland, December 2026:

| Proposal | Saves a month | The risk |
|---|---|---|
| Two small machines (t3.medium) instead of two normal ones (m6i.large) | $156 → $67: **$89** | These machines may use 20% of their CPU all day, and more only for a while. Ours used 0.2 cores on average, and one of them may use 0.4 ([AWS](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-credits-baseline-concepts.html)). A whole day of heavy load costs extra, and if one machine fails, the other can't hold the autoscaler's 12 copies |
| Development and staging only during work, 50 of 168 hours | 70% of their machines, **$55** for each m6i.large | Nobody can test at night. Starting it all from Git took 72 seconds |
| Fewer metrics ([observability-cost.md](observability-cost.md)) | up to about $75 | Short peaks are no longer visible |

**We propose the first two.** They are proposals: there is no AWS account behind this project, so nothing has been saved yet.

## How to find waste again

```
sum by (pod) (kube_pod_container_resource_requests{resource="cpu"})
  - sum by (pod) (rate(container_cpu_usage_seconds_total{container!=""}[1h]))
```

What a pod reserves, minus what it uses. The same with `memory` and `container_memory_working_set_bytes`. A large number is waste. A *negative* one is a warning: that pod lives on what others leave over. Ours was one of those.

`labs/session-16/run.sh cost` repeats all of this.
