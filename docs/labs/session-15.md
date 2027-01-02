# Session 15: the cluster reads Git

## Steps 15.2 and 15.3: one command

A person types `kubectl apply -f bootstrap.yaml` once. 37 seconds later, development and production were running, with their databases and passwords. From then on, nobody needs a key to the cluster to release something.

## TC 15.1: who holds the key?

[0005-gitops.md](../adr/0005-gitops.md), with the case against it.

## Step 15.5: somebody changes the cluster by hand

| By hand | Back to what Git says |
|---|---|
| Development: 10 copies instead of 1 | after 4 s |
| Production: another log level | in less than 1 s |
| Production: the Service deleted | after 1 s |
| Production, with an autoscaler: 10 copies instead of 4 | not at all in 90 s, and that is right |

The last line isn't a failure. When an autoscaler decides the number of copies, Git must not have an opinion about it. Our chart leaves the number out.

## Step 15.6: one step back with `git revert`

From the commit until every copy runs it:

| | Release | Revert |
|---|---|---|
| Git tells Argo CD about each commit | 50 s | **49 s** |
| Argo CD has to come and look | 295 s | **367 s** |

**This table was wrong for a while.** At first, the revert took 360 seconds, even with the message. The reason was that the message from Git never arrived: our Git server refuses to call addresses inside its own network. Setting up the message had worked without an error, so we believed that it was sent. Now the lab sends a test message first and stops when nobody hears it.

## TC 15.2: two controllers, one number

Git says 2 copies, and the autoscaler wants at least 4. We watched for three minutes.

| | Changes of direction | The number of copies |
|---|---|---|
| As in most charts | **9** | 2 4 2 4 2 4 2 4 2 4 |
| With the manual's `ignoreDifferences` | 0 | 4 |
| The same, while something new is released | **2** | 4 **2** 4 |
| With `RespectIgnoreDifferences=true` as well, during a release | 0 | 4 |
| Our chart: the number isn't in Git at all | 0 | 4 |

The third line is the dangerous one. The manual's setting only stops Argo CD from *noticing* the difference. With the next release it writes the 2 anyway, and half of the copies disappear in the middle of the day. It looks solved until then.

**Another case of the same kind: certificates in webhooks.** Before Kubernetes accepts a request for a certificate, it asks cert-manager whether the request makes sense. To trust the answer, it needs cert-manager's own certificate, and cert-manager writes that into the field `caBundle`. In Git, the field is empty. So Argo CD would empty it, cert-manager would fill it again, and in between, every request for a certificate is refused. The cure is the same: one owner for each field. Argo CD gets an `ignoreDifferences` for exactly this one, and for nothing around it. We didn't build this case, because our cert-manager isn't installed by Argo CD.

## TC 15.3: from a commit to each environment

| | Argo CD has seen it | Every copy runs it |
|---|---|---|
| Development | 2 s | 25 s |
| Staging | 1 s | 26 s |
| Production, 4 copies and 2 workers | 2 s | 32 s |

On `main`, the pipeline takes 135 to 153 seconds before that, because there it also builds the image for two kinds of processors, publishes and signs it. So the machines need **about four minutes for all three environments, one after the other**. Where does the time really go? To people: reading, approving, and waiting for the next morning. To become faster, we would have to make the changes smaller, and not the machines quicker.

Nobody can skip a step. `promote.sh prod` has no choice of version: it takes what staging runs.

*Not done: a second person who approves production. This repository has one person, and nobody can approve their own work.*

## Step 15.7: a few users first

30 requests a second. 10% of the users get the new version, then 30%, then 60%, then all. Every 20 seconds, two questions are asked about the new version only: how many of its answers fail, and how slow are the slowest?

| The release | How it ended | The most users on it | Requests, failed |
|---|---|---|---|
| Good | Complete after 190 s | 100% | 9,901, **0** |
| 30% of its answers are errors | **Stopped after 63 s** | 10% | 7,801, **48** (0.6%) |
| Slow: every answer 0.8 s later, no errors | **Stopped after 64 s** | 10% | 7,800, **0** |

Without the canary, the bad release would have reached everybody, and about 2,300 of the 7,801 would have failed.

### Two things this experiment found in our own work

**The repair had to wait behind the fault.** After the bad release was stopped, we undid the commit. Nothing happened for 15 minutes. Argo CD was still trying the bad commit again and again, up to ten times, and looks at a newer one only after that. Users noticed nothing, because they were on the old version, but nobody could have released anything. The setting is called `retry.refresh`, and it is off by default. We switched it on, and measured again: still 543 seconds.

So we read the source code of Argo CD 3.6.7. A running sync keeps its own copy of the application's settings. `refresh` only forgets the commit number, and not that copy. Our version is written in those settings, so every retry used the bad one again. After the last retry, Argo CD gives up on the bad version and takes a different one at once. So the real repair is to **allow three retries instead of ten**:

| After a bad release was stopped | The repair began | Everything was well |
|---|---|---|
| Ten retries | | after 543 s |
| Five retries, repaired in the same second | after 323 s | after 348 s |
| Three retries, repaired in the same second | after 170 s | after 197 s |
| Three retries, repaired two minutes later | after 51 s | after 76 s |

A person needs longer than two minutes to notice, decide and write the repair. So in real life, there is hardly any waiting left. The very first installation, for which the retries were meant, needed one of them.

**The alarm had the wrong word.** "A release was stopped" never rang. On the screen, Argo Rollouts calls that state `Degraded`. In its numbers for Prometheus, the same program calls it `Abort`. Our test for the alarm had been green all along, because we had put the same wrong word into its made-up numbers. Both are corrected. In the next run, it rang for a real stopped release.

## TC 15.4: slow, without a single error

A release in which every answer takes 0.8 seconds longer, and nothing fails. The release stops when the slowest 1% of the new version's answers take longer than half a second. They took 1 second instead of 5 milliseconds. So it was **stopped after 64 seconds, at 10% of the users**. Of 7,800 requests, none failed: the check for errors alone would have let this release through to everybody.

Counting errors only asks "did an answer come?". A page that takes ten seconds is an answer too. So a whole kind of bad release stays invisible: a missing index, a cache that no longer works, a library that got slower.

## TC 15.5: production is deleted

`kubectl delete namespace prod`, and then we didn't touch anything.

| | |
|---|---|
| The namespace was gone | after 33 s |
| **The first user got an answer again** | **after 93 s** |
| All four copies were ready | after 94 s |
| The same version as before | yes |
| The same password for the database | no, a new one was made |
| Tasks before, and after | 520, and **0** |
| Tasks after we put the backup back | 500 |

Git brought back everything that is in Git. The tasks of real people never were. The 20 tasks added after the last backup are gone for good.

**What follows from that:**

- How often we make a backup is the answer to "how much work may we lose?". It is a question for the people who own the data, not for us.
- A backup in the same cluster would have been deleted too. It has to live somewhere else.
- The new password shows something useful: nothing outside of the cluster depended on the old one.

**The first time, it did not work.** Production came back with an empty database, without tables, and every request failed. Our tables are made by a job that Helm starts around each release. Argo CD doesn't run such jobs when it repairs something. It runs them when something new is released. Since then, the program looks at the start whether its tables are there, and makes them when they aren't.
