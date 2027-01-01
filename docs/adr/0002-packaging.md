# ADR 0002: Package TaskFlow with Helm

- **Status:** accepted
- **Date:** 2027-01-01

## Context

TaskFlow runs in three environments: dev, staging and production. They need different numbers of copies, limits,
hostnames and log levels, but they must run the same image. Copying the manifests three times would let the copies
drift apart. We built the same three environments twice, with a Helm chart (`charts/taskflow`) and with Kustomize
overlays (`deploy/overlays`), and compared them.

## Comparison

| Question | Helm | Kustomize |
|---|---|---|
| A one-line change, such as the log level | One line in a values file. The effect is only visible once rendered | One patch line if the setting exists already, a longer patch if it does not |
| Giving it to another team | One versioned package with documented settings | They copy or reference our folder, and must know its insides to patch it |
| Finding a mistake | Errors point at the template after rendering, which can be hard to read | Plain YAML, so errors are easier to place. A patch on a wrong path fails at once |
| A resource only some environments want, such as the autoscaler | `if .Values.autoscaling.enabled` | No conditions. Dev has to delete what the base added |
| Undoing a release | `helm rollback`, and `--atomic` undoes a failed release by itself | Not included. Apply the older version again from Git |
| Learning it | A template language on top of YAML | Almost only YAML |

## Decision

We use Helm. Two needs decided it: the autoscaler and disruption budget exist only in some environments, and a failed
release must undo itself. The overlays stay in the repository as the comparison and are not deployed.

## Consequences

Good:

- One package and three short values files, each holding only what is different.
- Releases have a history, can be rolled back, and can be tested with `helm test`.

Bad:

- Templates are harder to read than YAML, and indentation mistakes appear only after rendering.
- A misspelled setting is ignored silently. Reviewing the rendered result is therefore required, not optional.
- Helm keeps its own record of each release in the cluster. A change made by hand with `kubectl` is not in it.
- Two descriptions of the same system exist until the overlays are removed.

## Why reviewers look at the rendered difference

The pull request check posts the output of `helm diff upgrade`. A change of one line in `values.yaml` can change
several resources, and a change in a template can change nothing in production. The source shows what was typed. The
rendered difference shows what the cluster will do, which is what the reviewer is approving.
