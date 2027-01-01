# myservice fails or is slow

**What users notice:** write this in one sentence.

## First, stop the damage

1. What changed in the last two hours? `git log --since=2.hours` in the Argo CD repository. If there was a release,
   revert it now and search for the cause afterwards.
2. Are there copies that can serve? `kubectl get pods -n myservice`
   - `CrashLoopBackOff`: `kubectl logs <pod> -n myservice --previous`
   - `0/1 Running`: it is not ready. `kubectl describe pod <pod> -n myservice`, and read the events at the end.
3. Are all of them busy? `kubectl get hpa -n myservice`. At the maximum: raise `replicas.max`.

## Then find the cause

- `kubectl logs deployment/myservice -n myservice --since=15m`
- The dashboard "myservice" in Grafana: which route fails, and since when?

## Who to tell

Write down a name and a channel here before you need them.
