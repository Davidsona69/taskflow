# TaskFlow

A small to-do list with a big machine around it. The application takes tasks and finishes them in the background. Everything else in this repository answers one question: **how does a
change get from a laptop to its users, safely and without anybody noticing?**

Built for the course CEC437, DevOps and IT Operations Engineering Lab, University of Buea.

## The system

```mermaid
flowchart LR
  user([User]) -->|HTTPS| front[ingress-nginx<br/>certificate from cert-manager]
  subgraph cluster [Kubernetes]
    front --> api[API<br/>3 or more copies]
    api --> db[(PostgreSQL)]
    api -->|message| queue[(Redis queue)]
    queue --> worker[Worker<br/>2 copies]
    worker --> db
    worker -.->|failed 4 times| dead[(tasks:dead)]
    vault[Vault] -.->|database password| api & worker
    watch[Prometheus, Loki, Tempo] -.->|measure| api & worker
    watch --> alert[Alerts:<br/>wake somebody, or write a ticket]
  end
```

## From a change to production

```mermaid
flowchart LR
  pr[Pull request] --> checks[Style, tests, passwords,<br/>libraries, image, chart]
  checks -->|all green| main[main]
  main --> image[One image,<br/>scanned, listed, signed]
  image --> config[taskflow-config:<br/>which version runs where]
  config --> argo[Argo CD,<br/>inside the cluster]
  argo --> dev --> staging -->|pull request| prod[Production:<br/>10%, 30%, 60% of the users,<br/>then everybody]
  prod -.->|too many errors or too slow| back[back to the old version,<br/>by itself]
```

## Run it

You need Docker, kind, kubectl, helm and curl.

```
make bootstrap   # about 2 minutes: a cluster with three machines, HTTPS, the databases and TaskFlow
make verify      # uses it like a person would, and checks the answers
make destroy     # removes everything
```

Then open `https://taskflow.localtest.me:8443/docs`. Your browser warns you, because the certificate is signed by ourselves.

## What it shows

| | Result | More |
|---|---|---|
| A release under load | 0 of about 2,750 requests failed, 78 without our protections | [Session 13](docs/labs/session-13.md) |
| Going back to the old version | 11 seconds | [Session 13](docs/labs/session-13.md) |
| A wrong health check | 7 useless restarts in 3 minutes, 0 with the right one | [Session 5](docs/labs/session-05.md) |
| A slow database | 85% of requests failed, and 0 after the repair. Our first explanation was wrong | [Post-mortem](docs/postmortems/2027-01-01-slow-database.md) |
| Eight faults on purpose | Each raised exactly one alert of ours, and the right kind | [Session 12](docs/labs/session-12.md) |
| A new database password, while people work | 24 seconds, no request failed | [Runbook](docs/runbooks/rotate-the-database-password.md) |
| An image that somebody changed | Refused by the cluster | [Session 14](docs/labs/session-14.md) |
| From nothing to a running system | 132 seconds | [Session 16](docs/labs/session-16.md) |

**[What did not work](docs/what-did-not-work.md)** is worth reading too.

For examiners: **[the final checklist](docs/evidence.md)**, with a link for each point, and with what is missing.

## Where things are

| Folder | What |
|---|---|
| `src`, `tests`, `migrations` | The application, its tests, and the changes of its tables |
| `charts/taskflow` | How it runs in Kubernetes, with one short file for each environment |
| `deploy` | Network rules, alerts, dashboards, security rules, Vault, and the contents of `taskflow-config` |
| `infra` | Cloud storage, described with Terraform |
| `ansible`, `packer` | The servers in front, described as code |
| `labs` | The experiments. Each can be repeated |
| `template` | A starting point for the next service, with all of this included |
| [`docs`](docs/labs/README.md) | Results, [decisions](docs/adr), [instructions for emergencies](docs/runbooks) and [post-mortems](docs/postmortems) |

How to contribute: [CONTRIBUTING.md](CONTRIBUTING.md).
