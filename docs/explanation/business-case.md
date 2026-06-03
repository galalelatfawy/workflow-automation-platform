# Business case

Understanding why Bikeleasing is building an internal workflow automation platform and how success is measured.

> **Canonical source:** Full requirement IDs and tables live in [`requirements-constraints-assumptions.md`](../../requirements-constraints-assumptions.md).

---

## Problem statement

Engineering and operations teams run recurring work manually or through legacy Dynamics CRM workflows: pipeline triggers, partner sync retries, scheduled reports, and Slack notifications. There is no shared, observable, GitOps-managed automation layer on the existing EKS estate.

The platform must:

- Run on **existing EKS** with **PostgreSQL**, **Redis**, and **Datadog**
- Support **Kafka (MSK)**, **REST/webhooks**, and **manual** triggers
- Protect **PII** under **GDPR** and **ISO 27001**
- Replace manual/Dynamics processes (**greenfield** — no migration of old automation)

**Confirmed scale:** &lt; 100 executions/day, ~10–15 parallel, peak traffic **08:00–17:00** CET.

---

## Business value

| Theme | Value |
|-------|--------|
| **Operational efficiency** | Automates pipeline triggers, sync retries, reports, and Slack alerts currently manual or in Dynamics CRM |
| **Reliability & repeatability** | Standard retry/backoff (5× exponential), audit trail, less tribal knowledge |
| **Faster detection** | Standardized failure notifications to Slack |
| **Platform leverage** | Reuses EKS, MSK, Terraform, GitOps, Datadog — no new silo |
| **Risk reduction** | SSO-only UI, private data plane, KMS for PII, monitoring for compliance |
| **Organizational relief** | Reduces Head of Engineering as default infra escalation |
| **Optionality** | Foundation for self-service templates, branching, or alternate engines later |

---

## Goals

### Program / DevOps function

| ID | Goal |
|----|------|
| G-01 | **Own** the platform end-to-end: design, build, operate, team delivery |
| G-02 | **Establish** reproducible GitOps across dev, stg, prd |
| G-03 | **Operationalize** on EKS: upgrades, backups, restores, monitoring, incidents |
| G-04 | **Meet compliance** for PII workflows (GDPR, ISO 27001) |
| G-05 | **Shift** from reactive Slack/tickets to a **roadmap** with quarterly milestones |

### Technical project

| ID | Goal |
|----|------|
| G-06 | Deploy control plane + executors integrated with MSK, RDS, Redis, S3 |
| G-07 | Expose Entra-protected UI and all trigger types |
| G-08 | Encryption, network isolation, secrets as first-class design |
| G-09 | Datadog aligned to business-hour traffic patterns |
| G-10 | Prove **dev → stg → prd** promotion and **upgrade without data loss** |

---

## Objectives & KPIs

### Phase 1 (0–3 months)

| ID | Objective | Success signal |
|----|-----------|----------------|
| O-01 | Live in dev → stg → prd | Deploy from Git only |
| O-02 | Core triggers | MSK + webhook/Redis + cron/manual each proven |
| O-03 | Reference workflows | 3–5 templates in production use |
| O-04 | SSO enforced | Entra only; no local passwords |
| O-05 | Observability | Dashboard + alerts operational |
| O-06 | Backup validated | RDS restore test in stg |
| O-07 | Security review | Private data stores, IRSA, KMS, no secrets in Git |

### Phase 2 (3–6 months)

| ID | Objective | Success signal |
|----|-----------|----------------|
| O-08 | Upgrade without data loss | stg → prd upgrade + rollback tested |
| O-09 | Runbooks & on-call | Linked from Datadog monitors |
| O-10 | Engineer growth | Internal DevOps owns one module |
| O-11 | Roadmap v1 | ISO 27001 items tracked |
| O-12 | Visibility | Monthly execution/failure/MTTR metrics |

### KPIs

| KPI | Target |
|-----|--------|
| Daily executions | &lt; 100 (monitor growth) |
| Concurrent workflows | ~10–15 (design ~2× headroom) |
| Failure rate (after retries) | &lt; 5% |
| P1 platform MTTR | &lt; 4 h (business hours) |
| Weekly workflow success SLO | 99.5% |
| RDS RPO (prd PITR) | ≤ 5 minutes |
| Platform RTO (single-region) | &lt; 15 minutes |

---

## Constraints summary

Design must respect hard limits documented in [requirements §2](../../requirements-constraints-assumptions.md#2-constraints), including:

- EKS + PostgreSQL + Redis + Terraform + Argo CD + Helm + Datadog + Entra SSO
- dev / stg / prd (no per-team namespaces)
- Sequential PoC workflows only
- GDPR + ISO 27001; CMK for PII S3 and SSE-KMS for logs
- ISO 27001 audit within ~6 months

---

## Assumptions summary

Key design assumptions (full list: [requirements §3](../../requirements-constraints-assumptions.md#3-assumptions)):

- **Argo Workflows + Argo Events**; Redis Streams for webhooks; MSK for Kafka
- DevOps owns templates; users trigger via UI/API
- Separate AWS accounts per env; dedicated RDS + Redis per env
- Webhook Gateway with Entra JWT for external HTTP triggers
- RTO &lt; 15 min single-region; cross-region DR 2–4 h for prd
