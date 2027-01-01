# Session 11: seeing what happens

15,176 requests, none failed, 87 a second. 50% were answered within 128 ms, 95% within 731 ms and 99% within 946 ms. The average would have hidden the last two.

## TC 11.1

[Post-mortem](../postmortems/2027-01-01-cardinality.md). The limit that came out of it works: all three copies with the bad label were refused by Prometheus, and all
three went on serving users.

## TC 11.2: from a slow request to its log

1. Ask Tempo for requests slower than 400 ms. It finds one of 404 ms, with the number `5e6927662fa1af67edd2af20a5632864`.
2. Open it: 402 of the 404 ms were a single question to the database.
3. Ask Loki for log lines with the same number. It finds the line: `GET /tasks`, status 200, 403 ms.

The number is made when the request arrives, and every part writes it down. Without it, we would compare clocks.

**It found a real mistake.** An earlier run showed 400 ms of which the database needed only 8. The rest was spent turning thousands of tasks into text: the task list had
no end. That is why it now has pages.

## TC 11.3: two dashboards

| | RED, for the API | USE, for the machines |
|---|---|---|
| Shows | Rate, errors, duration | How busy, how much is waiting, errors |
| Answers | Are our users fine? | What is running out? |
| Read it | First, always | Second, to find the cause |

With only RED, we know that people wait, but not why. With only USE, we see a processor at 95% and can't say whether anybody minds.

## TC 11.4: how long may the queue get?

One worker handles about 149 messages a second. 30 seconds are therefore 149 × 30 = **about 4,470 waiting messages**. That is where the alert `QueueTooDeep` comes from.

223 messages a second for 90 seconds:

| Workers | Waiting at the end | 95% finished within |
|---|---|---|
| 1 | 8,390 | 43.7 s |
| 2 | 870 | 9.7 s |
| 3 | 0 | 0.1 s |

Two are enough for the promise of 30 seconds. But with two, the queue still grows, so it holds for minutes and not for hours. For a load that stays, three.

## TC 11.5

[observability-cost.md](../observability-cost.md)
