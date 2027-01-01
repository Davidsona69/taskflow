# Session 6: scaling and protection

## TC 6.1: scale on what?

120 requests a second, for which 6 copies are right. Each way was tried twice, with the same result.

| The autoscaler looks at | Copies after 150 s | Right number reached |
|---|---|---|
| CPU | 4 | never |
| Requests a second | 6 | after 60 to 90 s |

No request failed in any run, and 95% were answered within 3 ms. So users noticed no difference here. Requests are still the better
signal: our service mostly waits for the database, and waiting needs no CPU. With a slow database, the CPU would say "nothing to do"
while people wait.

## TC 6.2: update the machines under a running service

Each machine was emptied in turn, with 50 requests a second.

| | Requests | Failed |
|---|---|---|
| The database moves along with its machine | 8,944 | 4,664 |
| The database is on a machine that isn't emptied | 12,001 | **0** |

Our settings for the API were right from the start:

| Setting | Why |
|---|---|
| `PodDisruptionBudget`, `maxUnavailable: 1` | Only one copy at a time may be taken away for maintenance |
| `maxSurge: 1`, `maxUnavailable: 0` | A new copy starts before an old one stops |
| `topologySpreadConstraints` | Never all copies on the machine that is being emptied |
| a pause before stopping | See Session 5 |

**The weak point was the single database**, and no setting of the API can repair that. In production it needs a second copy that takes over,
or a managed database that has one.

## TC 6.3: a worker was broken into

| What it can reach | Without rules | With rules for incoming traffic | With our extra rule for outgoing traffic |
|---|---|---|---|
| PostgreSQL and Redis | yes | yes | yes |
| TaskFlow's API | yes | yes | no |
| The Kubernetes API | yes | yes | no |
| The internet | yes | yes | **no** |

PostgreSQL and Redis must stay open, because the worker needs them. The last line is worth the most: without a way out, stolen data
can't be sent anywhere, and no tools can be loaded.

## TC 6.4: who has too much power?

`scripts/rbac_audit.sh` found no account with more rights than it needs. Accounts that Kubernetes itself uses are left out. Anything that
appears in this list later needs a reason or must go.
