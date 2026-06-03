# Platform Comparison: n8n vs Argo Workflows + Events vs Temporal vs Airflow
## For Bikeleasing Workflow Automation Requirements

---

## TL;DR

All four tools are **workflow engines**. The comparison is about **architecture fit, operational model, and team accessibility** — not category mismatch.

| Tool | Category | Purpose |
|---|---|---|
| **n8n** | Workflow automation engine (low-code) | Automates tasks, connects APIs, runs scheduled/event-driven logic |
| **Argo Workflows + Events** | Kubernetes-native workflow orchestration | Container-native workflows triggered by cluster/external events |
| **Temporal** | Durable execution engine (code-first) | Reliable workflow orchestration with automatic retries, state persistence |
| **Apache Airflow** | Workflow orchestration (code-first) | DAG-based data pipeline scheduling and monitoring |

The actual question this comparison should answer: **which tool(s) should be chosen, and why?**

---

## Requirements Recap

From the case study — the platform must:

1. Run on **existing EKS cluster** (self-hosted)
2. Use **PostgreSQL** as primary data store
3. Use **Redis** for queueing and caching — **hard requirement**
4. Have **persistent storage** (PVC) that survives pod restarts
5. Expose a **web UI** accessible to internal employees
6. Handle: **data pipeline triggers**, **notification workflows**, **sync retries**, **scheduled reports**
7. Used by **both developers and ops staff** (non-technical users need access)
8. Protected via **SSO through Microsoft Entra ID**
9. Fully reproducible via **Terraform + ArgoCD + Helm**
10. Monitoring and alerting in **Datadog**

---

## Detailed Comparison

### Requirement 1: Runs on EKS (self-hosted)

| | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **Self-hosted on EKS** | ✅ Yes | ✅ Yes | ✅ Yes | ✅ Yes |
| **Helm chart** | ✅ Community chart (8gears, production-ready) | ✅ Official charts (argo-workflows + argo-events) | ✅ Official chart | ✅ Official chart (Airflow Helm) |
| **Production Kubernetes docs** | ✅ Yes | ✅ Yes | ✅ Yes | ✅ Yes |

All four tools can run on EKS.

---

### Requirement 2–3: PostgreSQL + Redis

| | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **PostgreSQL** | ✅ **Required** for multi-user production | ✅ Optional (workflow archive only) | ✅ **Required** (or MySQL/Cassandra) | ✅ Supported (also MySQL, SQLite) |
| **Redis** | ✅ **Required** for queue mode (BullMQ) | ⚠️ **Custom: Redis in front of EventSource** | ❌ Not used (internal task queue) | ✅ **Required** for Celery executor |
| **Redis purpose** | Job queue (BullMQ) — core to worker architecture | Event buffer/queue → Argo Events EventSource → Sensor trigger | N/A | Celery message broker for distributed workers |

**Redis architecture for Argo Workflows + Events:**

By default, Argo Events uses NATS JetStream as its EventBus. To satisfy the hard Redis requirement, Redis is placed in front of Argo Events as an event buffer/queue:

```
External Events ──► Redis (pub/sub or streams) ──► Argo Events EventSource ──► Sensor ──► Argo Workflow
```

External triggers (webhooks, Kafka messages, cron schedules) publish to Redis first. Argo Events EventSource consumes from Redis and fires Sensors that trigger Argo Workflows. This satisfies the Redis requirement while keeping the Argo-native workflow execution model.

n8n is the only tool where Redis is **architecturally native** (BullMQ). Argo requires custom configuration. Temporal does not use Redis at all.

---

### Requirement 6: Workflow automation capabilities

| Use case | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **Data pipeline triggers** | ✅ Native (webhook, polling, cron, Kafka node) | ✅ Argo Events EventSource (Kafka/MSK, webhook, S3, cron via Redis buffer) | ✅ Native (schedules, signals, queries) | ✅ Native (cron, event-driven via sensors) |
| **Notification workflows** | ✅ Native (Slack, Teams, Email, PagerDuty, 400+ integrations) | ⚠️ HTTP template or container step (DevOps writes integration code) | ⚠️ Code-based (build notification activities) | ⚠️ Code-based (Python operators, no built-in connectors) |
| **Sync retries** | ✅ Native (built-in retry nodes, error handling) | ✅ `retryStrategy` on steps — backoff, limit, retryOn condition | ✅ **Best-in-class** (automatic retries with exponential backoff, durable state) | ✅ Native (retry policy per task, configurable backoff) |
| **Scheduled reports** | ✅ Native (cron trigger → any downstream action) | ✅ Argo Events cron EventSource → Argo Workflow | ✅ Native (schedules API) | ✅ **Best-in-class** (cron scheduling is core strength) |

**Argo notification workflow detail** — how DevOps implements Slack alerts:
```yaml
- name: notify-slack
  http:
    url: https://slack.com/api/chat.postMessage
    method: POST
    headers:
      - name: Authorization
        valueFrom:
          secretKeyRef:
            name: workflow-platform-secrets
            key: SLACK_BOT_TOKEN
    body: '{"channel": "#alerts", "text": "Workflow completed"}'
    successCondition: response.statusCode == 200
```
This requires `ARGO_AGENT=true` on the workflow-controller. It works but has no pre-built Slack node — every integration requires YAML configuration.

---

### Requirement 7: Accessible to both developers and ops staff

| | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **Visual no-code builder** | ✅ Yes — drag-and-drop node editor | ⚠️ Argo Server UI — form-based trigger for pre-built templates | ❌ No — code-first SDKs | ❌ No — Python DAG definitions |
| **Ops staff can build workflows** | ✅ Yes — no coding required | ❌ No — WorkflowTemplates are YAML, owned by DevOps | ❌ No — requires programming | ❌ No — requires Python knowledge |
| **Ops staff can trigger workflows** | ✅ Yes — via UI | ✅ Yes — select template, fill form parameters, submit | ❌ No | ❌ No |
| **Developer-friendly** | ✅ Yes — code nodes (JS/Python) | ✅ Yes — full K8s CRD model, GitOps-native | ✅ Yes — full programmatic control | ✅ Yes — Python-first, extensible |

**Key distinction for Argo Workflows + Events:**
- DevOps owns all WorkflowTemplates (YAML in git → ArgoCD sync)
- Ops staff use the Argo Server web UI to **trigger** workflows via form inputs (dropdowns from `enum` constraints, text fields, checkboxes)
- Ops staff **cannot build or modify** workflow logic — that requires YAML and GitOps workflow
- This is a "DevOps-owned, ops-triggered" model — not self-service workflow creation

**n8n is the only tool where ops staff can both build and trigger workflows without writing code.**

---

### Requirement 8: SSO via Microsoft Entra ID

| | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **Native OIDC/SAML support** | ⚠️ **Enterprise license only** | ✅ **Free — Dex built into argo-server** | ✅ Yes (open source) | ✅ Yes (via Flask-AppBuilder or oauth2-proxy) |
| **Entra ID (Azure AD) support** | ✅ Yes (enterprise) | ✅ Yes — Dex OIDC connector | ✅ Yes (OIDC) | ✅ Yes (OIDC provider) |
| **Group-based RBAC** | oauth2-proxy `--allowed-group` only | ✅ RBAC policies per WorkflowTemplate per group | ✅ RBAC via namespaces | ✅ FAB role-based access |
| **Workaround for community edition** | ✅ **oauth2-proxy** in front of n8n | N/A (native) | N/A (native) | ✅ oauth2-proxy or FAB OIDC config |

**Argo Workflows' SSO is the strongest:** Dex is embedded in the argo-server container — no extra deployment, fine-grained RBAC to individual templates, officially documented and supported.

**n8n requires oauth2-proxy** as an infrastructure-layer authentication proxy. This is a standard Kubernetes pattern and is more secure than application-layer SSO (n8n never sees unauthenticated traffic), but it is an additional component to operate.

---

### Licensing and Cost

| | n8n | Argo Workflows + Events | Temporal | Airflow |
|---|---|---|---|---|
| **License** | Sustainable Use License (source-available) | Apache 2.0 (CNCF, fully open source) | MIT (fully open source) | Apache 2.0 (fully open source) |
| **Free tier** | ✅ Community edition (self-hosted, free) | ✅ Fully free, no enterprise tier | ✅ Self-hosted, fully free | ✅ Self-hosted, fully free |
| **Queue mode (worker scaling)** | ✅ Available in community | ✅ Native (horizontal pod scaling) | ✅ Native (horizontal worker scaling) | ✅ Native (Celery/Kubernetes executors) |
| **SSO** | ⚠️ **Enterprise license required** | ✅ Free (Dex) | ✅ Free (open source) | ✅ Free (open source) |
| **Enterprise pricing** | ~$667–$1200/month (self-hosted, Business plan) | N/A (fully open source) | Temporal Cloud (pay-per-use) | Astronomer (~$300+/month) |

**License risk note:** n8n uses the Sustainable Use License (source-available, not OSI open source). It is free to self-host internally but restricts commercial redistribution. For internal use at Bikeleasing this is not a concern. Argo, Temporal, and Airflow are all Apache 2.0 or MIT — fully open source with no restrictions.

---

### n8n Limitations (honest assessment)

| Limitation | Impact | Mitigation |
|---|---|---|
| **Single-process execution model** | Each workflow runs in the main process; CPU-heavy workflows can block others | Queue mode distributes across workers; offload heavy tasks to external services |
| **No native Git version control for workflows** | Workflow changes are not tracked in source control by default | n8n has a Git sync feature (community); alternatively, export workflows as JSON and commit to repo |
| **Debugging complex workflows at scale** | Visual editor becomes unwieldy with 50+ node workflows | Break workflows into sub-workflows; use n8n's execution logs and error triggers |
| **No built-in multi-tenant isolation** | All users share the same workspace and credentials | Use RBAC (enterprise) or deploy separate n8n instances per team |
| **Source-available license** | Not OSI open source; restricts commercial redistribution | Not a concern for internal use; acceptable for Bikeleasing's use case |
| **Community support only** | No SLA, no dedicated support channel | Active community forum; Datadog monitoring provides observability |

---

### Argo Workflows + Events Limitations (honest assessment)

| Limitation | Impact | Mitigation |
|---|---|---|
| **No visual workflow builder** | Workflow logic = YAML | DevOps owns templates; ops trigger via form UI |
| **No pre-built integrations** | Every external API = HTTP template or container step | Build a library of reusable WorkflowTemplates; document patterns |
| **Redis is not native** | Default EventBus is NATS JetStream | Redis in front of EventSource as event buffer/queue |
| **More components to operate** | workflow-controller + argo-server + event-bus + sensor + EventSource | All are lightweight; single Helm chart per component |
| **Learning curve for YAML** | WorkflowTemplates use Argo-specific DSL | Document patterns; provide template library; use Argo's form UI for parameterization |
| **Debugging = pod logs** | No visual execution tree | Argo Server UI shows step status, logs, and artifacts; Datadog integration for metrics |

---

### Summary Scorecard

| Requirement | n8n (community + oauth2-proxy) | Argo Workflows + Events + Redis | Temporal | Airflow |
|---|---|---|---|---|
| Runs on EKS | ✅ | ✅ | ✅ | ✅ |
| PostgreSQL backend | ✅ | ✅ (optional, archive only) | ✅ | ✅ |
| Redis for queueing | ✅ **native** | ✅ **custom config** | ❌ | ✅ |
| PVC / persistent storage | ✅ | ✅ (EventBus NATS) | ✅ | ✅ |
| Web UI for internal users | ✅ | ✅ (Argo Server) | ⚠️ (admin UI) | ✅ |
| Data pipeline triggers | ✅ | ✅ | ✅ | ✅ |
| Notification workflows | ✅ **pre-built** | ⚠️ **code required** | ⚠️ **code required** | ⚠️ **code required** |
| Sync retries | ✅ | ✅ | ✅ **best-in-class** | ✅ |
| Scheduled reports | ✅ | ✅ | ✅ | ✅ **best-in-class** |
| Ops can **build** workflows | ✅ **best-in-class** | ❌ | ❌ | ❌ |
| Ops can **trigger** workflows | ✅ | ✅ | ❌ | ❌ |
| Entra ID SSO | ✅ (via oauth2-proxy) | ✅ **native (Dex)** | ✅ (native) | ✅ (native) |
| Terraform + ArgoCD + Helm | ✅ | ✅ **GitOps-native** | ✅ | ✅ |
| Datadog integration | ✅ | ✅ | ✅ | ✅ |
| **Overall fit** | ✅ **Full fit** | ✅ **Strong fit** (DevOps-owned model) | ⚠️ Code-only, ops unfriendly | ⚠️ Code-only, ops unfriendly |

---

## Final Recommendation

### Primary: **n8n (community edition) + oauth2-proxy**

**n8n** is the only tool that satisfies all stated requirements, especially the critical requirement that both developers and non-technical ops staff can **build** workflows, not just trigger them.

| Decision point | Rationale |
|---|---|
| vs Argo Workflows + Events | Argo is architecturally superior (native SSO, GitOps-native, no Redis dependency) but ops staff cannot build workflows — they can only trigger pre-built templates via form UI. If the operational model is "DevOps owns all workflow logic," Argo is the better choice. If ops staff need to build their own workflows, n8n is required. |
| vs Temporal | Temporal has superior reliability (durable execution, automatic retries) but is code-first with no visual builder. Ops staff cannot use it without developer support. |
| vs Airflow | Airflow has superior scheduling and a mature data engineering ecosystem but is Python-first with no drag-and-drop builder. Ops staff cannot build or modify workflows. |
| Community edition sufficient? | Yes. Queue mode (horizontal worker scaling) is available in community edition. |
| SSO without enterprise license? | Yes. oauth2-proxy deployed in front of n8n enforces Entra ID authentication at the infrastructure layer. |

### Alternative: **Argo Workflows + Events + Redis** (if DevOps owns all templates)

**Argo is the better choice if:**
- DevOps team owns all WorkflowTemplate YAML (no self-service workflow creation by ops)
- Native SSO via Dex is preferred over oauth2-proxy workaround
- GitOps-native workflow (CRDs synced via ArgoCD) is a priority
- Existing MSK Kafka infrastructure can be reused as Argo Events EventSource

**Argo is NOT the right choice if:**
- Ops staff need to build their own workflows without writing YAML
- Pre-built integrations (Slack, SendGrid, etc.) are valued over custom HTTP templates
- The Redis requirement is literal (n8n uses Redis natively; Argo requires custom configuration)

---

### Are Temporal or Airflow useful at all for Bikeleasing?

Yes — but for **different problems**:

- **Temporal** is the right choice if the primary concern is **workflow reliability at scale** — distributed transactions, saga patterns, long-running workflows that must survive days of outages. It is the gold standard for durable execution but requires engineering-only access.
- **Airflow** is the right choice if the primary use case is **data pipeline orchestration** — ETL jobs, data warehouse loading, ML pipeline scheduling. It is the industry standard for data engineering but not accessible to non-technical users.

**For the case study requirement specifically:** n8n is the primary answer. Argo Workflows + Events is the strong alternative if the operational model shifts to DevOps-owned templates. Temporal and Airflow are roadmap items for specific future needs.

---

## Total Cost of Ownership Estimate (Year 1)

| Component | n8n stack | Argo stack | Notes |
|---|---|---|---|
| Workflow platform | $0 (community) | $0 (open source) | |
| SSO | $0 (oauth2-proxy) | $0 (Dex built-in) | |
| PostgreSQL (RDS) | ~$50–150/month | ~$50–150/month (archive only) | |
| Redis (ElastiCache) | ~$30–100/month | ~$30–100/month (event bus) | Both require Redis for this case study |
| EKS compute (existing) | $0 (already provisioned) | $0 (already provisioned) | |
| Datadog monitoring | ~$15–23/host/month | ~$15–23/host/month | |
| **Total monthly** | **~$95–273/month** | **~$95–273/month** | Excluding existing EKS and Datadog baseline |
| **Total annual** | **~$1,140–3,276/year** | **~$1,140–3,276/year** | |

Compare to n8n Enterprise: ~$8,000–14,400/year. Both open-source approaches save 85–90%.

---

## Risk Analysis and Exit Strategy

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| n8n community edition drops a feature | Low | Medium | Pin Helm chart version; test upgrades in staging; maintain workflow exports as JSON |
| Single-process performance bottleneck | Medium (at scale) | Medium | Queue mode available in community; add workers horizontally; monitor P95 latency |
| oauth2-proxy becomes a maintenance burden | Low | Low | Mature CNCF project with wide adoption; minimal configuration once deployed |
| Redis custom config for Argo Events breaks on upgrade | Medium | Medium | Pin argo-events chart version; test EventBus config in staging; maintain NATS fallback |
| Need for durable execution (Temporal-level reliability) | Low (initially) | High | Design workflows to be idempotent; add Temporal later for critical paths |
| Need for data engineering scale (Airflow-level scheduling) | Low (initially) | Medium | n8n handles moderate scheduling well; migrate to Airflow if DAG count exceeds 200+ |
| Source-available license changes (n8n) | Low | Low | Internal use is explicitly permitted; no redistribution needed |

**Exit paths:**
- **From n8n to Argo**: Export workflow logic as Argo WorkflowTemplates (YAML); n8n webhooks can trigger Argo Workflows via API
- **From n8n to Temporal**: Export workflow logic as code in Temporal SDKs; n8n can trigger Temporal workflows via webhook
- **From n8n to Airflow**: Export workflow schedules as Airflow DAGs; n8n can call Airflow API to trigger DAGs
- **From Argo to n8n**: WorkflowTemplates map to n8n workflows; HTTP templates map to n8n nodes; more manual effort than the reverse
- **From any tool**: Workflows are exportable (n8n: JSON, Argo: YAML, Temporal: code, Airflow: Python); migration effort is proportional to workflow complexity

---

## Architecture Impact on plan.md

This comparison confirms the existing plan's direction:

- **Platform**: n8n community edition (primary) or Argo Workflows + Events (alternative if DevOps-owned model) ✅
- **SSO**: oauth2-proxy for n8n; Dex built-in for Argo ✅
- **Redis**: Required by case study — BullMQ for n8n; event buffer/queue in front of Argo Events EventSource ✅
- **PostgreSQL**: Dedicated RDS instance per environment ✅
- **Helm charts**: 8gears for n8n; official argo charts for Argo ✅
- **Monitoring**: Prometheus metrics → Datadog for both platforms ✅
- **Roadmap items**: Evaluate Temporal for critical durable-execution workflows; evaluate Airflow if data pipeline complexity grows ✅
