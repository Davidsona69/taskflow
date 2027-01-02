# What did not work

The honest part. It is sorted by what we learned from it, not by date.

## Our own explanations that were wrong

**The slow database.** We made every answer of the database 200 ms slower. We had written down beforehand that nobody would notice. 1,000 of 1,180 requests failed.

Our first explanation: each request asks the database three times instead of once. We repaired that, tested again, and 994 of 1,196 failed. The repair was fine, and the explanation was wrong.
The real cause was in a line nobody had looked at. Our connection pool was allowed 1 to 5 connections, and we took that to mean "keeps up to 5". It keeps **1** and closes the rest after every use. Opening a connection takes many trips to the database, and each of them was now 200 ms
slower. After the real repair, 0 of 1,351 failed.

*Learned:* a repair isn't finished when it is built. It is finished when the same experiment passes.

**And that repair broke something else.** With connections kept open, the change of passwords failed: a program could get an old connection that belonged to the old user. The experiment for the change of passwords, which we had from before, found it in the pull request.

## Tests that were green and proved nothing

- **The scaling experiment** first ran with more load than the machine could carry. So it measured a tired machine, not our autoscaler. We did it again with a load that fits, and twice each.
- **The greedy neighbour** in our game day hardly used the processor at first. No alert came, and that looked like good news. We made it really greedy, and then the alert came after 247 seconds.
- **The alert for too many series** was right, and its test was wrong: the made-up numbers had gaps, so Prometheus forgot them in between.
- **Both test machines** in the pipeline ran all the tests. Each was green, and the splitting saved nothing.

- **The alarm for a stopped release** never rang. It waited for the word `Degraded`, which Argo Rollouts shows on the screen. In its numbers, the same program says `Abort`. Our test was green, because we had typed the same wrong word into its made-up numbers.

- **Every check was green for an image that could not serve anybody.** All of them ran the code in the folder, and none ran the image ([session 1](labs/session-01.md)).

*Learned:* a test with made-up numbers shows that the alarm understands what we made up. Only a real fault shows the rest.

## It was set up, but it never worked

Session 15 had the most faults of all, and none of them gave an error message.

- **The message from Git to Argo CD** never arrived. Our Git server refuses to call addresses inside its own network, and says so only in its log. We noticed it because a revert took 360 seconds. Now the lab sends a test message first.
- **A deleted production came back without tables.** Every copy said "ready", and every request failed. The tables were made by a job around each release, and Argo CD leaves such jobs out when it repairs something.
- **A bad release that nobody stopped.** The made-up users had gone home before it began. Without users, there is nothing to judge. A real release at three in the morning has the same problem.
- **The repair waited behind the fault.** After a bad release, `git revert` did nothing for 15 minutes, because Argo CD was still trying the bad commit again and again. We found a setting whose description fitted, switched it on, and wrote down that it was solved. Measured again, it still took 9 minutes. See [session 15](labs/session-15.md).

*Learned:* "no error" is not the same as "it works". Each part needs one moment in which we see it do its job.

## The tools have mistakes too

- **Kyverno 1.20.0 doesn't end exceptions.** An exception with yesterday's date still worked. The manual says that exceptions must expire. We would have believed it, if we had not waited to see. We now have them deleted by a label with a date.
- **Kyverno found no signature on our signed image.** We first looked for the mistake in the signing. But Kyverno treats only addresses that end in `.localhost` as "without HTTPS", and ours ended in `.local`.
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
| The rollback drill on three days | Two days so far | 11, 11 and 11 seconds on the first, 10, 10 and 11 on the second |
| Somebody else using our template | Nobody has yet | A machine followed the instructions from a clean copy |

## With two more weeks

1. **A second database that takes over.** It is the largest weakness. When we emptied the database's machine, 4,664 of 8,944 requests failed, and nothing in front of it could help.
2. **Messages that survive a killed worker.** The worker takes a message out of the queue before the work is done. If it is told to stop, it finishes. If it is killed in that moment, the message is gone. Redis can keep it in a second list until it is done (`BLMOVE`).
3. **Everything on one real domain**, with the Gateway API and a certificate that browsers trust.
4. **Practise putting a backup back**, every month and automatically. We have done it once.
5. **Break things earlier.** The fault behind the slow database was there from the day we built the connection pool, and we found it only when we looked for trouble on purpose.
