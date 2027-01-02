# Session 4: several containers and a queue

A file written inside a container was gone after the container was replaced. The tasks in PostgreSQL stayed, because they live
on a volume.

## TC 4.1: a message nobody can handle

Two broken messages were tried 4 times each (once, and three more times), then put on the list `tasks:dead`. Both workers
kept running, and the good messages behind them were handled.

**Why not try for ever?** One broken message would keep a worker busy until somebody notices, and everybody behind it waits.
Dropping it is better than that, and keeping it aside is better still: someone can look at it later.

## TC 4.2: who starts first?

Without the rule "wait until the database is healthy", the API asked the database too early in 4 of 5 starts. Users would have
seen errors, or nothing at all.

**Order, or trying again? Both, but trying again is the one that matters.** The order helps once, at the start. A database can
also go away on a Tuesday afternoon, and then only trying again helps. In Kubernetes there is no starting order at all.

## TC 4.3: 10,000 messages waiting

| Workers | Time | Messages a second | Each worker |
|---|---|---|---|
| 1 | 87 s | 114 | 114 |
| 2 | 59 s | 169 | 84 |
| 4 | 47 s | 212 | 53 |

Twice as many workers are not twice as fast, because all of them share one database.

**100,000 messages in 15 minutes** means 100,000 / 900 = 112 a second. One worker reaches 114, so the sum says one. That leaves
2% to spare, and one restart would be too much. **We would use two.**

## TC 4.4: too little memory

With a limit of 96 MB and 40 large requests at once, the API was killed: exit code 137, `OOMKilled: true`. At rest it used 47 MB.

137 is 128 + 9, and 9 is the signal "kill". The program can't react to it, so its log just stops. `docker inspect` shows the reason.
Kubernetes does the same and then starts the container again, which hides the fault until somebody looks at the restarts.
