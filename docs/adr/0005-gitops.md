# ADR 0005: The cluster fetches its releases from Git

- **Status:** accepted
- **Date:** 2027-01-01

## Context

Until Session 14, a release was *pushed*: somebody, or the pipeline, ran `helm upgrade` against the cluster. So whoever
releases needs the keys of production. Now a program inside the cluster, Argo CD, *pulls*: it reads a second Git
repository, `taskflow-config`, and makes the cluster equal to it.

## Who can change production? (TC 15.1)

| | Push, with Helm | Pull, with Argo CD |
|---|---|---|
| The pipeline's secret store at GitHub | Holds the cluster's key | Holds a key that can only write to `taskflow-config` |
| Every machine that runs the release job | Has the cluster's key while it runs | Nothing |
| Every action used in that job, written by other people | Can read the cluster's key | Nothing |
| Whoever can change the pipeline's files | Can use the key for anything | Can propose a version. Production still needs a review |
| The laptop of each person who releases | Holds the key, for months | Nothing. One key for emergencies, kept apart |
| Argo CD, inside the cluster | Does not exist | **Can change nearly everything** in the cluster |
| Whoever may merge into `taskflow-config` | Does not exist | Decides what runs in production |

So the risk has not disappeared. It moved from about five places outside into two: one program in the cluster, which
can't be reached from the internet, and one repository, where every change has a name, a date and a review.

## Decision

We use Argo CD, with a configuration repository of its own.

- The pipeline builds the image and writes its digest into `taskflow-config`. It has no access to the cluster.
- Development follows by itself. Staging and production need a pull request, and production a review.
- Argo CD's default project, which may do anything, is closed. TaskFlow's project may use two repositories and three
  namespaces.

## Consequences

Good:

- What runs is written down. "Who changed this, and when?" is answered by `git log`.
- Going back is a `git revert`. It needs nobody who knows Kubernetes.
- A change made by hand is undone by itself.
- After a disaster, the cluster builds itself again from Git.

## The case against it

- **Everything takes a detour.** A change of one number needs a commit and a wait. During an incident that feels slow,
  and the quick change by hand is undone while you look at it.
- **One more thing to run and to learn.** If Argo CD is broken, users notice nothing, but nobody can release.
- **Errors appear far from their cause.** The pipeline is green, and the release fails minutes later in another
  program. Somebody has to look there, or be told.
- **Two programs can fight over one setting.** See below.
- **Passwords can't be in Git**, so they need a second way in. Ours are made in the cluster or come from Vault.
- **Git describes the wish, not the data.** A database is not restored by it.

It suits badly:

- **One person with one small application.** `make bootstrap` and Helm do the same with a tenth of the parts. TaskFlow
  has one developer: we chose GitOps to learn it, and because the second environment was the moment it began to pay.
- **Anything that isn't a description of a final state**, such as moving data, or a phone app in a store.
- **Places where the cluster may not read from outside**, without a copy of the repository inside.

## When two programs want different things (TC 15.2)

| | Who wants what | Repaired with |
|---|---|---|
| **The number of copies** | Git says 2, the autoscaler says 5 because there is load. Each undoes the other | Leave the number out of Git when an autoscaler decides it. If it must stay, `ignoreDifferences` **and** `RespectIgnoreDifferences=true` |
| **cert-manager's `caBundle`** | Git has an empty field in the webhook's settings. cert-manager fills in its own certificate. Argo CD would empty it again, and then the cluster refuses every certificate request | `ignoreDifferences` for that one field |

The rule behind both: **every field has one owner.** If a program in the cluster decides a value, it doesn't belong in
Git.
