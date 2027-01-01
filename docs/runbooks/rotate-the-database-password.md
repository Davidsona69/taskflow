# Runbook: a new database password

TaskFlow has two database users, `taskflow_a` and `taskflow_b`. They take turns. Vault holds the one that is valid
now, writes it into a file in each pod, and TaskFlow reads that file whenever it opens a connection. So nothing has
to be restarted.

## Which of the two?

| | Planned | Somebody else may have the password |
|---|---|---|
| Command | `scripts/rotate-db-password.sh planned` | `scripts/rotate-db-password.sh emergency` |
| Order | New one works → everybody uses it → old one stops | Old one stops → new one works → everybody uses it |
| Measured | 24 s, 0 of 2,201 requests failed | 1 s until the old one stopped, 135 of 2,238 requests failed |

**The order is the whole difference.** In the planned order, the old password works until the end. That is what
protects our users, and in an emergency it would protect the thief. So in an emergency we accept a short interruption.

If you are not sure, choose the emergency. A few seconds of errors cost less than a stolen database.

## After an emergency, this is not finished

1. **What did they do?** Look at the database's connections and logs since the password leaked. A new password
   doesn't undo anything.
2. **How did it leak?** If the way is still open, the new password leaks too.
3. Did they leave something behind, such as another database user? `\du` in `psql` lists them.
4. Write a post-mortem.

## If it stops halfway

- "connections still use taskflow_a": a pod has not read the new file. The old password still works, so users are
  fine. Find that pod with `SELECT client_addr FROM pg_stat_activity WHERE usename = 'taskflow_a'`, delete it, and run
  the command again.
- Vault doesn't answer: nothing has changed for running pods, but new pods can't start. Repair Vault first.

## How often

Every 90 days, and whenever somebody with access leaves. Mostly for the practice: the first rotation should not be
the one during an attack.
