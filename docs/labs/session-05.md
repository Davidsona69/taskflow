# Session 5: Kubernetes

## The most important result: what a wrong health check does

The database was away for 3 minutes.

| The question "are you alive?" | Restarts | Users were sent to the API | Back after the database returned |
|---|---|---|---|
| asks the database too (`/readyz`) | 7 | no | 6 s |
| asks only the program (`/healthz`) | 0 | no | 6 s |

The restarts helped nothing. A restart repairs a program that hangs, not a database that is away. So "alive" must never ask about
somebody else, and "ready" must.

## TC 5.1

[k8s-failure-catalogue.md](../k8s-failure-catalogue.md)

## TC 5.2: replacing every copy while people use it

| | Requests | Failed |
|---|---|---|
| With a pause of 5 seconds before stopping | 7,001 | 0 |
| Without it | 7,001 | 79 |

When a pod stops, two things happen at the same moment: the program is told to end, and the cluster starts to take it off the list
of addresses. The second one takes a little longer, because every machine has to hear about it. In that gap, users are still sent to
a program that is ending. The pause lets the list catch up. After it, the program receives SIGTERM, finishes the requests it has, and
ends. If it needs longer than `terminationGracePeriodSeconds`, it is killed.

## TC 5.3: not all on one machine

With the rule for spreading, the copies were on both machines. With one machine closed, all three went to the other one, because our
rule is a wish (`ScheduleAnyway`) and not a must. With a must, they would have stayed `Pending`.

If all copies are on one machine and it fails, everything is gone until Kubernetes notices and starts them elsewhere. That takes
minutes. Three copies on one machine protect against a crash of the program, not of the machine.

## TC 5.4: wait outside, or try again inside?

An extra container that waits for PostgreSQL held all three pods at `Init:0/1`, without restarts.

Trying again inside the program is better for us, because it also helps when the database goes away later. A waiting container is right
when the program can't be changed, or when something must be finished before it starts, such as moving the tables to a new version.
