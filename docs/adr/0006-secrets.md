# ADR 0006: Passwords come from Vault

- **Status:** accepted
- **Date:** 2027-01-01

## Context

The database password was a Kubernetes Secret, made by a script. Three things were wrong with that. Everybody who may read Secrets in the namespace can read it. Nobody can say later who did. And a new
password means restarting everything at the right moment, so in practice it never changes.

Since Session 15, Git decides what runs in the cluster, and a password must not be in Git. So it needs its own way in.

## What we compared

| | Who can read it | A new password | What must be running |
|---|---|---|---|
| Kubernetes Secret | Whoever may read Secrets in the namespace | By hand, and a restart | Nothing extra |
| Encrypted in Git (Sealed Secrets, Ansible Vault) | The cluster, and whoever has the key | A commit, and a restart | One small program, or none |
| **Vault** | One program, recognised by its Kubernetes identity. Every reading is written down | One command, no restart | Vault, highly available |
| The cloud's own service | As with Vault | As with Vault | Nothing of ours, but it ties us to that cloud |

## Decision

Vault, with two database users that take turns. A helper in each pod writes the current password into a file, and TaskFlow reads the file whenever it opens a connection.

## Consequences

Good:

- A new password takes 24 seconds, and no request failed.
- No password in Git, in a pod's settings, or in the output of `kubectl describe`.
- Another program in the cluster that asked for it was refused.

Bad:

- **Vault is now the most important thing we run.** If it is down, running pods go on, but no new one can start. So it would break every release, and every repair.
- It must be unlocked after each restart. In production, a key of the cloud would do this. In our lab it runs in a development mode that forgets everything.
- Each pod has one more container, which needs memory.
- For a team with one application and no rotation, it is too much. An encrypted file in Git would do.

`make bootstrap` doesn't use Vault. It makes random passwords and keeps them in Kubernetes Secrets, so the system starts on a laptop without any preparation.
