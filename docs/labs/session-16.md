# Session 16: cost and a platform for others

## One command

| | Seconds |
|---|---|
| `make bootstrap`, from a clean copy | 132 |
| `make verify` | 1 |
| `make bootstrap` again, which repairs or updates | 26 |
| `make destroy` | 7 |

## Steps 16.1 and 16.2, TC 16.1

[cost-report.md](../cost-report.md)

## TC 16.2: the price in the pull request

An invoice comes at the end of the month, as one number for everybody. By then, the decision is four weeks old, nobody knows which change caused it, and the person who pays isn't the one who decided. So nothing happens.

A number in the pull request arrives while changing it is still free. It stands next to the line that causes it, and it is addressed to the person who wrote that line. "+$98 a month" makes somebody ask "do we need two?", and that question is the whole effect.

## TC 16.3: a new service from the template

A machine followed our own instructions, from a clean copy:

| Step | Time |
|---|---|
| Give it a name | under 1 s |
| Its tests pass | 8 s |
| It runs in the cluster and answers | 65 s |
| Prometheus watches both copies, with a dashboard and 3 alerts | 198 s |
| Its first alert fires for a fault we made | 171 s after the fault |

*Still missing: another person, a clock, and a list of their questions. A machine doesn't ask when something is unclear.*

## TC 16.4: five minutes for an interviewer

1. **The system (90 seconds).** Draw it: user, entrance, API, database, queue, worker. Then the way of a change: pull request, checks, one signed image, Git, Argo CD, a part of the users, everybody.
2. **Proud of (90 seconds).** A release under load. 78 requests failed without protection. We added one protection at a time and measured each, so we know *which* one brought it to 0: sending users only to copies that say they are ready.
3. **What went wrong (90 seconds).** The slow database. Say the wrong explanation first, and the number that disproved it: 994 of 1,196 still failed.
4. **What we learned (30 seconds).** Write down what you expect before the experiment. Otherwise every result looks like what you meant.

## TC 16.5: from 99.9% to 99.99%

**What it means**

| | May be down, in 30 days | |
|---|---|---|
| 99.9% | 43 minutes | One bad release, noticed and undone |
| 99.99% | 4.3 minutes | Nobody can even open a laptop in that time |

**What it costs**, in US dollars a month of 730 hours, with AWS' prices for Ireland from December 2026:

| | 99.9% | 99.99% |
|---|---|---|
| Kubernetes itself | 73 | 73 |
| Machines (m6i.large) | 2: 156 | 3, one in each zone: 234 |
| Way out to the internet (NAT) | 1: 35 | 3: 105 |
| Entrance | 18 | 18 |
| PostgreSQL | one zone: 50 | two zones: 101 |
| Redis | 1: 25 | 2: 50 |
| **Together** | **$358** | **$581, or 62% more** |

Without disks and traffic, which are a few dollars.

**The $223 are the small part.** Three numbers matter more:

- **Our own alerts need 71 to 188 seconds to notice that users have trouble.** With 4.3 minutes a month, most of it is gone before a phone rings. So no person may be needed: every fault has to repair itself. That is months of work, not a setting.
- **AWS itself promises 99.95%** for this database in two zones ([AWS](https://aws.amazon.com/rds/sla/historical/), an earlier version of the text), and a switch to the second one typically takes 60 to 120 seconds
  ([AWS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html)). Two or three switches use up the month. We can't promise more than what we stand on.
- **Somebody awake at all times** needs about five people who take turns.

**To a product manager:** "For 39 more minutes a month, you pay $223 more and give up several months of new features. Who would notice? Somebody whose task list doesn't open tries again after a minute. Their own phone connection fails more often than that. For a hospital or for payments,
I would say yes. For a task list, I suggest we stay at 99.9%, and spend the money on the second database only. That removes our most likely long outage for $50 a month."

**Where more stops helping:** when our failures become rarer than those between the user and us, such as their Wi-Fi or a phone without signal. From then on, people can't tell the difference.
