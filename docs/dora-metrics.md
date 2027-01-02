# Our delivery in four numbers

Four questions, known as the DORA metrics, tell how well a team releases software. Two are about speed, and two about safety.

| Question | Our answer | Where it comes from |
|---|---|---|
| How often do we release to production? | **No real release yet** | There is no production that somebody uses |
| How long from a finished change to the users? (*lead time*) | **About 3 minutes for the machines** | Four real runs on `main`: 135 to 153 s until the signed image is published. Then 25 s, 26 s and 32 s for the three environments ([session-15](labs/session-15.md)) |
| How many releases have to be undone? | **No real number** | We made bad releases on purpose, so a percentage would mean nothing |
| How long until it works again? | **49 seconds** after the decision | `git revert` in production, measured. Before that, the alarm needs 71 to 188 seconds |

We could have filled the two empty places with numbers from the practice cluster. They would look good and say nothing.

## How the numbers are made

`scripts/dora.py <taskflow> <taskflow-config> [days]` reads them from the history of both repositories. Nobody has to fill in a form, and nobody can make them prettier.

- **A release** is a commit that changes what production runs.
- **Lead time** begins when a change is merged and ends when production gets it. One release can carry several changes, and each of them has waited for its own time. We take the middle one and not the average, because a single change that waited for two weeks would hide all others.
- **A failure** is a release that was undone with `git revert`.

`tests/test_dora.py` builds two small repositories with a known history, and checks that all four numbers come out right.

The manual's own commands count something slightly different. They look for the word "promote" in every message, so releases to development and staging are counted as well, and each change is compared with any later release, no matter what was in it.

## What they can't see

- A fault that was repaired with a new version instead of a revert. It counts as two good releases.
- A bad release that the canary stopped. It never reached most users, and still, in this count, it is a failure once we undo it. We think that is right: the change *was* wrong.
- How much a release was worth. Ten small ones a day, with nothing in them that anybody wanted, give perfect numbers.

## Where a real team should look first

Our machines need about 3 minutes. In most teams, a change waits for hours or days until somebody reads it. So the first thing to improve is the size of the changes: a small one is read today, a large one tomorrow. That is also why this repository has many small pull requests and not one large one.

**And never use these numbers to compare people.** Once somebody is judged by the number of releases, there will be many releases.
