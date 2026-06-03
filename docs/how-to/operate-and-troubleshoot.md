# How to operate and troubleshoot

Day-2 responses for on-call engineers. Targets: [RTO &lt; 15 min](../../requirements-constraints-assumptions.md), [SLO 99.5%](../reference/observability.md).

---

## Alert → action

| Alert | First checks | Runbook |
|-------|--------------|---------|
| Controller &lt; 1 pod | `kubectl describe pod -n argo -l app=workflow-controller` | OOM? DB connection? |
| Failure rate &gt; 10% | Argo UI → failing template names | External API down? |
| EventBus &lt; 2 pods | NATS StatefulSet, PVC usage | Expand PVC or reschedule |
| Redis evictions | EventSource consumer lag | Restart EventSource pod |
| RDS storage &lt; 5 GB | Autoscale enabled? Archive purge | Expand storage |
| ALB 5xx | argo-server pods, Dex logs, ACM expiry | SSO misconfig? |

---

## Common scenarios

### Webhook returns 502

1. Check webhook-gateway logs
2. Verify Redis primary reachable, AUTH token valid
3. Test `XADD` manually from debug pod

### Kafka trigger silent

1. EventSource pod logs for MSK auth errors
2. Confirm topic name and consumer group
3. MSK ACLs allow SCRAM user

### Workflow stuck Running

1. Identify step pod: `kubectl get pods -n argo`
2. Check executor logs (S3 artifact path, API timeouts)
3. `argo terminate` or fix external dependency

### Redis stream backlog growing

1. EventSource leader elected? (`kubectl get pods -n argo-events`)
2. Sensor creating workflows? Check Sensor logs
3. Restart EventSource if consumer stuck

---

## DR quick reference

| Failure | Auto? | Manual |
|---------|-------|--------|
| RDS Multi-AZ failover | Yes (~60s) | Verify reconnect |
| Redis primary failover | Yes (~30s) | Verify EventSource |
| NATS loses quorum | Partial | Re-read Redis/MSK events |
| AZ loss | Mostly | Verify pod distribution |

Full matrix: [architecture overview § DR](../architecture/overview.md#11-disaster-recovery).

---

## Escalation

1. On-call DevOps (15 min)
2. Senior DevOps Lead (30 min)
3. PagerDuty for CRITICAL
4. Blameless postmortem within 48h
