# ADR 0001: Branching model

- **Status:** accepted
- **Date:** 2027-01-01

## Context

We ship TaskFlow in two ways:

- a **web service**, where we control the only running version and can deploy at any time;
- an **on-premises version**, which two customers run on older releases and upgrade when they choose.

The web service needs small changes merged often. The on-premises customers need fixes without being forced
to take new features. One branch cannot be both the newest code and an old release, so the model has to
say where old releases live and how fixes reach them.

## Decision

**Trunk-based development, with one release branch for each supported on-premises release.**

1. `main` is the trunk. It is protected and always deployable. The web service ships from it.
2. Work happens on short-lived branches, merged by pull request, normally within a day or two.
3. Unfinished features are merged switched off, behind a flag, instead of waiting on a long branch.
4. An on-premises release is a tag on `main`. `release/X.Y` is created from that tag only when the release
   needs its first fix.
5. **Fixes go to `main` first, then are cherry-picked** to each affected release branch with
   `git cherry-pick -x`, which records the original commit. Release branches never merge back.
6. Release branches take fixes only. A branch is deleted when its last customer has upgraded.

If a fix no longer applies because the code on `main` has changed, it is written on the release branch and
the pull request explains why `main` does not need it.

## Alternatives considered

| Option | Why not |
|---|---|
| **GitFlow** (`develop`, `main`, release and hotfix branches) | Supports old releases, but every change crosses several long-lived branches. Integration is delayed and conflicts grow, a cost the web service would pay every day for the sake of two customers |
| **Trunk only, no release branches** | Simplest, and right if we had only the web service. Here a customer needing one security fix would have to take every new feature with it |
| **One long-lived branch per customer** | Each branch drifts until it is a separate product. Every fix is done again for each customer, and the cost grows with each new one |

## Consequences

**Positive**

- The web service keeps small, frequent and easily reverted changes.
- A customer can receive a security fix without new features.
- `main` always holds every fix that still applies, so upgrading never brings an old bug back.

**Negative**

- **Every supported release costs work.** A fix may need three pull requests and three test runs.
- **A backport can be forgotten.** Nothing in Git warns us. Each fix needs a checklist of supported releases.
- **Cherry-picks get harder with age**, as `main` moves away from the old code.
- **Flags add complexity.** Each one doubles the states to test until someone removes it.
- **`main` must stay healthy**, so this depends on a fast, trusted pipeline. Without one, a bad merge
  reaches everybody.

## Review this when

- there are more than three supported on-premises releases, or
- backports take more than about a day a month, or
- the last on-premises customer moves to the web service, which would remove the need for release branches.
