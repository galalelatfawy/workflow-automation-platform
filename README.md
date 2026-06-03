# Workflow Automation Platform — Bikeleasing

**Senior DevOps / SRE Lead — Case Study**  
*Deploy · Wire · Operate*

---

## Summary

End-to-end workflow automation platform deployed on Bikeleasing's existing Amazon EKS. Enables developers and operations staff to automate recurring tasks — data pipeline triggers, notification workflows, sync retries, scheduled reports — without leaving the GitOps loop.

> **Source of truth:** [`Bikeleasing-Workflow-Platform-Design-Documentation.docx`](Bikeleasing-Workflow-Platform-Design-Documentation.docx) v1.0 (2026-06-01). This card is the executive summary; the DOCX is the formal design (15 sections + 2 appendices).

**Stack:** Argo Workflows · Argo Events · ElastiCache Redis · NATS JetStream · Datadog
**SLO:** ≥ 99.5% weekly workflow success · RTO < 15 min · RPO < 5 min (RDS PITR)
**Scale:** < 100 executions/day · ~10–15 concurrent · peak 08:00–17:00 CET

**Non-goals (PoC):** no branching / fan-out / HITL approvals · no per-team namespaces · no legacy migration · no active-active multi-region.

---

## At-a-glance decisions

| Decision | Choice | Why |
|---|---|---|
| Orchestration | Argo Workflows + Argo Events | GitOps-native; free Dex SSO; native MSK EventSource |
| Ingress queue | ElastiCache Redis Streams | One instance serves queueing + caching; < 100 exec/day fits cache.t3.small |
| Event bus | NATS JetStream (in-cluster) | Decoupled from MSK; lightweight StatefulSet; Argo's recommended backend |
| SSO | Dex OIDC + Microsoft Entra ID | Zero extra deployments; per-WorkflowTemplate RBAC |
| Secrets | Doppler → ASM → ESO → K8s | No secrets in git, Helm values, or ConfigMaps |
| Observability | Datadog (metrics, logs, SLOs, traces) | Aligned to existing stack; 7 monitors, 4 SLIs, multi-window burn alerts |
| IaC / GitOps | Terraform + ArgoCD App-of-Apps | Per-env AWS accounts; isolated S3 state + DynamoDB lock |

---

## Architecture

![Platform Architecture](docs/diagrams/03-Architecture.png)

Diagrams: [`docs/architecture/architecture.drawio`](docs/architecture/architecture.drawio) (system context, container, executive, VPC, deployment) and [`docs/architecture/data-flow.drawio`](docs/architecture/data-flow.drawio) (triggers + execution). Sketches: [`docs/diagrams/03-Architecture.png`](docs/diagrams/03-Architecture.png), [`docs/diagrams/secrets.png`](docs/diagrams/secrets.png), [`docs/diagrams/sso.png`](docs/diagrams/sso.png).

Five trigger paths converge on a Sensor → Workflow CRD → side effects (RDS, S3, Slack):

| Trigger | Path | Authentication |
|---|---|---|
| MSK / Kafka | Kafka EventSource → EventBus → Sensor | SCRAM + TLS |
| REST / webhook | ALB → webhook-gateway → Redis XADD → RedisStream ES | Entra client-credentials JWT |
| Cron | Cron EventSource → EventBus → Sensor | N/A |
| Manual | Argo Server UI | Entra SSO + RBAC |
| Internal EKS | Direct Redis XADD or Workflow API | NetworkPolicy + Redis AUTH + IRSA |

Durable state lives in RDS, S3, and etcd-backed CRDs — never pod-local volumes.

---

## Environment sizing (eu-central-1)

| Resource | dev | stg | prd |
|---|---|---|---|
| RDS instance | db.t3.small | db.t3.small | db.t3.large (Multi-AZ, PITR) |
| RDS storage | 10 GiB gp3 | 10 GiB gp3 | 100 GiB gp3 (autoscale) |
| RDS backup | 7 d | 7 d | 30 d + PITR (5 min) |
| ElastiCache Redis | cache.t3.small (single) | cache.t3.small (single) | cache.t3.large (1+1 + AUTH) |
| S3 buckets | artifacts-PII · logs · archive | same | same (365 d / 365 d / 730 d lifecycle) |
| NATS EventBus | 1 replica | 1 replica | 3 replicas + PDB, gp3 PVC 5 GiB |
| workflow-controller | 1 | 2 | 2 + PDB + anti-affinity |
| argo-server | 1 | 2 | 2 + PDB + anti-affinity |
| ArgoCD sync (platform) | Auto | Auto | **Manual** (maintenance window) |

Indicative monthly cost: ~$245 dev · ~$245 stg · ~$1,240 prd (~$20.7k/yr annualised). See Design Doc §2.4.

---

## Security (6 layers)

1. **Entra single-tenant + Conditional Access** — MFA required, legacy auth blocked, named locations enforced.
2. **Dex issuer validation** against Entra OIDC; audience + issuer pinned in Helm values.
3. **Argo RBAC** — `argo-admins` / `argo-users` mapped from Entra groups; SSO enforced on Argo Server and Argo CD.
4. **Cloudflare WAF** — managed OWASP, Bot Fight Mode, 100 req/min/IP rate limit.
5. **ALB Security Group** — Cloudflare IP ranges only; EKS nodes in private subnets.
6. **Webhook gateway** — IP allow-list, Entra JWT, payload ≤ 256 KB, request signing with shared secret.

**Encryption at rest:** 3 CMKs per env — `workflow-rds-{env}`, `workflow-artifacts-pii-{env}`, `workflow-logs-{env}` (logs CMK is also used by the archive bucket). All S3 buckets deny non-TLS uploads.

### Secrets pipeline
![Platform Architecture](docs/diagrams/secrets.png)

**Image supply chain:** ECR scan on push · Trivy in CI · cosign signature verified by Kyverno at admission · Pod Security Standards `restricted` profile enforced cluster-wide.

---

## Observability

| | |
|---|---|
| Monitors (7) | controller down · failure rate · EventBus quorum · RDS storage · Redis evictions · ALB 5xx · error-budget burn |
| SLIs (4) | workflow success ≥ 99.5% (7-day) · webhook p95 ≤ 500 ms · trigger→start p95 ≤ 10 s · event delivery lag ≤ 100 |
| Burn-rate alerts | 1 h ≥ 14.4× · 6 h ≥ 14.4× · 24 h ≥ 6× · 3 d ≥ 6× |
| Logging | `env` · `workflow` · `template` · `correlation_id` tags; PII redaction; < 5 GB/day target |
| Metrics scrape | Datadog Cluster Agent + autodiscovery on `:9090/metrics` |

Webhook gateway HTTP status contract: 202 accepted · 401 missing/malformed token · 403 missing `WorkflowTrigger` role · 502 Redis XADD failed (caller retries).

---

## Disaster recovery

| Target | Value |
|---|---|
| RTO (single-region) | < 15 min |
| RPO (RDS PITR) | < 5 min |
| Cross-region RTO (prd, eu-west-1) | 2–4 h |
| Cross-region RPO (prd, S3 CRR) | < 1 h |

Drill cadence: quarterly RDS PITR (stg) + Redis failover (prd) · monthly controller chaos (stg) · annual cross-region restore (prd) · weekly backup integrity (automated). Cross-region DR: S3 CRR + daily cross-region RDS snapshots + Route 53 repoint (TTL 60 s).

---

## Zero data-loss upgrade (prd)

1. Announce maintenance ≥ 24 h ahead in `#platform-updates`.
2. Drain or suspend in-flight workflows.
3. `pg_dump` pre-sync hook against the workflow-controller archive schema.
4. ArgoCD sync with `rollingUpdate.maxUnavailable=0` and `maxSurge=1`.
5. Controller DB migration runs on startup; verify in logs.
6. Smoke test from the Argo Server UI: trigger a known-good template, confirm success.
7. Re-enable submissions; close the maintenance notice.

**Rollback:** `git revert` PR → manual ArgoCD sync → restore from `pg_dump` if needed.

---

## Retry strategy

| Workflow | Limit | Backoff | Notify |
|---|---|---|---|
| Partner API sync | 5 | 30 s ×2, max 10 m | `#alerts-infra` |
| Data pipeline | 5 | 10 s ×2, max 5 m | `#data-team` |
| Slack notification | 3 | 5 s ×2, max 30 s | Log only |
| Scheduled report | 5 | 5 m ×2, max 30 m | `#platform` |
| Long-running / Suspend | — | 72 h timeout or signal resume | — |

**DLQ:** `bikeleasing-workflow-triggers-dlq` Redis Stream (7-day TTL), consumed by a low-priority `retry-on-call` workflow triggered manually after triage.

---

## UI surfaces

- **Workflow UI:** `https://workflows.bikeleasing.de`
- **Webhook intake:** `https://webhooks.bikeleasing.de/trigger` (Entra client-credentials, `WorkflowTrigger` app role)

---

## See also

- [`Bikeleasing-Workflow-Platform-Design-Documentation.docx`](Bikeleasing-Workflow-Platform-Design-Documentation.docx) — full design (15 sections + 2 appendices): goals, KPIs, ADR-001, sizing, security, GitOps, triggers, retries, observability, DR, day-2 ops, success criteria, verification checklist, glossary
- [`requirements-constraints-assumptions.md`](requirements-constraints-assumptions.md) — authoritative FR/NFR/SEC/OPS/C/A IDs
- [`platform-comparison.md`](platform-comparison.md) — ADR-001 basis (n8n vs Argo vs Temporal)
- [`workflow-scenarios.md`](workflow-scenarios.md) — partner sync, data pipeline, scheduled report, long-running suspend

