# The five ways a pod fails to work

We caused each one on purpose, on 1 January 2027. Start with `kubectl get pods`: the STATUS column says which row to
read.

| What you see | What it means | The command that shows why | What it said here | Root cause in one line |
|---|---|---|---|---|
| `ImagePullBackOff` | The machine can't download the image | `kubectl describe pod <pod>`, the events at the end | `failed to resolve reference "docker.io/library/taskflow:no-such-tag"` | The tag doesn't exist. Also common: a misspelled name, or no login for a private registry |
| `CrashLoopBackOff` | The program starts and ends, again and again | `kubectl logs <pod> --previous` | The program's last words | The program itself. Without `--previous`, you read the log of the new attempt, which has nothing in it yet |
| `OOMKilled` | It used more memory than its limit | `kubectl describe pod <pod>`, "Last State" | `OOMKilled, exit code 137` | 137 is 128 + 9, and signal 9 is "kill". The program gets no chance to write a log |
| `Pending` | No machine has room for it | `kubectl describe pod <pod>`, the events | `0/3 nodes are available: 1 node(s) had untolerated taint(s), 2 Insufficient cpu` | It asks for more CPU than any machine has left. What counts is what pods ask for, not what they use |
| Running, but nobody reaches it | The Service finds no pods | `kubectl get endpointslices -l kubernetes.io/service-name=<service>` | No addresses. The Service looks for `app: wrong-selector`, the pods have `app: taskflow` | The Service and the pods disagree about a label. Nothing reports an error, which makes this the hardest one |

The full output is in the results of `labs/session-05`, part `failures`.

## The order that always works

1. `kubectl get pods`: does it run, and is it ready?
2. `kubectl describe pod`: what did the cluster try?
3. `kubectl logs`, with `--previous` after a restart: what did the program say?
4. `kubectl get endpointslices`: does the Service know the pod?

It follows the life of a pod: place it, download it, start it, send it users.
