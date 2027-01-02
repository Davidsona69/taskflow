# The final checklist

The lab manual's list of what has to be shown at the end (Session 16), and where each thing is. What is missing says so.

| Required | Where | Missing |
|---|---|---|
| Can be built from a clean copy | `make bootstrap` in 132 s, `make verify`, [session-16](labs/session-16.md). A machine did it, from a fresh copy | A second person, on their own computer |
| Checks that stop a bad change | [A green run](https://github.com/Davidsona69/taskflow/actions/runs/53176712866). Two that were stopped: [a library with a known weakness](https://github.com/Davidsona69/taskflow/pull/24), [a storage without an owner](https://github.com/Davidsona69/taskflow/pull/29). [ci-policy](ci-policy.md) | |
| A small, scanned, signed image | Size and weaknesses: [session-03](labs/session-03.md), [cve-triage](cve-triage.md). Parts list and signature: [session-14](labs/session-14.md) | The signature on the first real release. It is made when something reaches `main` |
| Correct health checks | [session-05](labs/session-05.md): 7 useless restarts with the wrong check, 0 with the right one | |
| Autoscaling, disruption budget, network rules, rights, quotas | `charts/taskflow`, `deploy/base`. Emptying a machine: [session-06](labs/session-06.md), TC 6.2 | |
| One chart for three environments | [session-07](labs/session-07.md). Every pull request shows what would change in the cluster | |
| Infrastructure as code | `infra`, [session-08](labs/session-08.md), [pull request 29](https://github.com/Davidsona69/taskflow/pull/29) with the plan | A real cloud. It runs against LocalStack |
| HTTPS that renews itself | [session-09](labs/session-09.md), [what to do when the alarm rings](runbooks/certificate.md) | A certificate that browsers trust. That needs a domain |
| Goals, dashboards, alarms | [slo](slo.md), `deploy/dashboards`, [session-12](labs/session-12.md): eight real faults, eight alarms | |
| Practice with accidents | Times in [session-12](labs/session-12.md). Post-mortems: [slow database](postmortems/2027-01-01-slow-database.md), [too many labels](postmortems/2027-01-01-cardinality.md). The repair that was built: [pull request 22](https://github.com/Davidsona69/taskflow/pull/22) | |
| Releases and changes of the database that nobody notices | [session-13](labs/session-13.md): 0 failed. `migrations` has the three steps | The way back was practised on one day, and the manual wants three |
| Security checks, no readable passwords | [security-policy](security-policy.md), [session-14](labs/session-14.md) | |
| The cluster reads Git, a few users first | [session-15](labs/session-15.md): `git revert` in 49 s, a bad release stopped after 63 s | |
| Costs | [cost-report](cost-report.md) | A real bill. The prices are AWS' own |
| Delivery numbers | [dora-metrics](dora-metrics.md), with the method | Two of the four, because nobody uses a production yet |
| Six decisions, four runbooks, two post-mortems | [6 decisions](adr), [7 runbooks and one for leaked passwords](runbooks), [2 post-mortems](postmortems) | |
| What did not work | [what-did-not-work](what-did-not-work.md) | |
| A colleague uses the template | `template`, [session-16](labs/session-16.md) | The colleague. A machine followed the instructions |
