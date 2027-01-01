# Session 10: servers as code

The first run changed 5 things on each server, the second one 0. That is the proof that the code describes a state and isn't a list of commands.

A broken template was refused before nginx used it: nginx itself checks the new file first. Both servers went on with the last good one.

## TC 10.1

[ADR 0003](../adr/0003-fleet-management.md)

## TC 10.2: why untested server code is worse than untested application code

Molecule starts a fresh container, runs the role twice, demands 0 changes the second time, and asks nginx for an answer. It runs for every change.

A mistake in an application breaks one copy, and the others go on. A mistake in server code runs as root, on all servers, within seconds, and it may break the very
access one needs to repair it.

## TC 10.3: somebody changed a server by hand

`--check --diff` found it without changing anything: `web1` had a timeout of 300 seconds instead of 10. `web2` was as it should be.

**Our rule:** look every night, repair nothing automatically, and open a ticket for each difference. Somebody had a reason, perhaps an incident at night. First find it, then put
the change into the code or undo it. A difference that is older than a week is repaired.

## TC 10.4: a password in a file

The file in Git is encrypted. In the pipeline, the key comes from its secret store into the program's environment. We searched afterwards: 0 files contained it.

| | Encrypted file (Ansible Vault) | Vault, from Session 14 |
|---|---|---|
| Who can read it | Everybody who has the one key, for ever | Each program for itself, and it is written down who asked |
| A new password | A commit, and a new run on all servers | One command, and programs notice by themselves |
| Somebody leaves the team | A new key, and all files encrypted again. Old commits still open with the old key | Their access is removed |
| What must be running | Nothing | Vault, or nothing can start |

For a few servers the file is enough. For many programs it isn't.
