# Kubernetes platform reference

EKS deployment layout for Argo Workflows, Argo Events, and workflow CRDs.

**Charts:** [`charts/`](../../charts/)  
**GitOps:** [`gitops/apps/`](../../gitops/apps/)  
**CRDs:** [`workflow-definitions/`](../../workflow-definitions/)

---

## Namespaces

| Namespace | Workloads |
|-----------|-----------|
| `argo` | workflow-controller, argo-server, executor pods |
| `argo-events` | EventSources, Sensors, EventBus (NATS), webhook-gateway |
| `argocd` | Argo CD Applications (metadata only) |

No per-team namespaces in PoC ([C-07](../../requirements-constraints-assumptions.md)).

---

## Argo CD applications (per environment)

| Application | Path | Sync (prd) |
|-------------|------|------------|
| `argo-workflows-{env}` | `charts/argo-workflows` | **Manual** |
| `argo-events-{env}` | `charts/argo-events` | **Manual** |
| `workflow-templates-{env}` | `workflow-definitions/` | Auto |

**Sync options:** `CreateNamespace=true`, `ServerSideApply=true`

---

## Workload types

| Component | Kind | Replicas (prd) | Notes |
|-----------|------|----------------|-------|
| workflow-controller | Deployment | 1+ (PDB minAvailable 1) | Stateless |
| argo-server | Deployment | 1+ | Dex + UI :2746 |
| EventBus NATS | StatefulSet | 3 | gp3 PVC 5 GiB each |
| EventSource pods | Deployment | 1 active (leader) | Redis: master only |
| Sensor pods | Deployment | 1+ | Creates Workflow CRDs |
| webhook-gateway | Deployment | 2 | HTTP → Redis XADD |
| Executor pods | Pod (job) | Ephemeral | Per workflow step |

---

## Ingress (AWS Load Balancer Controller)

| Host | Backend | Purpose |
|------|---------|---------|
| `workflows.bikeleasing.de` | argo-server:2746 | UI + Dex SSO |
| `webhooks.bikeleasing.de` | webhook-gateway:8080 | External triggers |

**Annotations (typical):** `scheme: internet-facing`, `target-type: ip`, ACM cert ARN, Cloudflare whitelist SG, TLS 1.3 policy.

---

## Persistent storage

| Data | Location | PVC? |
|------|----------|------|
| Workflow CRDs | etcd | No |
| Archive | RDS | No |
| Artifacts | S3 | No |
| EventBus journal | NATS PVC | **Yes** (gp3) |

---

## NetworkPolicy summary

**`argo` namespace:** deny all; allow ALB→server, controller→executors, executors→RDS:5432, S3:443, Slack:443, DNS.

**`argo-events` namespace:** deny all; allow EventSources→Redis:6379, MSK:9096, NATS:4222, sensors→K8s API, gateway→Redis.

Requires CNI with NetworkPolicy support ([A-25](../../requirements-constraints-assumptions.md)).

---

## IRSA

ServiceAccount `workflow-controller` annotated with IAM role for S3 + KMS. Trust: EKS OIDC provider + namespace/SA name.

---

## External Secrets

| Secret (K8s) | ASM path (example) |
|--------------|-------------------|
| `POSTGRES_PASSWORD` | `workflow-platform/prd/rds` |
| `REDIS_AUTH_TOKEN` | `workflow-platform/prd/redis` |
| `DEX_CLIENT_SECRET` | `workflow-platform/prd/entra-id` |
| `SLACK_BOT_TOKEN` | `workflow-platform/prd/slack` |
| `MSK_SCRAM_*` | `workflow-platform/prd/msk` |

Refresh interval: 1h (default).
