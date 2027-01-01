# Post-mortem: a slow database made almost every request fail

- **Date:** 1 January 2027
- **Where:** a planned experiment in the lab. No real users were affected
- **Impact:** 1,000 of 1,180 requests failed. The others took up to 8 seconds
- **Found by:** the experiment, not by an alert
- **Author:** David

## Summary

We made every answer of the database arrive 200 milliseconds later. We expected slower answers and no errors.
Instead, 85% of the requests failed. TaskFlow opened a new database connection for nearly every request and made
several trips to the database on each, so its five connections per copy were always busy. We repaired it in two
attempts. The first one rested on an explanation that was wrong.

## What happened

| | Failed | 95% answered within |
|---|---|---|
| Normal | 0 of 1,500 | 3 ms |
| Database 200 ms away | 1,000 of 1,180 | 8,017 ms |
| The same, after the first repair | 994 of 1,196 | 8,012 ms |
| The same, after the second repair | **0 of 1,351** | **203 ms** |

1. The first look showed three trips for each request: start a transaction, ask, finish it. At 30 requests a second,
   three trips of 200 ms need 18 connections at once. We had 15.
2. We removed two of the trips. By our calculation, 6 connections would now be enough.
3. We repeated the experiment, and nothing had improved.
4. We then read the source code of the connection pool. It keeps only its *smallest* number of connections open, and
   ours was 1. It closed every other connection after one use, and opening one takes many trips.
5. We made the smallest number equal to the largest. The experiment passed.

## Why it happened

- **Why did requests fail?** They waited for a free connection until the time limit.
- **Why was none free?** Each was busy for far longer than one question takes.
- **Why?** Most requests opened a new connection first.
- **Why?** The pool was created with "at least 1, at most 10". We read this as "up to 10 stay open".
- **Why did nobody notice?** On one machine, a trip takes a fraction of a millisecond. The mistake cost nothing until the
  database was far away.

## What went well

- The experiment had a hypothesis with numbers, so "it looks fine" was never an option.
- We repeated it after the first repair. Without that, we would have announced a repair that repaired nothing.
- Only the API's traffic to the database was affected, and one command stopped the experiment.

## What went badly

- We accepted the first explanation because the arithmetic fitted.
- Our load tests all ran with a database next door.

## Actions

| Action | Owner | Until | State |
|---|---|---|---|
| Keep database connections open | David | 1 January 2027 | Done, [pull request 22](https://github.com/Davidsona69/taskflow/pull/22) |
| Notice a connection that the database has closed, before a request fails on it | David | 1 January 2027 | Done, same pull request |
| A test that fails if connections are closed between requests | David | 1 January 2027 | Done: `test_connections_stay_open_between_requests` |
| An alert when nearly all connections are in use. Until then we only saw that answers were slow | David | 1 January 2027 | Done: `DatabaseConnectionsBusy` |
| Repeat this experiment before every change of the database library | David | Always | In `labs/session-12` |
