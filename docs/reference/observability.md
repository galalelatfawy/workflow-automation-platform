# Observability reference

Datadog configuration for the workflow platform ([OPS-02](../../requirements-constraints-assumptions.md)).

**Monitor definitions:** [`datadog/monitors/workflow-platform.json`](../../datadog/monitors/workflow-platform.json)

---

## Metrics sources

| Source | Collection |
|--------|------------|
| Argo Workflows | Prometheus `:9090/metrics` via Agent autodiscovery |
| EKS pods | Datadog Agent DaemonSet |
| RDS / Redis | AWS integration (CloudWatch → Datadog) |
| ALB | AWS integration |

**Key Argo metrics:** `argo_workflows_count`, `workflow_controller_queue_depth_gauge`

---

## Monitors

| Monitor | Condition | Severity | Notify |
|---------|-----------|----------|--------|
| Controller down | pods &lt; 1, 3 min | CRITICAL | PagerDuty |
| Server down | pods &lt; 1, 3 min | CRITICAL | PagerDuty |
| Workflow failure rate | &gt; 10% / 15 min | WARNING | Slack |
| EventBus quorum | pods &lt; 2, 5 min | CRITICAL | PagerDuty |
| Queue depth | &gt; 50, 10 min | WARNING | Slack |
| RDS CPU | &gt; 80%, 5 min | WARNING | Slack |
| RDS free storage | &lt; 5 GB | CRITICAL | PagerDuty |
| Redis evictions | &gt; 0 | WARNING | Slack |
| Redis memory | &lt; 200 MB free | WARNING | Slack |
| ALB 5xx | &gt; 5/min | CRITICAL | PagerDuty |

---

## SLO

| Field | Value |
|-------|--------|
| Target | **99.5%** weekly workflow success rate |
| SLI | `Succeeded / (Succeeded + Failed + Error)` from `argo_workflows_count` |
| Error budget | ~3.5 h/week |

Aligned with [A-24](../../requirements-constraints-assumptions.md).

---

## Dashboard layout

1. Service status (controller, server, EventBus pods)
2. Workflow layer (submissions/min, phases, P95 duration, queue depth)
3. RDS panel (CPU, connections, storage, IOPS)
4. Redis panel (CPU, memory, evictions, connections)
5. ALB (request rate, 4xx/5xx, latency)
6. Error log stream (controller, level:error)

---

## Escalation

1. Slack → on-call DevOps (15 min SLA)
2. Unresolved 30 min → Senior DevOps Lead
3. CRITICAL → PagerDuty
4. Postmortem within 48h for CRITICAL

See [operate and troubleshoot](../how-to/operate-and-troubleshoot.md).
