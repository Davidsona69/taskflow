# Session 1: a bad commit on `main`

## TC 1.3: taking it back

On 2 January 2027 we merged a bad commit on purpose ([#32](https://github.com/Davidsona69/taskflow/pull/32)). It looked harmless: the API never reads the folder `migrations/`, so the image could be smaller. **Every check was green.** The image that came out of it could not serve anybody.

| The published image | Signed by our pipeline | Does it work? |
|---|---|---|
| Before | yes | yes |
| With the bad commit | **yes** | **no**: it starts, and never gets ready, because its tables are missing |
| After `git revert` ([#34](https://github.com/Davidsona69/taskflow/pull/34)) | yes | yes |

([run](https://github.com/Davidsona69/taskflow/actions/runs/53222031229))

**Why not `git reset --hard` and a force push?**

1. Everybody who has already fetched `main` has the bad commit, and a force push would leave them with a history that no longer fits ours, so the next of them to push could bring it back.
2. A reset makes the bad commit disappear together with everything that was merged after it, and with the trace of what happened, which we need to learn from it.
3. A revert is an ordinary commit: it goes through a pull request and all checks, `main` stays protected, and it can itself be taken back.

## What the exercise found in our own work

- **Nobody ever started the image before it was published.** All our tests run the code in the folder, and never the image. Now `scripts/start_image.sh` starts it with a database and a queue, adds a task and reads it back ([#33](https://github.com/Davidsona69/taskflow/pull/33)). We opened that pull request while `main` was still broken, and it failed, as it had to. It costs no time, because it runs next to a slower check: 32 seconds beside 42.
- **The update step found no scripts and reported success.** "Nothing to do" and "I can't find anything" looked the same. Now it stops the release, before the version that is running is touched ([#35](https://github.com/Davidsona69/taskflow/pull/35)).
- **A signature says who made something, and not whether it works.** The broken image had a perfectly good one.
