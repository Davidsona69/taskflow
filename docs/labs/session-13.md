# Session 13: releases nobody notices

## What each protection is worth

About 2,750 requests during each release. Every line adds one protection to the line above.

| Added | Failed |
|---|---|
| Nothing | 78 |
| A new copy starts before an old one stops | 69 |
| Users are only sent to a copy that says it is ready | **0** |
| A pause before stopping, time to finish, and the program hears the signal | 0 |

The last three changed nothing that could be measured here. Session 5 shows a case where the pause saves 79 requests: what each protection is worth depends on the load.

## A column gets a new name, in three releases

4,800 tasks were added during all three, none failed and none was lost. 161 tasks had no value in the new column after the first release, because old copies were still writing. So the
copying has to run twice. The steps: [rename-a-column.md](../runbooks/rename-a-column.md).

Removing the old column too early: 74 failures in 8 seconds. Going back a version didn't help, because the column was gone for the old version too.

## Rolling or blue/green

| | Both versions answer at once | The change takes | Copies needed |
|---|---|---|---|
| Rolling | 6.3 s | 8 s | 4 |
| Blue/green | never | 0.05 s, once the new one is ready | 6 |

## TC 13.1: practising the way back

| Day | Three rounds | Checks that failed |
|---|---|---|
| 1 January 2027 | 11 s, 11 s, 11 s | 169, 155, 155 |
| 2 January 2027 | 10 s, 10 s, 11 s | 156, 173, 172 |

*The manual asks for three different days. One is still missing.*

**A way back that nobody has tried doesn't exist.** It may need a permission somebody lost, an image that was deleted, or a database that has already changed. One finds out at the worst
moment. **Our schedule:** once a month, and after every change to how we release. A different person each time.

## TC 13.2: a million rows, while people work

| How | Longest wait | 99% answered within | Failed |
|---|---|---|---|
| No change, to compare | 0 | 133 ms | 0 |
| All in one step | 7.5 s | 5.0 s | 36 |
| The manual's two steps | 1.6 s | 249 ms | 0 |
| In small portions, and the index made alongside | **0** | **93 ms** | 0 |

The slowest one and the best one need nearly the same time, 8 and 11 seconds. What counts is how long others have to wait.

## TC 13.3: a message gets a new required field

The API puts a message into the queue, and the worker reads it. Say the message needs a new field, `priority`.

**What breaks.** During a release, old and new copies run side by side, and messages wait in the queue. So a new worker receives messages from an old API, without the field. It fails on each
of them, tries three more times, and gives up. The tasks of real people end on the list `tasks:dead`. Nothing is down, and no error reaches the API.

**The order that works** is the same as for a column:

1. **The worker learns to live without it.** If the field is missing, it uses a default. Release it, and wait until no old worker is left.
2. **The API sends it.** Now both kinds of message are in the queue, and the worker understands both.
3. **The worker demands it**, once all old messages are gone. Look at the queue, and at `tasks:dead`.

The reader changes first, and the writer second. Going back follows the same road in the other direction.

We did this for real: `queued_at`, the time a message was written, came later than the worker. Old messages don't have it, so the worker leaves the measurement out instead of failing.

## TC 13.4: which way for which change?

| Change | Way | Why | What we want to see before it goes to everybody |
|---|---|---|---|
| New words on the marketing site | Rolling | Nothing can break, and it doesn't matter if some people see the old words for ten seconds. Anything more costs more than it is worth | The page opens |
| Another payment provider | Canary, starting with 1% | A mistake costs real money, and it may only appear with certain cards or banks. Few people must be affected, and the old provider has to stay connected | Share of payments that succeed, compared with the old one. Every amount counted once. At least one full day, because refunds and daily settlements come late |
| A new database driver | Canary | Everything works in a test, and the trouble comes with load: connections, time limits. Our own slow-database incident was exactly that | 99% of answers as fast as before, and the number of connections, at the busiest hour |
| A new model that decides what people see | Canary, as a comparison of two groups | It never fails with an error, it is only better or worse. Error rates say nothing here | What people do, not what servers do: do they click, buy, come back? Enough people for a clear answer, often for weeks |

Blue/green is in none of these lines. It is right when two versions must never run at the same time.
