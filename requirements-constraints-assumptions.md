# Workflow Automation Platform
## Requirements, Constraints, Assumptions & Business Case

| | |
|---|---|
| **Project** | Internal workflow automation platform on EKS |
| **Client context** | Bikeleasing — Senior DevOps/SRE Lead case study |
| **Sources** | `BLS_CaseStudy_Senior_DevOps_SRE_Lead_2026-05_v1.md`, interviewer guidance (2026-05), `plan2.md` |
| **Related docs** | `RFP-Response-Workflow-Automation-Platform.md`, `assumptions-and-questions.md` |

---

## 1. Requirements

### 1.1 Functional requirements

| ID | Requirement | Source |
|----|-------------|--------|
| FR-01 | Run a workflow automation platform on **existing EKS** for developers and operations staff | Case study §3 |
| FR-02 | Automate recurring tasks: data pipeline triggers, notification workflows, sync retries, scheduled reports, etc. | Case study §3 |
| FR-03 | **PostgreSQL** as primary data store | Case study §3 |
| FR-04 | **Redis** for queueing and caching | Case study §3 |
| FR-05 | **Persistent storage** for execution data that survives pod restarts | Case study §3 |
| FR-06 | **Web UI** reachable by internal employees (e.g. `workflows.bikeleasing.de`) | Case study §3 |
| FR-07 | **Triggers:** MSK/Kafka topics, REST API calls, and webhooks; manual and automated | Interviewer |
| FR-08 | **PoC workflows:** sequential only — no conditional branching or parallel fan-out | Interviewer |
| FR-09 | **Retry policy:** exponential backoff, up to **5** retries | Interviewer |
| FR-10 | **Notifications:** Slack | Interviewer |
| FR-11 | Human-in-the-loop (approval steps) exists in the business but is **out of PoC scope** | Interviewer |
| FR-12 | **Greenfield:** replace manual processes and classic Dynamics CRM workflows; **no migration** of existing automation | Interviewer |

### 1.2 Non-functional requirements

| ID | Requirement | Source |
|----|-------------|--------|
| NFR-01 | **Scale:** &lt; 100 workflow executions/day; ~**10–15** parallel at steady state; mix of memory-intensive and lightweight jobs | Interviewer |
| NFR-02 | **Traffic pattern:** peak **08:00–17:00**; low evenings/nights except maintenance jobs, nightly builds, test data generation | Interviewer |
| NFR-03 | **Execution duration:** minutes (simple) up to **~30 minutes** (heavy); multi-day/weeks possible for long-running processes (e.g. suspend/resume or future engine) | Interviewer |
| NFR-04 | **Environments:** **dev, stg, prd** with environment-specific configuration; **no** per-team namespace separation | Interviewer + case study |
| NFR-05 | Treat as **production-grade** multi-team platform on shared EKS | Case study §3 |
| NFR-06 | **Upgrade** platform version **without data loss** | Case study §3 |

### 1.3 Security & compliance requirements

| ID | Requirement | Source |
|----|-------------|--------|
| SEC-01 | UI **publicly reachable** but **no local passwords** — **SSO via Microsoft Entra ID** | Case study §3 |
| SEC-02 | RDS and Redis via **private networking only** (no public endpoints) | Case study §3 |
| SEC-03 | **Secrets** managed properly (not in Git or plain ConfigMaps) | Case study §3 |
| SEC-04 | Workflows may contain **PII** — **GDPR** and **ISO 27001** apply | Interviewer |
| SEC-05 | **PII on S3:** customer-managed **KMS (CMK)**; **SSE-KMS** for operational/technical logs | Interviewer |

### 1.4 Operational requirements

| ID | Requirement | Source |
|----|-------------|--------|
| OPS-01 | **Fully reproducible** deploy: **Terraform (IaC)** + **GitOps (Argo CD + Helm)** | Case study §3 |
| OPS-02 | **Monitoring and alerting** in **Datadog** | Case study §3 |
| OPS-03 | Design emphasis on **deployment strategy, DR, encryption, observability, EKS day-2 operations** | Interviewer |
| OPS-04 | Integrate with surrounding **AWS** landscape (MSK, RDS, ElastiCache, S3, EKS) | Case study §2–3 |

### 1.5 Process & presentation requirements (meta)

| ID | Requirement | Source |
|----|-------------|--------|
| META-01 | State **assumptions explicitly** where information is incomplete | Case study §1 + interviewer |
| META-02 | Emphasize **reasoning (why)**, not production-perfect code volume | Case study §1, §6 |

---

## 2. Constraints

### 2.1 Hard constraints (given — design must comply)

| ID | Constraint |
|----|------------|
| C-01 | Must run on **existing EKS** (not greenfield compute outside the cluster for PoC) |
| C-02 | Must use **PostgreSQL** and **Redis** |
| C-03 | Must use **Terraform**, **Argo CD**, and **Helm** for deploy and promotion |
| C-04 | Must use **Datadog** for observability |
| C-05 | Must use **Entra ID SSO** for the UI; restrict access to Bikeleasing employees |
| C-06 | Database and cache **private only**; secrets not ad-hoc in manifests |
| C-07 | **Three environments:** dev, stg, prd (no per-team namespace model) |
| C-08 | **PoC workflow model:** linear/sequential only (no branching/fan-out) |
| C-09 | **No legacy workflow migration** — greenfield replacement of manual/Dynamics processes |
| C-10 | **Compliance frame:** GDPR + ISO 27001; KMS patterns for PII and logs as specified |
| C-11 | **Low scale** (&lt; 100 runs/day, ~10–15 concurrent) — avoid hyperscale over-engineering |
| C-12 | **Organizational:** small DevOps team; Head of Engineering currently escalates all infra issues |
| C-13 | **Case study:** no access to real AWS account — design and documented assumptions only |

### 2.2 Infrastructure & organizational context (existing landscape)

| ID | Constraint |
|----|------------|
| C-14 | **AWS-primary:** EKS, MSK (IAM + SCRAM), RDS, ElastiCache, S3 |
| C-15 | **Terraform** state in S3; **GitHub Actions** for CI |
| C-16 | **Cloudflare** DNS/WAF; **Entra ID** for internal tools SSO |
| C-17 | **Secrets:** Doppler + AWS Secrets Manager (partially adopted) |
| C-18 | ~**40 engineers**, 6+ product teams; **reactive** intake (Slack/tickets, no formal roadmap) |
| C-19 | **ISO 27001 audit** targeted within ~**6 months** — security/compliance is time-bound |

### 2.3 Scope & load constraints (PoC)

| ID | Constraint |
|----|------------|
| C-20 | Cost and complexity must match **small-batch** internal automation |
| C-21 | Peak load driven by **business hours**, not 24/7 factory throughput |
| C-22 | **Approval / HITL** workflows excluded from PoC design depth |
| C-23 | **Notifications** limited to **Slack** (no Teams/PagerDuty as primary channel in scope) |

---

## 3. Assumptions

*If any assumption is wrong, update the design in `plan2.md` and `assumptions-and-questions.md`.*

### 3.1 Platform & architecture

| ID | Assumption |
|----|------------|
| A-01 | **Platform:** Argo Workflows + Argo Events on EKS; Redis Streams for durable webhook/REST ingress; MSK as Kafka EventSource |
| A-02 | **Ownership:** DevOps/platform owns WorkflowTemplates; ops and dev **trigger** via UI forms/API, not author YAML |
| A-03 | **Long-running (multi-day):** PoC uses suspend/resume; Temporal-class engine is a future option, not required now |
| A-04 | **Separate AWS accounts** per environment, connected via VPC peering |
| A-05 | **Dedicated RDS PostgreSQL** and **dedicated ElastiCache Redis** per environment |
| A-06 | **S3** for workflow artifacts (PII) and operational logs (separate buckets and CMKs) |
| A-07 | **Ingress:** AWS ALB Ingress Controller; **Cloudflare** proxy (TLS at edge; origin restricted to Cloudflare IPs) |
| A-08 | **StorageClass `gp3`** for in-cluster PVCs (e.g. NATS JetStream) |
| A-09 | **SSO:** Dex/OIDC built into Argo Server, integrated with Entra ID |
| A-10 | **Secrets chain:** Doppler → AWS Secrets Manager → External Secrets Operator → Kubernetes Secrets |
| A-11 | **GitOps:** Argo CD App-of-Apps; promote dev → stg → prd via Git (values files / PRs) |
| A-12 | **Webhooks:** external callers use Webhook Gateway (Entra JWT) → Redis `XADD`; internal EKS services may write Redis directly |

### 3.2 Scale, capacity & resilience

| ID | Assumption |
|----|------------|
| A-13 | **RDS:** Multi-AZ in **prd**; smaller single-AZ instances in dev/stg |
| A-14 | **Redis:** replication group in prd (1 primary + 1 replica); **not** cluster mode (RedisStream needs master) |
| A-15 | Optional **dedicated node group** or taints for memory-heavy workflow executors |
| A-16 | **DR:** single-region RTO &lt; 15 min acceptable; cross-region DR documented for prd (RTO 2–4 h) |
| A-17 | **MSK** already exists; platform consumes topics, does not provision MSK in this project |

### 3.3 Security & compliance

| ID | Assumption |
|----|------------|
| A-18 | **NetworkPolicies:** default-deny with explicit egress to RDS, Redis, MSK, S3, Slack, DNS |
| A-19 | **IRSA** for S3 and AWS API access from workflow-controller |
| A-20 | **Encryption:** TLS in transit; encryption at rest on RDS, Redis, S3 |
| A-21 | **PII retention** on S3 artifacts: **365 days** (confirm with Legal) |
| A-22 | **Datadog:** log scrubbing/masking where workflows could log PII |

### 3.4 Operations & team

| ID | Assumption |
|----|------------|
| A-23 | **On-call** for the workflow platform after go-live (platform/DevOps rotation) |
| A-24 | **SLO:** 99.5% workflow execution success rate (weekly) is acceptable for PoC |
| A-25 | **Prerequisites installed:** ESO, aws-load-balancer-controller, Datadog agent, EKS OIDC for IRSA |
| A-26 | **Primary AWS region:** eu-central-1 |
| A-27 | Contractors support build; **knowledge transfer** to internal DevOps engineer is explicit |

### 3.5 Out of scope (PoC)

| ID | Assumption |
|----|------------|
| A-28 | Shared **`argo`** / **`argo-events`** namespaces per env (no per-team isolation) |
| A-29 | No conditional branching, parallel fan-out, or approval gates in PoC templates |
| A-30 | Dynamics CRM workflows turned off when replaced — **no automated import** |
| A-31 | **n8n** remains a valid pivot if non-DevOps users must build workflows visually; RDS/Redis/S3 stay |

---

## 4. Business value

| Theme | Value to Bikeleasing |
|-------|----------------------|
| **Operational efficiency** | Automates pipeline triggers, sync retries, scheduled reports, and Slack alerts that are manual or embedded in Dynamics CRM today |
| **Reliability & repeatability** | Same workflow, same retry/backoff policy, same audit trail — fewer human errors and less tribal knowledge |
| **Faster detection & communication** | Standardized notification and retry flows reduce time to surface and escalate operational issues |
| **Platform leverage** | Reuses EKS, MSK, Terraform, GitOps, and Datadog instead of one-off scripts or disconnected SaaS |
| **Risk reduction** | SSO-only access, private data planes, KMS for PII, and monitoring support GDPR and ISO 27001 expectations |
| **Organizational relief** | Reduces Head of Engineering as default infra escalation; gives product teams a dependable internal platform |
| **Strategic optionality** | Greenfield base can later add self-service templates, branching, or another engine without re-plumbing data stores |

---

## 5. Goals

### 5.1 Program / DevOps function goals

| # | Goal |
|---|------|
| G-01 | **Own** the workflow platform end-to-end: design, build, operate, and team delivery |
| G-02 | **Establish** reproducible, GitOps-driven delivery across dev, stg, and prd |
| G-03 | **Operationalize** on EKS with clear day-2 playbooks: upgrades, backups, restores, monitoring, incidents |
| G-04 | **Meet compliance bar** for PII-handling workflows (GDPR, ISO 27001 controls) |
| G-05 | **Shift** DevOps from reactive Slack/tickets to a **roadmap** with quarterly, measurable outcomes |

### 5.2 Technical project goals

| # | Goal |
|---|------|
| G-06 | Deploy workflow control plane and executors on EKS integrated with MSK, RDS, Redis, and S3 |
| G-07 | Expose Entra-protected UI and trigger surfaces (Kafka, REST/webhooks, cron, manual) |
| G-08 | Implement encryption, network isolation, and secrets management as first-class design |
| G-09 | Provide Datadog dashboards and alerts aligned to business-hour traffic and confirmed scale |
| G-10 | Prove promotion path **dev → stg → prd** and upgrades **without data loss** |

---

## 6. Objectives

### 6.1 Phase 1 — PoC / initial production (0–3 months)

| ID | Objective | Success signal |
|----|-----------|----------------|
| O-01 | Platform live in **dev**, then **stg**, then **prd** | Three environments deployable from Git; no manual drift |
| O-02 | **Core triggers** working | At least one path each: MSK, REST/webhook→Redis, manual/cron |
| O-03 | **Reference workflows** in production use | 3–5 templates: pipeline trigger, sync retry, scheduled report, Slack notify |
| O-04 | **SSO enforced** | Only Entra-authenticated users; no local admin login |
| O-05 | **Observability baseline** | Datadog dashboard + alerts for failures, queue lag, RDS/Redis, pod health |
| O-06 | **Backup/restore validated** | RDS restore test in stg documented |
| O-07 | **Security review passed** | Private RDS/Redis, IRSA, KMS on PII buckets, no secrets in Git |

### 6.2 Phase 2 — Stabilize & scale the function (3–6 months)

| ID | Objective | Success signal |
|----|-----------|----------------|
| O-08 | **Upgrade without data loss** | Minor version upgrade executed stg → prd with rollback tested |
| O-09 | **Runbooks & on-call** | Runbooks for stuck workflows, Redis backlog, MSK consumer lag |
| O-10 | **Internal engineer growth** | Internal DevOps owns one component (e.g. Helm or Terraform module) with review |
| O-11 | **DevOps roadmap v1** | Quarterly plan published; ISO 27001 audit items tracked |
| O-12 | **Stakeholder visibility** | Monthly metrics: executions/day, failure rate, platform MTTR |

### 6.3 KPIs (aligned to interviewer scale)

| KPI | Target (assumption) |
|-----|---------------------|
| Daily executions | &lt; 100 (monitor for growth) |
| Steady concurrent workflows | ~10–15 (design for ~2× headroom) |
| Workflow failure rate (after retries) | &lt; 5% (tune per workflow class) |
| P1 platform incident MTTR | &lt; 4 hours (business hours) |
| Weekly workflow success SLO | 99.5% |
| RDS RPO (prd, PITR) | ≤ 5 minutes |
| Platform RTO (single-region) | &lt; 15 minutes |

---

## 7. Quick reference — confirmed vs assumed

| Topic | **Confirmed** (interviewer / case study) | **Assumed** (document in design) |
|-------|------------------------------------------|----------------------------------|
| Scale | &lt; 100/day, 10–15 parallel | 2× capacity headroom |
| Triggers | Kafka, REST, webhooks, manual | Webhook Gateway + Redis Streams |
| Branching | None in PoC | — |
| Retries | Exponential, max 5 | Per-template backoff caps |
| Notifications | Slack | HTTP template to Slack API |
| PII | GDPR, ISO; CMK on PII S3 | 365-day retention |
| Environments | dev, stg, prd | Separate AWS accounts |
| Migration | Greenfield | Argo as platform; n8n as future option |
| Platform | EKS + PG + Redis + IaC + Datadog | Argo Workflows + Events |

---

*Last updated: May 2026*
