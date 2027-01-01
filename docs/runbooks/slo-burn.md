# Runbook: users are getting errors or slow answers

For the alerts `ErrorBudgetBurnFast`, `TooManySlowRequests` and `NobodyIsServing`.

## Impact

Users see errors, or wait much longer than usual, when they list, add or complete tasks.

## First checks, one minute each, in this order

1. `kubectl get pods -l app=taskflow` Are they running and ready? How often were they restarted?
2. `kubectl get endpointslices -l kubernetes.io/service-name=taskflow` Does the Service have any addresses?
3. Grafana, "TaskFlow API: rate, errors, duration". Which route? Which status code? One pod, or all of them?
4. `helm history taskflow` or `kubectl rollout history deployment/taskflow` Was anything released in the last hour?

Say aloud what you have ruled out. Write it down with the time.

## Make it better first, find the reason later

| What you saw | Do this |
|---|---|
| A release in the last hour | `helm rollback taskflow`, or `kubectl rollout undo deployment/taskflow`. Do this before you understand it |
| No pod is ready, and `kubectl logs` says `db_unavailable` | [db-down.md](db-down.md) |
| Pods are ready, CPU is high, more requests than usual | `kubectl scale deployment/taskflow --replicas=8`. No more than 16, or the database runs out of connections |
| Slow answers on all routes, no release, normal traffic | Look at the database: `SELECT pid, state, wait_event_type, now() - query_start AS age, left(query, 60) FROM pg_stat_activity ORDER BY age DESC;` |

## Nothing helps

After 15 minutes, call the second person on the rotation. Not being alone is worth more than another theory.

## Do not

- **Do not restart or delete pods before you have saved their logs:**
  `kubectl logs <pod> --previous > before-restart.txt`. Restarting destroys the evidence.
- Do not change two things at once. You would never know which one helped.
