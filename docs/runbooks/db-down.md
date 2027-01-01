# Runbook: the database is not answering

## Impact

Nobody can list, add or complete tasks. Messages already in the queue are safe: the workers put them back and wait.

**The API pods are not the problem.** They are running but not ready, which is right: they stop receiving traffic
until the database is back. Restarting them does not help.

## First checks

1. `kubectl get pods -l app=postgres` Is there a pod? Is it ready?
2. `kubectl describe pod postgres-0` Look at the last events.
3. `kubectl logs postgres-0 --tail=50`, and `--previous` if it was restarted.
4. `kubectl logs deployment/taskflow --tail=5` The words tell two causes apart:

| The API's log says | Cause | Do this |
|---|---|---|
| `could not translate host name` | The address in the configuration is wrong | Roll back the release that changed it |
| `Connection refused`, or `timeout expired` | The database is not running, or cannot be reached | Continue below |
| `every database connection is busy` | Requests are waiting for a slow or missing database. Look for one of the lines above | Continue below |
| `too many clients already` | Too many connections | Scale the API down to 8 copies |

## Repair

| `kubectl get pods` or `describe` says | Do this |
|---|---|
| No pod at all | `kubectl get statefulset postgres`. If it wants 0 copies: `kubectl scale statefulset/postgres --replicas=1` |
| `Pending`, "volume node affinity conflict" | Its disk belongs to a node that is closed: `kubectl uncordon <node>` |
| `OOMKilled` | Raise its memory limit |
| `CrashLoopBackOff` | Read `--previous`. **Do not delete the disk** (the PersistentVolumeClaim). It is the only copy of the data |

The API recovers by itself, within about ten seconds of the database coming back.

## Afterwards

Check that nothing is stuck: the queue should fall to zero, and `redis-cli LLEN tasks:dead` should not have grown.
