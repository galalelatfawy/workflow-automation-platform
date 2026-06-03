# Security & encryption reference

Controls mapping to [SEC-* requirements](../../requirements-constraints-assumptions.md#13-security--compliance-requirements) and ISO 27001 / GDPR expectations.

---

## Identity & access (UI)

| Layer | Control |
|-------|---------|
| Entra ID | Single-tenant app; only Bikeleasing tenant |
| Dex OIDC | Embedded in argo-server; issuer validation |
| RBAC | `argo-admins` → admin; `argo-users` → submit; others denied |
| Cloudflare | WAF, rate limit (assumed) |
| ALB SG | Cloudflare IP ranges only |

**No local passwords** on Argo Server ([SEC-01](../../requirements-constraints-assumptions.md)).

---

## Identity & access (webhooks)

| Control | Detail |
|---------|--------|
| Auth | Entra OAuth2 client credentials |
| Token | Bearer JWT; audience = webhook gateway app |
| Authorization | App role `WorkflowTrigger` |
| Transport | HTTPS via Cloudflare → ALB |

Internal EKS producers may write Redis directly with AUTH + TLS ([A-12](../../requirements-constraints-assumptions.md)).

---

## Encryption at rest

| Resource | Mechanism |
|----------|-----------|
| RDS | Storage encrypted with CMK |
| Redis | `at_rest_encryption_enabled` + CMK |
| S3 artifacts | SSE-KMS (PII CMK) |
| S3 logs | SSE-KMS (logs CMK) |
| NATS PVC | EBS encrypted (gp3 default / account policy) |

---

## Encryption in transit

| Path | TLS |
|------|-----|
| User → Cloudflare | Yes |
| Cloudflare → ALB | Full (strict) |
| ALB → pods | HTTPS |
| Pod → RDS | SSL required (`require_ssl`) |
| Pod → Redis | TLS |
| Pod → S3 | HTTPS; bucket denies non-TLS |
| Pod → Slack | HTTPS |

---

## Secrets management

```
Doppler → AWS Secrets Manager → External Secrets Operator → Kubernetes Secret
```

| Rule | Enforcement |
|------|-------------|
| No secrets in Git | ExternalSecret references ASM keys only |
| No secrets in Helm values | Env from Secret refs |
| No secrets in ConfigMaps | — |

---

## PII & GDPR

| Topic | Design |
|-------|--------|
| PII in workflows | May appear in S3 artifacts |
| PII in logs | Avoid by convention; Datadog scrubbing ([A-22](../../requirements-constraints-assumptions.md)) |
| Retention | S3 lifecycle 365d on artifacts (confirm Legal — [A-21](../../requirements-constraints-assumptions.md)) |
| Erasure | Versioned artifacts + documented delete procedure |
| Audit | S3 access logs; CloudTrail for KMS/API |

---

## Network isolation

- RDS, Redis: private subnets, no public endpoints ([SEC-02](../../requirements-constraints-assumptions.md))
- Default-deny NetworkPolicies with explicit egress
- VPC endpoints for S3 where configured (no internet egress for artifacts)

---

## Compliance checklist (PoC)

- [ ] Entra SSO enforced in prd
- [ ] RDS/Redis SGs restrict to EKS nodes only
- [ ] S3 public access blocked; SSE-KMS on both buckets
- [ ] IRSA least privilege (no `s3:*` on `*`)
- [ ] Secrets only via ESO
- [ ] PII retention agreed with Legal
