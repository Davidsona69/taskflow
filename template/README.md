# myservice

Made from taskflow-template: a small web service with everything around it that a real one needs.

## Start, in under an hour

You need Docker, kind, kubectl, helm and Python 3.12.

1. On GitHub, choose **Use this template**, and clone your new repository.
2. Give it its name: `./init.sh <service-name> <github-owner>`. This replaces `myservice` and `OWNER` everywhere.
3. `make test` runs the tests. `make up` starts a small cluster with your service in it. `make down` removes it.
4. Push to `main`. The pipeline checks, builds, scans, signs and publishes the image.
5. Copy `deploy/application.yaml` into your Argo CD repository. Write the image digest from step 4 into it.
6. Put your own code in `src/main.py`, and change the three numbers in "What you must decide".

## What you get

| | Where |
|---|---|
| Checks for style, tests, known weaknesses and passwords | `.github/workflows/ci.yml` |
| A small image that doesn't run as root | `Dockerfile` |
| Health checks, autoscaling, safe maintenance and a closed network | `chart/` |
| Three alerts, a dashboard and a runbook | `chart/templates/monitoring.yaml`, `docs/runbooks/` |
| Delivery from Git | `deploy/application.yaml` |

## What you must decide

These are guesses until you have measured your own service. All are in `chart/values.yaml`.

- `resources`: run it for a week, then ask for what it used plus a little.
- `alerts.maxErrors` and `alerts.maxSeconds`: what your users accept.
- `replicas`: at least 2, or every update is an interruption.

## When you need something else

The template is the easy road, not the only one. These are the places to leave it:

- **Another language:** replace `src/`, `tests/` and the `Dockerfile`. Everything else only needs `/healthz`, `/readyz`
  and `/metrics` on port 8000.
- **A database:** add its address to `env` in the values, and its port to `network.allowTo`. Keep it out of `/healthz`:
  if the database is down, a restart of your service helps nobody.
- **Something the chart can't do:** add a file to `chart/templates/`. It is your copy, so nothing will overwrite it.
- **A rule gets in your way:** write down why in `docs/adr/`, then change it.

## When something is unclear

That is a mistake in this file. Please open an issue with the question you had.
