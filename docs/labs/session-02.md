# Session 2: the pipeline

## TC 2.1: from 42 minutes to under 12

The best first: most time saved for the least work.

| # | Change | Before | After, expected | Risk | How we would check it |
|---|---|---|---|---|---|
| 1 | Keep downloaded packages between runs. The key is the list of packages | 9 min | 1 min | If the key misses a file, we test old packages | Two runs in a row: the second one installs in under a minute |
| 2 | Run the tests on 4 machines, a quarter each | 22 min | 6 min | Tests that need each other fail. Coverage must be added together. Costs more machine time | The sum of the tests in all four equals the old number |
| 3 | Reuse the image's unchanged layers | 8 min | 2 min | Security updates inside an old layer are missed, so once a week we build without it | The log says `CACHED` for the packages |
| 4 | Fetch only the newest commit | 3 min | 20 s | Jobs that need the history break: the version number, the search for passwords | Those two jobs fetch everything, the others don't |

Together about 9.5 minutes. Next we would build the image at the same time as the tests run, at the price of building some
images for nothing.

### What we measured on our own pipeline

| Change | Before | After |
|---|---|---|
| The style check installs only its own tool, not all packages | 15 s | 6 s |
| Ask every second instead of every 5 seconds whether the test database is ready | 12 and 18 s | 9 and 13 s |
| **The whole pipeline** | **69 s** | **55 s** |

Single runs differ by several seconds, so the second line is weak evidence.

**What did not help:** splitting the tests. Ours take 3 seconds, and each extra machine first needs about 20 seconds to
get ready. It pays for 22 minutes of tests, not for 3 seconds. We kept it because the manual asks for it, and repaired it:
both machines used to run every test.

## TC 2.2: a flaky test

A test that is wrong one time in four made 7 of 40 pipelines fail, never because of the code.

| | Pipelines that failed, of 40 |
|---|---|
| Nothing done | 7, and 11 in a second series |
| One automatic repeat | 2 |
| In quarantine | 0, and the result is still shown |
| After the quarantine's last day | 11 |

The rules are in [ci-policy.md](../ci-policy.md).

## TC 2.3: test only what changed

We tried it on a copy of the repository, divided into `api/`, `worker/`, `shared/` and `contracts/`:

| A change in | Tested |
|---|---|
| `api/` | the API |
| `worker/` | the worker |
| `shared/`, `contracts/`, `requirements.txt` | both |
| `README.md` | nothing |

**The risk:** the two parts talk through messages in a queue. If the API changes the message, only the API is tested, it
passes, and the worker breaks in production. No file says that one depends on the other.

**What we would do about it:** put an example message into `contracts/`, and test both sides against it. And test everything on
`main` and once a night, so a wrong filter is found within a day.

TaskFlow itself stays undivided. Both parts come from one image, and all tests take seconds.

## TC 2.4: why every action has a commit ID

An action is a program by somebody else that runs with our pipeline's rights. A name like `v4` can be moved to different code
at any time. This has happened:

- **March 2025:** the names of `tj-actions/changed-files` were moved to code that wrote the pipeline's secrets into its log
  ([CVE-2025-30066](https://nvd.nist.gov/vuln/detail/CVE-2025-30066)).
- **March 2026:** the same happened to nearly all version names of `aquasecurity/trivy-action`, a *security* tool, which
  the manual uses ([the project's own report](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)).

A commit ID is calculated from the content, so the code behind it can't change. Least permissions limit what a bad action can
do if one gets in anyway.
