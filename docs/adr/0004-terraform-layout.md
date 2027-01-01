# ADR 0004: One directory and one state for each environment and region

- **Status:** accepted
- **Date:** 2027-01-01

## Context

TaskFlow needs development, staging and production, and later a second region. Terraform writes down everything it
manages in a state file. Whoever can change that file can change, or lose, everything in it.

## Options

| | Directories | Workspaces | Separate repositories |
|---|---|---|---|
| Damage one mistake can do | One environment in one region | The wrong workspace may be selected, and the commands look the same | One environment |
| Reviewing a change | The path in the pull request names the environment | The pull request does not show which workspace will be used | Clear, but one change needs several pull requests |
| Who may do what | Separate state keys and separate credentials for each directory | All workspaces share one backend and its credentials | Strongest: separate access to each repository |
| Repeated code | A few short files, because the work is in the modules | None | The most |

## Decision

Directories, with shared modules:

```
infra/
  modules/artifact-store/
  environments/
    dev/        main.tf  backend.tf
    staging/    main.tf  backend.tf
    prod/       main.tf  backend.tf
```

With a second region, each environment gets one directory for each region, such as `prod/eu-west-1` and
`prod/eu-central-1`, and the state key follows the path: `taskflow/prod/eu-west-1/terraform.tfstate`.

Production and development never share a state file, because:

- a lock held by a developer's plan would block an urgent production fix;
- a mistake in development, such as `terraform destroy`, could reach production;
- everyone who works on development would be able to read production's secrets, which state keeps in plain text.

## Consequences

Good: one mistake stays in one environment and one region, and the path in a review says where the change goes.

Bad: three sets of short files must be kept alike by hand, and raising a module's version takes three changes. We
accept that, because it also lets a new version reach development first and production last.
