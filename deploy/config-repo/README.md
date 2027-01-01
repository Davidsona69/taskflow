# taskflow-config

What runs where. The cluster reads this repository and makes itself equal to it. Nobody runs `kubectl apply`.

| Folder | What it holds |
|---|---|
| `apps/taskflow-<env>.yaml` | Which image and which commit of the chart an environment runs. A release changes only this file |
| `environments/<env>/values.yaml` | The environment's own settings |
| `datastores/` | How each environment gets its database password |
| `bootstrap.yaml` | The one file that is applied by hand, once for each new cluster |

## Release

1. A merge in `taskflow` builds and signs an image, and commits it here for **dev**.
2. Run the workflow **promote** with `staging`, and merge its pull request.
3. Run it again with `prod`. A second person approves.

## Undo a release

```
git revert <commit> && git push
```

The cluster follows within three minutes, or at once if the webhook is set up.

If a canary is still running, stop it first. Argo CD finishes one release before it starts the next, and it would only
look at your revert afterwards:

```
kubectl argo rollouts abort taskflow -n prod
```

## A new cluster

Install Argo CD, External Secrets and, for the canary, Argo Rollouts, ingress-nginx and Prometheus. Then:

```
kubectl apply -f bootstrap.yaml
```

Everything except the data comes back by itself. Data comes back from a backup.
