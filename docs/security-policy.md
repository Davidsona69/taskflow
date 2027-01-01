# Security policy

What blocks a change, how fast we repair what is found later, and how somebody gets an exception.
**Owner:** David.

## What blocks a merge

| Found | Blocks? | Why |
|---|---|---|
| A password or key, anywhere in the history | Always. First revoke it: [leaked-credential.md](runbooks/leaked-credential.md) | Deleting the file doesn't help, because the old commit stays |
| A library of ours with a known weakness, of any severity | Yes | We chose these libraries ourselves, and the repair is usually one line in `requirements.txt` |
| CRITICAL or HIGH in the image, **and a repair exists** | Yes | Building again on a newer base usually repairs it |
| CRITICAL or HIGH in the image, **no repair exists** | No. It is listed on the pull request and looked at every week | See below |
| MEDIUM or LOW in the image | No. Repaired with the normal updates | If everything is urgent, nothing is |
| A serious finding in our own code or in the Terraform code | Yes | |

The same checks run every Monday on `main`, because most weaknesses are found long after the code was written.

## Why a weakness without a repair doesn't block

Nobody can do anything about it today. A check that can't be satisfied stops all work, including the work that makes
us safer, and after a week somebody switches the check off.

It is not forgotten. The pull request lists it, and on the first Monday after a repair appears, the check blocks by
itself. If the weakness is being attacked and we are reachable, we don't wait for a repair: we switch the affected
part off, as in [cve-response.md](runbooks/cve-response.md).

## How fast we repair what already runs

| Severity | Repaired in production within |
|---|---|
| Being attacked right now, and we are affected | 24 hours |
| CRITICAL | 2 working days |
| HIGH | 7 days |
| MEDIUM | 30 days |
| LOW | 90 days |

The time starts when our scan reports it. If we can show that the affected code can't be reached, the deadline moves
one line down. The reason is written in the exception.

## Exceptions

| | A weakness we accept for a while | A program that must break a cluster rule |
|---|---|---|
| **How to ask** | A pull request that adds it to `.trivyignore.yaml` | A pull request that adds a file to `deploy/policies/` |
| **What must be in it** | The CVE number, why we are not affected, the end date | Who asks, why, and the end date |
| **How narrow** | One CVE | One program, in one namespace, with one exact image |
| **Who decides** | The owner of this policy. Never the person who asks | The same |
| **How long** | At most 30 days. Once more with a new review. After that it is not an exception but a decision, and needs an ADR | The same |
| **How it ends** | By itself: after `expired_at` the check blocks again | By itself: on the date the exception is deleted, and the cluster refuses the program |

[exception-node-agent.yaml](../deploy/policies/exception-node-agent.yaml) is a worked example.

We tested the end of an exception by waiting for it, and it had **not** ended. Kyverno 1.20.0 reads `expiresAt` only
when it loads the exception. Our exceptions therefore carry a label with the same date, and Kyverno deletes them then.
An end date that nobody has tested is a wish.

### What this can't do yet

One person owns TaskFlow. So the rule "never the person who asks" can't be followed: David approves David. A second
owner has to be added to `.github/CODEOWNERS` before this is a real control.

## Seen working

- **Refused:** [pull request 24](https://github.com/Davidsona69/taskflow/pull/24) adds one old library,
  `python-multipart` 0.0.6. Two checks refused it: the library check, and the image check with 5 HIGH findings.
- **Accepted:** [pull request 23](https://github.com/Davidsona69/taskflow/pull/23), the same checks, no findings.
