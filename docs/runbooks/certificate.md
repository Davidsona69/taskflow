# Runbook: the certificate has expired, or soon will

## Impact

Browsers show a full-page warning, and apps refuse to connect. The servers themselves are healthy, so every other
dashboard is green.

## First checks

1. What do users really receive?
   `openssl s_client -connect <host>:443 -servername <host> </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -dates`
2. What does cert-manager think? `kubectl get certificate,certificaterequest,order,challenge`
3. `kubectl describe certificate taskflow-tls` The reason is in the last events.

## Repair

| What you saw | Do this |
|---|---|
| cert-manager says the certificate is fine, users get an old one | Someone replaced the Secret: `kubectl delete secret taskflow-tls`. cert-manager makes a new one within seconds |
| A challenge is `pending` | Let's Encrypt can't reach us over plain HTTP on port 80. Check DNS, the firewall and the ingress |
| `rateLimited` | Too many attempts. Wait, and use the staging issuer for tests |

## Prevent it

`CertificateExpiresSoon` fires 21 days before the end. If this was a surprise, find out why that alert was missed.
