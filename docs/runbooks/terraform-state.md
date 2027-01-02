# Runbook: Terraform state problems

State is Terraform's list of what it manages. Losing it deletes nothing in the cloud, but Terraform then no longer
knows that those things are its own.

Everything below was practised in `labs/session-08/run.sh state`.

## Before anything else

1. **Stop all applies.** Disable the `terraform` workflow, and tell the team.
2. Save a copy of the state as it is now: `terraform state pull > before-repair.json`. Treat it as a secret, and
   delete it afterwards. State can hold passwords in plain text.
3. Run `terraform plan`, and read it. **Do not apply it.**

## A resource is missing from the state

**Signs:** the plan wants to create something that already exists.

**Danger:** the plan may also say "delete and create" for everything attached to that resource. In our test the apply
failed because the bucket already existed, but **by then it had already removed the bucket's encryption, versioning
and public access block.** A failed apply is not a harmless apply.

1. Find the address in the plan, such as `module.artifacts.aws_s3_bucket.this`, and the real name in the cloud.
2. `terraform import <address> <real name>`
3. `terraform plan` must say "No changes". If it doesn't, correct the code or import what is still missing.

## A lock was left behind

**Signs:** `Error acquiring the state lock`, with an ID, a person and a time.

1. Look at **Who** and **Created**. Ask that person, or open that pipeline run.
2. Only when you are sure nothing is running: `terraform force-unlock <ID>`
3. Run `terraform plan`. The killed apply may have done half of its work.

Never remove a lock because it is in your way. Two applies at once can corrupt the state.

## The state is corrupted or gone

1. The state bucket should keep old versions. Restore the last good one:
   `aws s3api list-object-versions --bucket <state bucket> --prefix taskflow/<environment>/`
2. Or push a copy that you trust: `terraform state push <file>`. Terraform refuses a copy that is older than the
   current state. Use `-force` only if you know why it is refusing.
3. `terraform plan`, then import whatever was created after that copy was made.

## Someone changed the cloud by hand (drift)

The plan shows what will be put back. Decide by this rule, agreed before the next incident:

- **Put it back** (apply the code) by default.
- **Write it into the code** if the change fixed a real problem. Whoever made it opens the pull request within one
  working day.
- A change that weakens security is put back at once, and discussed afterwards.
