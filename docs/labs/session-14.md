# Session 14: what is inside, and who may change it

- The practice password is in 0 files and in 3 old commits. Running pods have 0 passwords in their settings.
- Another program in the cluster asked Vault for our password and was refused.
- The image has a list of its 2,891 parts and a signature. The cluster accepted it, and it refused the same image after one change, both unsigned and signed with somebody else's key.
- All of TaskFlow, with its database, runs under these rules.

## TC 14.1, 14.2 and 14.4

[security-policy.md](../security-policy.md), [cve-response.md](../runbooks/cve-response.md), [rotate-the-database-password.md](../runbooks/rotate-the-database-password.md)

## TC 14.3: an action we use has been taken over

Somebody else can now change the code of an action in our pipeline. This is not a thought experiment: see the two cases in [session-02.md](session-02.md).

| What they could do | Before: actions by name, and the pipeline releases with Helm | Now |
|---|---|---|
| Run their code in our pipeline at all | At once: actions are used by name (`v4`, even `master`) | Not before we update the commit ID ourselves |
| Read the code | It is public anyway | The same |
| Change the code on `main` | No | No |
| Publish a false image | From the job that builds, at once | From the same job, which uses 8 actions, but only after we update an ID |
| Use the production cluster | Yes, its key is in the pipeline | No, the pipeline doesn't have one |
| Use a cloud account | With a stored key: yes, until somebody notices. With OpenID Connect, as in the manual: for some minutes | We have no cloud account, and no key for one |
| Change what development runs | Yes | From the job that writes to `taskflow-config`, which uses one action, made by GitHub itself. Staging and production need a pull request |
| Change the pipeline's rules unseen | Yes | `CODEOWNERS` asks the owner to look |

**What is left.** The building job is the weak point. If one of its 8 actions is bad on the day we update its ID, it can build a false image, and our own signature would be on it. Two things would help:
fewer actions in that job, and reading what changed before updating an ID. An ID also doesn't protect against an action that downloads something else while it runs.

`CODEOWNERS` only *asks*. To *demand* a review, the repository needs a second person: with one, nobody could approve anything.

## TC 14.5: one exception

A program that checks disks needs full access to the machine.

| Attempt | Result |
|---|---|
| Before the exception | refused |
| The named program, in its namespace, with its exact image | **allowed** |
| The same program in another namespace | refused |
| Another program in the same namespace | refused |
| Another image that uses the same name | refused |
| After the last day, using only Kyverno's `expiresAt` | **allowed, which is wrong** |
| After the last day, with our label | refused. The exception was deleted after 81 seconds, planned were 80 |
| The expired exception comes back from Git | refused |

The sixth line is a mistake in Kyverno 1.20.0, which we found by waiting. It reads the date only when it loads an exception. It has been repaired in Kyverno's code, but not in a
release yet. The way to ask for an exception is in [security-policy.md](../security-policy.md).
