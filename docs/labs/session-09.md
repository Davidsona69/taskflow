# Session 9: HTTPS and traffic

The certificate is issued and renewed by itself and is valid for 90 days. Plain HTTP is answered with 308, "use HTTPS". The certificate is signed by
ourselves, so a browser warns about it. On a real domain, Let's Encrypt would sign it, and only the name of the issuer would change.

**Finding a fault, one step at a time.** Users saw a 503. Rule for the hostname: fine. Certificate: fine. Pods: 3 of 3 ready. Addresses behind the
Service: **none**. The Service was looking for `taskflwo`. Each step rules out one half of the system, so nobody has to guess.

## TC 9.1: why a warning 21 days before the end

cert-manager renews a 90-day certificate 30 days before its end. At 21 days, it has therefore failed for 9 days, and it won't repair itself.

What can go wrong then: a changed DNS record, a limit at the issuer that lasts a week, a person who knows the domain and is on holiday. 21 days leave three
working weeks for that. With a warning at 2 days, one weekend would be enough to lose the site. The rule was tested with 20 days (it fires) and 22 days (it
doesn't).

## TC 9.2: trying again can make it worse

60 requests. A slow copy needs 5 seconds, and the entrance waits for 1.

| Slow copies | Attempts allowed | Requests that reached a copy | Answered |
|---|---|---|---|
| 1 of 3 | 1 | 60 | 40 |
| 1 of 3 | 2 | 80 | 54 |
| 1 of 3 | 10 | 90 | 60 |
| **all** | 1 | 60 | 0 |
| **all** | 10 | **600** | 0 |

If one copy is slow, a second attempt finds a healthy one. If all are slow, every attempt is one more request for a system that already has too much to do. Ten attempts
made ten times the load, and helped nobody. This is how a slow service becomes a dead one.

**Our values:** 2 attempts, only after an error or a timeout, and never for a request that adds something. nginx doesn't repeat those by itself, or a task
would be added twice.

**Jitter** means a random pause. If a thousand programs fail at the same moment and all try again after exactly one second, the next thousand requests arrive
together again. With a random pause between half a second and two, they spread out, and the service can breathe. nginx has no such pause, so it belongs into
the programs that call us.

## TC 9.3: a new version for those who ask

With the header `X-Canary: always`, 20 of 20 requests reached the new version, and without it 0 of 20. So colleagues can test in production before any user does.

Session 15 does something else: it sends a *share* of all users, chosen by chance, and measures whether they are worse off. A header proves that the new version works
for us. A share proves that it works for them.

## TC 9.4: two services, two sets of rules

`/api` gave up after 2 seconds, and `/admin` still answered after 3. A report for an administrator may take half a minute, and a task list may not. If both had the
long limit, a few slow reports could keep all connections busy, and the task list would stop too. Separate rules keep a fault in one from reaching the other.
