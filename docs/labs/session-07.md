# Session 7: Helm

One image, built once, ran in three environments: `6c64116c31e3` in development with 1 copy, in staging with 2, and in production with 4.

A release with an image that doesn't exist was undone by itself after 48 seconds. Four copies served users the whole time.

## TC 7.1

[ADR 0002](../adr/0002-packaging.md)

## TC 7.2: show reviewers the result, not the source

One changed line in a values file can change ten objects, or none. In our example, `LOG_LEVEL` changed the API **and** the worker. The pull
request shows what `helm diff` says will really change in the cluster, so nobody has to run the template in their head.

## TC 7.3: why an image is built only once

We built the same commit on two dates:

| | Built on | Version of one package we had not fixed | Image |
|---|---|---|---|
| development | 1 June 2026 | 2026.5.20 | `be49e5cbad29` |
| staging | 31 December 2026 | 2026.11.20 | `b7103f64fee9` |

Same commit, different software. All tests passed on an image that staging never ran. Such a mistake can't be found by reading code,
because the code is the same. If the same digest moves from one environment to the next, it can't happen.

## TC 7.4: findings we accept

| The checker wants | We don't, because |
|---|---|
| A limit for CPU | It slows us down even when the machine has nothing to do. Memory has a limit, because too much of it kills others |
| "Always download the image" | We name images by digest, and the content behind a digest can't change |
| A rule that keeps copies apart (anti-affinity) | The rule for spreading does this, and still works when there are more copies than machines |
| Network rules only for pods it can see | PostgreSQL and Redis are installed separately, so the checker can't see them |
