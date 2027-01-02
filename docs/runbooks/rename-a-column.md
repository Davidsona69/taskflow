# Runbook: rename a database column without stopping

During every release, the old and the new version run side by side for a while, on one shared database. So the
database must suit both of them, at every moment. That takes three releases:

| Release | Database, before the release | Code | Can we go back? |
|---|---|---|---|
| 1. Expand | Add `name`. Copy the titles into it. Allow `title` to be empty | Writes both, reads `title` | Yes |
| 2. Migrate | Copy once more: old copies wrote rows without a name during release 1 | Writes both, reads `name` | Yes |
| 3. Contract | After the release: drop `title` | Uses `name` only | **No.** Only forward |

Wait between releases until every copy runs the new version and it has proved itself. Release 3 can wait for weeks.

## Rules

- **Only add things before a release. Only remove things after one.** `src/migrate.py` enforces this: files with
  `_contract_` in their name run after the release, all others before it.
- **Never copy a large table with one UPDATE.** It locks every row until the last one is done. Use small portions.
- **The name in the API does not change.** Clients still send and receive `title`. What we call the column is our
  own business. What the API calls it is a promise.

## If someone dropped the column too early

Going back to the previous version does not help: that version needs the column too. Put it back, with its values:

```sql
ALTER TABLE tasks ADD COLUMN title TEXT;
UPDATE tasks SET title = name;
```

This works only because `name` holds a copy. Without one, the last backup is all there is.
