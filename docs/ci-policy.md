# Rules for the pipeline

## Flaky tests

A flaky test fails sometimes, although nothing is wrong. One such test costs more than it looks: after the third false
alarm, people press "run again" without reading, and then they do the same when the alarm is real.

We tried it with a test that is wrong one time in four. The results are in `labs/session-02`, part `flaky`.

| Question | Our rule | Why |
|---|---|---|
| **How do we notice?** | When a test fails, the pipeline runs the failed tests once more. If they pass, it writes "flaky" and **still fails** | A repeat that turns the pipeline green would hide mistakes that appear only sometimes, such as two users at the same moment. Those are the ones that hurt most |
| **What happens then?** | Whoever sees it first puts the test in quarantine, in a pull request of its own: `@pytest.mark.quarantine(until=..., owner=..., reason=...)` | It still runs and is still shown, but doesn't block. Everybody else can go on working the same hour |
| **Who repairs it?** | The person named in `owner`. By default, whoever changed the test or the tested code last | "The team" repairs nothing |
| **How long?** | 14 days at most. The pipeline refuses a longer date | Two weeks fit into one planning period. Nobody can say there was no time |
| **What if nobody repairs it?** | After the date, the test blocks again, by itself | A reminder can be ignored, a red pipeline can't |
| **How many at once?** | 3. Before a fourth one, repair one | If 5% of the tests are in quarantine, the pipeline no longer says much |
| **May we delete it?** | Yes, if the owner can say which mistake it would have found, and that another test finds it | A test that nobody can explain protects nothing |

Most flaky tests have one of four causes: they use the real clock, they depend on the order of other tests, they
don't wait for something long enough, or the mistake is in our code after all. Check the last one first.

## Order

Cheap checks run first. A forgotten space is found in seconds, and no slower job starts after it.

## Actions from other people

Each one is pinned to a commit ID, not to a version name, because a name can be moved to different code. Each job has only
the permissions it needs. The reasons are in [labs/session-14.md](labs/session-14.md).

## What blocks a merge

Style, commit messages, tests, 70% coverage, passwords in the history, and the rules in
[security-policy.md](security-policy.md). An administrator can't skip them either.
