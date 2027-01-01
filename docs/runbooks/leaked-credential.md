# Runbook: a live credential was pushed

**Use this when** a working key, token or password has reached a Git remote.
**Example:** a teammate pushed a working cloud key to a public repository 20 minutes ago.

**Order of work:** stop the harm, tell people, restore service, investigate, clean up, prevent.
Do not skip ahead to cleaning up Git. It feels productive, but the key still works while you do it.

## Steps

1. **Revoke the key at the provider.** Do this now, before anything else.
   *Because* it is the only action that makes every copy useless, including copies we don't know about.
   Public repositories are scanned by automated tools, so after 20 minutes assume someone has the key.
   If revoking it breaks our service, accept that: an outage ends, but stolen data does not come back.

2. **Tell the team lead and whoever owns the account.** Say what leaked, when it was pushed and when it
   was revoked. Never paste the key into the message.
   *Because* others may see strange activity or a broken service, and someone may need to call the
   provider. Reporting quickly is never punished here; hiding a leak makes it worse.

3. **Issue a new key and restore the service.** Give it only the permissions the service needs, keep it
   in the secret store, and redeploy.
   *Because* the service used the old key, so it has been broken since step 1. A narrower key also limits
   the damage if this happens again.

4. **Find out whether the key was used.** Read the provider's audit log from the moment of the push to the
   moment of revocation. Look for unknown addresses, new users or keys, new machines and data downloads.
   End any temporary sessions opened with the key, because those can outlive it.
   *Because* revoking stops new use but does not undo what was already done. An attacker's first move is
   often to create a second way in. If anything is found, treat it as a full security incident.

5. **Remove the key from the current code.** Read it from the environment instead, and merge that by
   pull request.
   *Because* otherwise the next person copies the same mistake.

6. **Decide whether to rewrite history.** Only now, and only if it is worth the disruption. Agree it with
   everyone who has a clone, then ask the host to clear its cached copies.
   *Because* this is tidying, not protection. See the next section.

7. **Stop it happening again.** Turn on secret scanning with push protection, run a secret scan before each
   commit and in CI, and prefer short-lived credentials. Write a blameless review within a week.
   *Because* a person made an ordinary mistake, and the system allowed it to reach a public repository.

## Why rewriting history is not the first action

It takes time, and the key works the whole time. It also doesn't touch the provider, which is the only
place the key can be switched off.

## Why rewriting history is not sufficient by itself

Rewriting changes our copy of the repository. It cannot reach:

- clones and forks that other people already have;
- copies collected by scanners;
- old commits the host may still serve by their ID, or keep in pull request pages;
- build logs and caches that printed or stored the key.

Anyone holding one of those copies still has the key. Only revoking it makes the copy worthless. That is
why a revoked key left in history is harmless, and a live key removed from history is not.

## Seen in this repository

Commit `b65693c` added a fake key in an example file and `6ab396e` removed it one commit later. The file is
gone from `main`, but `git log -p --all -S 'sk-live'` still finds both commits. The key was never real.

## Done when

- [ ] The old key is refused when tried
- [ ] The service works with the new key
- [ ] The audit log has been read for the whole exposure window, and the result written down
- [ ] The key is gone from the current code
- [ ] At least one preventive control was added or confirmed
