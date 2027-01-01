# What did not work

The honest part. It is sorted by what we learned from it, not by date.

## Our own explanations that were wrong

**The slow database.** We made every answer of the database 200 ms slower. We had written down beforehand that nobody would notice. 1,000 of 1,180 requests failed.

Our first explanation: each request asks the database three times instead of once. We repaired that, tested again, and 994 of 1,196 failed. The repair was fine, and the explanation was wrong.
The real cause was in a line nobody had looked at. Our connection pool was allowed 1 to 5 connections, and we took that to mean "keeps up to 5". It keeps **1** and closes the rest after every use. Opening a connection takes many trips to the database, and each of them was now 200 ms
slower. After the real repair, 0 of 1,351 failed.

*Learned:* a repair isn't finished when it is built. It is finished when the same experiment passes.

**And that repair broke something else.** With connections kept open, the change of passwords failed: a program could get an old connection that belonged to the old user. An automatic test found it within minutes, in a pull request, and not at night.

## Tests that were green and proved nothing

- **The scaling experiment** first ran with the database on the same machine as the load. We measured a tired machine, not our autoscaler. We did it again with fixed places for both, and twice each.
- **Our alert for a full queue** had been tested with made-up numbers only. In the first game day, two other faults were cleaned up before their alerts could fire. An alert counts as working only when it has fired because of a real fault.
- **The alert for too many series** was right, and its test was wrong: the made-up numbers had gaps, so Prometheus forgot them in between.
- **Both test machines** in the pipeline ran all the tests. Each was green, and the splitting saved nothing. We only saw it when we read how many tests each of them ran.

## The tools have mistakes too

- **Kyverno 1.20.0 doesn't end exceptions.** An exception with yesterday's date still worked. The manual says that exceptions must expire. We would have believed it, if we had not waited to see. We now have them deleted by a label with a date.
- **Kyverno found no signature on our signed image.** For hours we looked for the mistake in the signing. It treats only addresses that end in `.localhost` as "without HTTPS", and ours ended in `.local`.
- **The search for weaknesses**, which the manual uses by name, is the same project whose names were moved to harmful code in March 2026. Ours is pinned to a commit ID.

## The manual and the year 2027

We corrected 55 places. Most were small, such as a program that has a new name. Four would have cost us users or data if we had copied them:

1. **Renaming a column:** the old column stays required, so after the second release, 263 of 1,801 new tasks were refused.
2. **Copying the old values once** is not enough. Old programs go on writing during the release, and 161 tasks had no value.
3. **The worker** gives up on every message when the database is down, and puts all of them aside as broken. Ours waits.
4. **Argo CD and the number of copies:** one setting is missing, and then it takes away the copies that the autoscaler has just added.

ingress-nginx, which the manual uses, was archived in March 2026. It still works. Something new should use the Gateway API.

## What we could not do

| What | Why | What we have instead |
|---|---|---|
| Real cloud | No account, and no budget | LocalStack for storage, kind for the cluster, and AWS' own prices for the sums |
| A certificate that browsers trust | No domain | One signed by ourselves. Only the issuer's name would change |
| Demand a review from a second person | The repository has one person, who can't approve their own work | `CODEOWNERS` asks. The rule is described |
| A week of measurements for the right sizes | The cluster lives for an hour | A day of work, squeezed into 16 minutes. It can't show what happens at a weekend, or slow growth |
| The rollback drill on three days | One day so far | 11, 11 and 11 seconds on the first |
| Somebody else using our template | Nobody has yet | A machine followed the instructions from a clean copy |
| Argo Rollouts with exact shares | Needs another ingress or a service mesh | The share is the number of copies, so 20% is one of five |

## With two more weeks

1. **A second database that takes over.** It is the largest weakness. When we emptied the database's machine, 4,664 of 8,944 requests failed, and nothing in front of it could help.
2. **Everything on one real domain**, with the Gateway API and a certificate that browsers trust.
3. **Practise putting a backup back**, every month and automatically. We have done it once.
4. **Start with the alerts.** We built them in Session 12 and found faults that had been there since Session 4.
