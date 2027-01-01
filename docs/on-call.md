# On call

Who is woken, for what, and what we say while it is broken. The times come from our game day of 1 January 2027.

## 1. Which alerts may wake somebody?

An alert may wake a person only if all three are true:

- **Urgent:** waiting until the morning makes it worse for users.
- **Actionable:** the person can do something about it now.
- **New:** it needs thinking. If the answer is always the same command, a computer should run it.

### Our own alerts

| Alert | Wakes somebody? | Why |
|---|---|---|
| NobodyIsServing | **Yes** | Every user gets an error |
| ErrorBudgetBurnFast | **Yes** | At this speed the month's budget is gone in two days |
| TooManySlowRequests | **Yes** | Users notice, and it often comes before errors |
| CertificateInvalid | **Yes** | Browsers refuse the site |
| ErrorBudgetBurnSlow | Ticket | The budget lasts for five more days |
| NewCopiesDoNotStart | Ticket | The old copies still serve everybody |
| ReleaseStopped | Ticket | The bad version has already been withdrawn by itself |
| KilledForMemory | Ticket | Kubernetes restarted it. Needs a repair, not a person at night |
| QueueTooDeep | Ticket | Tasks are late, not lost |
| DeadLettersGrowing | Ticket | The messages are kept, so nothing gets worse |
| NodeCpuSaturated, DatabaseConnectionsBusy | Ticket | If users notice, the alerts above fire |
| SeriesDoubled | Ticket | The monitoring has hours before it runs out of memory |

### The alerts that come with the monitoring chart

The chart brings about 130. Its words `critical` and `warning` say how bad something is for the *cluster*, not whether our
users notice. Almost all of them describe causes. We page on what users notice, and read the causes afterwards.

| Alerts | Our decision | Why |
|---|---|---|
| `KubeAPIDown`, `KubeletDown` | Ticket | Running pods keep serving. We can't release, which is bad but can wait for the morning. If users notice, our own alerts fire |
| `NodeFilesystemAlmostOutOfSpace`, `...FilesFillingUp`, `...SpaceFillingUp`, `KubePersistentVolumeFillingUp`, critical ones | **Page** | The exception: a full disk stops the database, repairing it then takes hours, and now it takes minutes |
| The same, as warning | Ticket | There is still time |
| `KubeClientCertificateExpiration`, `KubeletClientCertificateExpiration`, `KubeletServerCertificateExpiration` and the renewal errors | Ticket | Announced days before |
| `KubeNodeNotReady`, `KubeNodeUnreachable`, `KubeNodeReadinessFlapping`, `KubeNodePressure`, `KubeNodeEviction` | Ticket | Kubernetes moves the pods. Losing one machine is normal |
| `KubePodCrashLooping`, `KubePodNotReady`, `KubeContainerWaiting`, `KubeDeployment...`, `KubeStatefulSet...`, `KubeDaemonSet...`, `KubeJob...` | Ticket | One broken copy is what the other copies are for. `NewCopiesDoNotStart` says the same with our words, so `KubeDeploymentRolloutStuck` is deleted |
| `KubeHpaMaxedOut`, `KubeHpaReplicasMismatch`, `KubePdbNotEnoughHealthyPods` | Ticket | No room left. Plan it, don't wake for it |
| `KubeCPUOvercommit`, `KubeMemoryOvercommit`, `...QuotaOvercommit`, `KubeQuota...` | Ticket, once a week | This is planning |
| `NodeCPUHighUsage`, `CPUThrottlingHigh`, `NodeMemoryHighUtilization`, `NodeMemoryMajorPagesFaults`, `NodeSystemSaturation`, `NodeDiskIOSaturation` | Delete | A busy machine is a used machine. `NodeCpuSaturated` measures waiting, which is what hurts |
| `NodeNetwork...`, `NodeClock...`, `NodeRAID...`, `NodeBonding...`, `NodeSystemd...`, `NodeFileDescriptorLimit`, `NodeHighNumberConntrackEntriesUsed` | Ticket | Real faults of a machine. Somebody replaces it during the day |
| `etcd...`, `KubeScheduler...`, `KubeControllerManager...`, `KubeProxy...` | Delete | The cloud provider runs these parts. In our lab they always fired falsely, and one of them did so on the game day |
| `KubeAPIErrorBudgetBurn`, `KubeAPITerminatedRequests`, `KubeAggregatedAPI...`, `KubeClientErrors`, `KubeVersionMismatch`, `Kubelet...` | Ticket | They slow our work, not our users |
| `Prometheus...`, `Alertmanager...`, `KubeStateMetrics...`, `ConfigReloaderSidecarErrors`, `NodeTextFileCollectorScrapeError` | Ticket | We see less than we think. Serious, but not at night |
| `PrometheusErrorSendingAlertsToAnyAlertmanager`, `AlertmanagerClusterDown`, `AlertmanagerClusterFailedToSendAlerts` | Delete as a page, keep as a ticket | They can't report their own failure. `Watchdog` can |
| `Watchdog` | **Page when it stops** | It always fires. If it goes silent, the alarm itself is broken, and a service outside our cluster must notice |
| `TargetDown` | Ticket | |
| `InfoInhibitor` | Keep, never send | It only hides other messages |

### What this would have meant on the game day

Eight faults gave **4 pages and 4 tickets**. All four pages were faults that users noticed, and no fault that users noticed
came only as a ticket. With the chart's own severities, a false `etcdInsufficientMembers` would have been a page too,
and it would have come back every night.

## 2. The rotation, for a team of six

| | Our choice | Why |
|---|---|---|
| **Length** | One week, from Tuesday 10:00 | Long enough to follow a problem to its end. Tuesday, because Monday is busy and often a holiday |
| **Who** | One first and one second person | Nobody decides alone at night. Each person is first every sixth week, which leaves five to recover |
| **Handover** | 30 minutes, both people, in working hours | Questions come up while talking |
| **What is handed over** | One page: what fired, what is still open, what was changed by hand, what is planned this week | The next person reads it at three in the morning |
| **Budget** | 2 pages in a week | After a night call, people need a day to work well again. Two is what one person can bear |
| **Pay** | A fixed amount for the week, more for each call, and the morning off after a call at night | Being ready is work, even when nothing happens. Without pay for calls, nobody has a reason to remove bad alerts |
| **Escalation** | First person: 5 minutes to answer. Then the second person: 10 minutes. Then the owner | `NobodyIsServing` fired after 91 to 96 seconds. With a 43-minute budget for the month, 15 minutes without an answer is a third of it |

**When the budget is used up:** the next working day, the team stops feature work and repairs the cause of the most frequent
page. The person on call decides which one, because they know what it was like. If it happens in two weeks in a row, the
product owner is asked whether 99.9% is still the right promise.

## 3. What we tell people outside

For scenario 2 of the game day: a bad release made requests fail.

**First message, within 10 minutes**

> We are investigating errors in TaskFlow. Since 14:02, some people can't open or add tasks. Tasks you have already
> saved are safe. Next update at 14:30.

**While we work on it**

> We have found the cause: an update we released at 14:00. We are going back to the version before it. Until that is
> finished, about one in ten requests still fails. If yours does, please try again. Next update at 14:45.

**When it is over**

> TaskFlow has been working normally since 14:21. From 14:02 to 14:21, some requests failed because of an update we
> released. No saved tasks were lost. Tasks you tried to add in that time and that showed an error were not saved:
> please add them again. We will publish what we change so that this doesn't happen again by Friday.

**To a large customer with a contract**

> Dear ...,
>
> today from 14:02 to 14:21 (19 minutes), part of your requests to TaskFlow failed. The cause was a software update of
> ours. We withdrew it at 14:21. We have checked that no stored data was lost or shown to anybody else.
>
> This counts against the availability we promised you: about 19 of the 43 minutes that 99.9% allows in a month. If the
> month ends below that, you will receive the credit in section ... of our contract without having to ask.
>
> You will receive our full report, with the cause and what we change, by Friday. Until then, ... is your contact.

*The times and shares in these messages are examples.*

### What we don't say

- **Guesses.** "Probably the network" is repeated by everybody, and is wrong an hour later.
- **Names.** Not a colleague's, and not a supplier's before it is certain.
- **"A small number of users", without a number.** For those users it was everything.
- **Details that help an attacker**, until the hole is closed.

### Why we admit it when it is embarrassing

Customers see the errors anyway. If our message doesn't fit what they saw, they stop believing the next one, and the
next one may say "your data is safe". A mistake costs trust once. Hiding it costs trust every time afterwards.
