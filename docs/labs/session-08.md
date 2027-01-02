# Session 8: Terraform

The second plan after applying said "No changes". A tag changed by hand was found by the next plan and put back. A bucket made by hand was
adopted with `import`, and the plan after it said "No changes" too.

## TC 8.1: the state is wrong

The state is Terraform's memory of what belongs to it. We removed a bucket from it, while the bucket still existed.

The plan then wanted to **create** the bucket again, and that failed, because the name is taken. **The dangerous part:** before it failed, it had
already removed the bucket's encryption, its old versions and its protection against the public. A failed apply isn't an undone apply.

Repaired with `terraform import`, followed by one more apply. The steps are in [terraform-state.md](../runbooks/terraform-state.md), together with a lock
left behind and a lost state file.

## TC 8.2: a fixed version protects the people who use a module

We changed the module's default from 30 days to 1.

| | Their next plan |
|---|---|
| Uses version `v1.0.0` | No changes |
| Uses whatever is newest | Deletes old files after one day |

## TC 8.3

[ADR 0004](../adr/0004-terraform-layout.md)

## TC 8.4: a rule of our own

Every resource needs the tag `CostCentre`, or nobody can say later who pays for it. The rule is in `infra/policies/`, and a pull request without the
tag is refused.

Tried in [pull request 29](https://github.com/Davidsona69/taskflow/pull/29), which removed the tag: 16 checks passed, and one failed, ours.
