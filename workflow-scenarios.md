# Workflow Scenarios — Bikeleasing Workflow Automation Platform

Audience: Bikeleasing engineering team (presentation Q&A reference)
Platform: Argo Workflows + Argo Events + ElastiCache Redis on EKS

Each scenario describes a real business problem the workflow solves, the normal execution path, what happens when things go wrong, and how to trigger it manually for testing or ad-hoc use.

---

## Table of Contents

1. [Data Pipeline — Partner Sync](#1-data-pipeline--partner-sync)
2. [Sync Retry — External API Synchronization](#2-sync-retry--external-api-synchronization)
3. [Scheduled Report — Daily Business Report](#3-scheduled-report--daily-business-report)
4. [Long-Running Suspend — Human-in-the-Loop Approval](#4-long-running-suspend--human-in-the-loop-approval)
5. [Notify Slack — Cross-Platform Notification](#5-notify-slack--cross-platform-notification)

---

## 1. Data Pipeline — Partner Sync

**WorkflowTemplate:** `data-pipeline`
**Trigger:** Kafka/MSK topic `bikeleasing.workflow.triggers` or Redis Stream `bikeleasing-workflow-triggers` or Argo Server UI

### Business Context

Bikeleasing integrates with multiple partners (Dynamics CRM, SAP, manual upload endpoints) to synchronize leasing contract data. Previously this was done manually or via fragile Dynamics CRM workflows that failed silently and had no retry logic. This workflow replaces that with a repeatable, auditable, retry-aware pipeline.

**Problem it solves:** A partner uploads a batch of contract updates overnight. The sync must happen before the business day starts, results must be stored durably, and the operations team must know within minutes if anything fails.

### Trigger & Happy Path

```
08:00 CET — partner system publishes Kafka event to MSK topic
                  │
    Kafka EventSource (argo-events) reads event
                  │
    Sensor creates Workflow: data-pipeline
                  │
    Step 1: fetch-data
      → calls partner API or reads from upload endpoint
      → output artifact saved to S3 (bikeleasing-workflows-artifacts-prd)
      → memoized by partnerName+reportDate — safe to retry without double-fetching
                  │
    Step 2: transform
      → reads artifact from S3, applies business rules
      → output artifact written back to S3
                  │
    Step 3: store-results
      → writes transformed data to downstream system
      → marks sync as completed
                  │
    Exit handler: notify-slack → #data-team "Data pipeline completed: dynamics | 2026-05-31"
```

**Execution time:** ~3–15 minutes depending on batch size.

**Parameters:**

| Parameter | Values | Default |
|---|---|---|
| `partnerName` | `dynamics`, `sap`, `manual` | — (required) |
| `reportDate` | ISO date string `YYYY-MM-DD` | Today |

### Failure & Retry Behavior

**Retry policy:** 5 retries, exponential backoff 30s → 60s → 120s → 240s → 480s (max 10 min), expression-based: only retries on exit codes `429` (rate limit) and `503` (service unavailable) and `1` (generic error). Auth errors (exit code 2+) are **not** retried — retrying a bad credential triggers API lockouts.

**Memoization:** If `store-results` fails after `fetch-data` succeeded, a retry re-uses the cached fetch output. The partner API is not called again. This prevents hitting partner rate limits during retry loops.

**Scenario — partner API returns 429 (rate limited):**
```
Step 1: fetch-data attempt 1 → exit code 429
Retry 1: wait 30s → attempt 2 → exit code 429
Retry 2: wait 60s → attempt 3 → success ✓
Step 2: transform → success ✓
Step 3: store-results → success ✓
Exit handler: notify-slack → #data-team "success"
```

**Scenario — all 5 retries exhausted:**
```
Step 1: fetch-data → 5 retries exhausted
Workflow status: Failed
Exit handler: notify-slack → #data-team "⚠️ Data pipeline FAILED: dynamics | 2026-05-31 | after 5 retries"
Datadog monitor: "Workflow failure rate > 10%" → WARNING → Slack #alerts-infra
```

**Runbook:** `runbooks/workflow-stuck.md` — identify failing step in Argo UI, check partner API status, re-submit after partner confirms availability.

### How to Trigger Manually

**Via Argo Server UI (ops staff):**
1. Open `https://workflows.bikeleasing.de`
2. Log in with Bikeleasing Entra ID credentials
3. Navigate to **WorkflowTemplates** → `data-pipeline`
4. Click **Submit** → select `partnerName` from dropdown → enter `reportDate` → **Submit**

**Via CLI (DevOps):**
```bash
argo submit -n argo --from workflowtemplate/data-pipeline \
  -p partnerName=dynamics \
  -p reportDate=2026-05-31 \
  --watch
```

**Via Webhook (automated system):**
```bash
# 1. Get Entra ID token
TOKEN=$(curl -s -X POST \
  "https://login.microsoftonline.com/${TENANT_ID}/oauth2/v2.0/token" \
  -d "grant_type=client_credentials&client_id=${CLIENT_ID}&client_secret=${CLIENT_SECRET}&scope=api://${GATEWAY_APP_ID}/.default" \
  | jq -r .access_token)

# 2. Trigger workflow
curl -X POST https://webhooks.bikeleasing.de/trigger \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{"workflowType": "data-pipeline", "partnerName": "dynamics", "reportDate": "2026-05-31"}'
# → HTTP 202 {"streamId": "1717142400000-0"}
```

---

## 2. Sync Retry — External API Synchronization

**WorkflowTemplate:** `sync-retry`
**Trigger:** Redis Stream `bikeleasing-workflow-triggers` (webhook/REST API) or Argo Server UI

### Business Context

Bikeleasing's backend services need to push contract updates to external partner systems (Dynamics CRM, SAP) in near real-time. Previously, failed sync attempts were lost — there was no retry, no audit trail, and the operations team found out from partner complaints. This workflow provides durable, retryable, observable sync operations.

**Problem it solves:** A leasing contract is signed in the Bikeleasing platform at 14:32. The contract must be written to Dynamics CRM before the end of business. If the Dynamics API is briefly unavailable (common during their maintenance window 14:00–14:30 CET), the sync must automatically retry rather than fail silently.

### Trigger & Happy Path

```
Bikeleasing backend service
  → POST https://webhooks.bikeleasing.de/trigger
    {"workflowType": "sync-retry", "partnerName": "dynamics", "contractId": "BLS-2026-99123"}
                  │
  Webhook Gateway validates Entra ID JWT, checks WorkflowTrigger role
                  │
  XADD bikeleasing-workflow-triggers → Redis Stream entry
                  │
  RedisStream EventSource (argo-events) reads entry
                  │
  Sensor maps body.workflowType → sync-retry WorkflowTemplate
                  │
  Step 1: fetch-contract-data (memoized by contractId+partnerName)
    → reads contract from Bikeleasing DB
    → output artifact stored in S3
                  │
  Step 2: push-to-partner
    → calls Dynamics CRM API with contract payload
    → marks sync as completed in local DB
                  │
  Exit handler: notify-slack → #alerts-infra "Sync completed: dynamics | BLS-2026-99123"
```

**Execution time:** ~1–5 minutes (mostly waiting on partner API response).

### Failure & Retry Behavior

**Retry policy:** 5 retries, expression-based on exit codes 429/503/1, exponential backoff starting at 30s, max 10 minutes per attempt.

**Scenario — Dynamics API maintenance window (503):**
```
14:32 — sync-retry triggered for BLS-2026-99123
Step 2: push-to-partner → 503 Service Unavailable
Retry 1: wait 30s (14:32:30) → 503
Retry 2: wait 60s (14:33:30) → 503 (still in maintenance)
Retry 3: wait 120s (14:35:30) → 200 OK ✓  (maintenance ended)
Sync completed at 14:35:30 — within SLA
```

**Scenario — auth credential expired (exit code 2):**
```
Step 2: push-to-partner → exit code 2 (auth rejected)
Retry policy expression: exitCode == '2' → NOT matched → no retry
Workflow status: Failed immediately (does not burn 5 retries)
Exit handler: notify-slack → #alerts-infra "⚠️ Sync FAILED: dynamics | auth error — check credentials"
Ops action: rotate Dynamics API credentials in Doppler, ESO refreshes K8s Secret within 1h
```

**Memoization protects against double-billing:** If `push-to-partner` fails after `fetch-contract-data` succeeded, a retry re-uses the fetched contract data without reading the DB again. The partner API call is the only step that retries — no risk of reading inconsistent intermediate state.

### How to Trigger Manually

**Via CLI (DevOps — ad hoc re-sync):**
```bash
argo submit -n argo --from workflowtemplate/sync-retry \
  -p partnerName=dynamics \
  -p contractId=BLS-2026-99123 \
  --watch
```

**Via webhook (backend service):**
```bash
curl -X POST https://webhooks.bikeleasing.de/trigger \
  -H "Authorization: Bearer ${TOKEN}" \
  -d '{"workflowType": "sync-retry", "partnerName": "dynamics", "contractId": "BLS-2026-99123"}'
```

**Re-run a failed workflow (retains completed steps):**
```bash
argo retry <failed-workflow-name> -n argo
# Only re-runs failed nodes. fetch-contract-data (if it succeeded) reuses memoized output.
```

---

## 3. Scheduled Report — Daily Business Report

**WorkflowTemplate:** `scheduled-report`
**Trigger:** Cron EventSource — weekdays at 06:00 UTC (08:00 CET)

### Business Context

Operations and finance teams need a consolidated report of the previous business day's leasing activity before their 09:00 CET standup. Previously this was generated manually from multiple systems by a team member every morning, taking ~45 minutes. This workflow automates the aggregation, generates a formatted report, and stores it in a GDPR-compliant S3 location.

**Problem it solves:** Zero manual effort for routine daily reporting. Report is available in S3 before 08:30 CET every business day. Any failure (e.g., data source unavailable) triggers a Slack alert within minutes, giving the team time to generate manually if needed.

### Trigger & Happy Path

```
06:00 UTC (Monday–Friday)
  Cron EventSource fires with eventTime payload
                  │
  cron-report-sensor creates Workflow: scheduled-report
  injects reportDate = previous business day (2026-05-30)
                  │
  Step 1: fetch-report-data
    → queries Bikeleasing data sources for previous day activity
    → output artifact saved to S3 artifacts bucket (PII CMK)
    → memoized by reportDate — safe re-run on same date
                  │
  Step 2: generate-report
    → reads artifact, formats business report (PDF or structured JSON)
    → output uploaded to S3 bikeleasing-workflows-artifacts-prd/reports/2026-05-30/
                  │
  Step 3: notify-completion
    → calls notify-slack → #data-team
      "Daily report ready: 2026-05-30 | s3://bikeleasing-workflows-artifacts-prd/reports/2026-05-30/"
                  │
  Workflow completes ~06:20 UTC — available 40 min before standup
```

**Execution time:** ~15–20 minutes.
**Storage:** Report artifacts stored in S3 PII bucket (SSE-KMS, alias/workflow-artifacts-pii-prd), lifecycle: expire after 365 days (assumed — confirm with legal for GDPR compliance).

### Failure & Retry Behavior

**Retry policy:** 5 retries, 5-minute base backoff, max 30 minutes — more lenient than sync-retry because a report arriving 30 minutes late is acceptable; a partner contract sync delay is not.

**Scenario — data source temporarily unavailable at 06:00:**
```
06:00 — scheduled-report starts
Step 1: fetch-report-data → connection timeout
Retry 1: wait 5m (06:05) → timeout again (planned maintenance)
Retry 2: wait 10m (06:15) → success ✓
Step 2: generate-report → success ✓
Step 3: notify → #data-team "Daily report ready: 2026-05-30" (06:35 UTC)
```

**Scenario — all retries exhausted (data source down for > 30 min):**
```
Workflow status: Failed
Exit handler: notify-slack → #data-team
  "⚠️ Daily report FAILED: 2026-05-30 | data source unreachable after 5 retries | manual action required"
Datadog monitor: "Workflow failure rate > 10%" → WARNING → Slack #alerts-infra
On-call action: check data source, manually generate report, re-submit workflow
```

**Manual re-run for a specific date (missed or failed):**
```bash
argo submit -n argo --from workflowtemplate/scheduled-report \
  -p reportDate=2026-05-30 \
  --watch
# Memoization: if fetch-report-data already ran for this date, re-uses cached output
```

### How to Trigger Manually

**Force-run for today (DevOps):**
```bash
argo submit -n argo --from workflowtemplate/scheduled-report \
  -p reportDate=$(date +%Y-%m-%d) \
  --watch
```

**Re-run for a missed date:**
```bash
argo submit -n argo --from workflowtemplate/scheduled-report \
  -p reportDate=2026-05-29 \
  --watch
```

**Check output in S3:**
```bash
aws s3 ls s3://bikeleasing-workflows-artifacts-prd/reports/2026-05-30/ \
  --profile bikeleasing-prd
```

---

## 4. Long-Running Suspend — Human-in-the-Loop Approval

**WorkflowTemplate:** `long-running-suspend`
**Trigger:** Redis Stream (REST API) or Argo Server UI
**PoC scope:** Demonstrated as a capability — human approval steps are excluded from PoC but ready for post-PoC activation.

### Business Context

Some business processes require an external confirmation before Bikeleasing can proceed — for example, a partner must confirm that their side of a large contract sync completed successfully before Bikeleasing marks the contract as active. Without a suspend mechanism, this would require polling or manual coordination. With Suspend, the workflow pauses indefinitely (up to 72 hours), consuming zero cluster resources, and resumes automatically when the partner signals completion.

**Problem it solves:** A multi-day leasing setup process where Bikeleasing initiates the partner sync, the partner needs up to 2 business days to confirm, and then Bikeleasing must process the confirmation and update the contract status. Previously this was tracked in a spreadsheet.

### Trigger & Happy Path

```
Bikeleasing ops team triggers via Argo Server UI:
  WorkflowTemplate: long-running-suspend
  Parameters: partnerName=dynamics, contractId=BLS-2026-55001
                  │
  Step 1: initiate-sync
    → calls partner API: "begin sync for BLS-2026-55001"
    → partner returns jobId: "dyn-job-88442"
    → notify-slack → #alerts-infra "Sync initiated: BLS-2026-55001 | awaiting partner confirmation"
                  │
  Step 2: wait-for-partner-confirmation   ← SUSPEND STEP
    → Workflow pauses here. Pod removed. Zero resource consumption.
    → Workflow CRD object remains in K8s etcd (status: Running/Suspended)
    → Partner completes sync, calls Bikeleasing webhook:
        POST https://webhooks.bikeleasing.de/trigger
        {"workflowType": "resume", "workflowName": "long-running-suspend-abc123"}
    → or after 72h: auto-resume with timeout flag
                  │
  Step 3: process-response
    → reads confirmation from partner
    → updates contract status in Bikeleasing system
    → notify-slack → #alerts-infra "Contract confirmed: BLS-2026-55001 ✓"
```

**Resource cost during suspend:** Zero executor pods running. Only the Workflow CRD object exists in K8s etcd. The Argo controller holds a small in-memory tracking entry.

### Failure & Retry Behavior

**Scenario — partner confirms within SLA (< 48h):**
```
14:30 Day 1  — Workflow suspended after initiate-sync
09:15 Day 2  — Partner calls resume webhook
              → Workflow resumes automatically
              → process-response runs ✓
              → notify-slack: "Contract confirmed: BLS-2026-55001 ✓"
```

**Scenario — partner does not confirm within 72 hours:**
```
14:30 Day 1  — Workflow suspended
14:30 Day 4  — 72h timeout expires → workflow auto-resumes
              → process-response runs with timeout flag
              → escalates to ops: notify-slack → #alerts-infra
                "⚠️ BLS-2026-55001 partner confirmation timed out after 72h | manual follow-up required"
```

**Scenario — initiate-sync step fails:**
```
Step 1: initiate-sync → partner API 503
Retry: 3 retries with 30s backoff
After 3 retries exhausted → Workflow Failed (never reaches suspend step)
Exit handler: notify-slack → #alerts-infra "⚠️ Sync initiation FAILED: BLS-2026-55001"
```

### How to Trigger Manually

**Via Argo Server UI (ops staff):**
1. Navigate to **WorkflowTemplates** → `long-running-suspend`
2. Submit with `partnerName` and `contractId`
3. Workflow appears as **Running/Suspended** in the list
4. To manually resume: click workflow → **Resume** button

**Via CLI (DevOps):**
```bash
# Submit
argo submit -n argo --from workflowtemplate/long-running-suspend \
  -p partnerName=dynamics \
  -p contractId=BLS-2026-55001

# Resume manually (after partner confirms out-of-band)
argo resume long-running-suspend-abc123 -n argo

# Check suspend status
argo get long-running-suspend-abc123 -n argo
# STATUS: Running  DURATION: 1d 4h  MESSAGE: Waiting for partner confirmation
```

**Resume via partner webhook:**
```bash
curl -X POST https://webhooks.bikeleasing.de/trigger \
  -H "Authorization: Bearer ${TOKEN}" \
  -d '{"workflowType": "resume", "workflowName": "long-running-suspend-abc123", "status": "confirmed"}'
```

---

## 5. Notify Slack — Cross-Platform Notification

**WorkflowTemplate:** `notify-slack`
**Trigger:** Called as an exit handler or a step by other workflows — not triggered directly in normal operation.

### Business Context

Every workflow on the platform needs to notify relevant teams on success and failure. Rather than duplicating Slack integration logic in every WorkflowTemplate, `notify-slack` is a reusable sub-template. The `channel` parameter limits which channels can receive messages, preventing ops staff from accidentally posting to arbitrary Slack channels via the UI form.

**Problem it solves:** Previously, failed automations in Dynamics CRM sent no notifications. Ops teams found out about failures from downstream data issues or partner complaints hours later. Now every workflow failure triggers an immediate Slack notification with actionable context.

### Trigger & Happy Path

```
Any workflow (data-pipeline, sync-retry, scheduled-report, long-running-suspend)
  → calls notify-slack as exit handler or inline step

  Input parameters:
    message: "Data pipeline completed: dynamics | 2026-05-31"
    channel: "#data-team"   (dropdown — one of: #alerts-infra, #data-team, #platform)
                  │
  HTTP template step:
    POST https://slack.com/api/chat.postMessage
    Authorization: Bearer ${SLACK_BOT_TOKEN}
    {"channel": "#data-team", "text": "Data pipeline completed: dynamics | 2026-05-31"}
                  │
  successCondition: response.statusCode == 200
  → Slack message delivered ✓
```

**Execution time:** < 5 seconds (single HTTPS call to Slack API).
**Resource cost:** Minimal — no custom container image, uses Argo's built-in HTTP template type.

### Failure & Retry Behavior

**Retry policy:** 3 retries, 5-second base backoff, max 30 seconds. Slack has very high availability (>99.99%) but can have brief transient failures.

**Scenario — Slack API rate limit (429):**
```
Attempt 1 → 429 Too Many Requests
Retry 1: wait 5s → success ✓
```

**Scenario — all 3 retries exhausted (Slack API outage):**
```
Attempt 1–3 → failure
notify-slack itself fails
Parent workflow: exit handler failed — logged in Argo Server UI
Datadog: "Log error spike" monitor may trigger if multiple workflows affected simultaneously
```
Note: notify-slack failure does **not** fail the parent workflow — exit handlers run independently. The primary workflow result is preserved regardless.

### How to Trigger Manually

`notify-slack` is a sub-template — you call it from within another WorkflowTemplate. However, you can test it standalone:

**Via CLI (DevOps — test notification):**
```bash
argo submit -n argo --from workflowtemplate/notify-slack \
  -p message="Test notification from DevOps" \
  -p channel="#alerts-infra" \
  --watch
```

**As an exit handler in any WorkflowTemplate:**
```yaml
spec:
  onExit: send-exit-notification
  templates:
    - name: send-exit-notification
      steps:
        - - name: notify
            when: "{{workflow.status}} == Failed"
            templateRef:
              name: notify-slack
              template: send-message
            arguments:
              parameters:
                - name: channel
                  value: "#alerts-infra"
                - name: message
                  value: "{{workflow.name}} FAILED on {{workflow.parameters.partnerName}}"
```

---

## Workflow Trigger Matrix

| Workflow | Kafka/MSK | Redis Stream (Webhook/REST) | Cron | Argo UI (Manual) |
|---|---|---|---|---|
| `data-pipeline` | ✓ (primary) | ✓ | — | ✓ |
| `sync-retry` | — | ✓ (primary) | — | ✓ |
| `scheduled-report` | — | — | ✓ (primary) | ✓ (re-run) |
| `long-running-suspend` | — | ✓ | — | ✓ (primary) |
| `notify-slack` | — | — | — | ✓ (test only) |

---

## Common Operations

### Check running workflows
```bash
argo list -n argo --running
```

### Watch a workflow in real time
```bash
argo watch <workflow-name> -n argo
```

### View workflow logs
```bash
argo logs <workflow-name> -n argo
```

### Re-run a failed workflow (preserves completed steps)
```bash
argo retry <workflow-name> -n argo
```

### Suspend a running workflow
```bash
argo suspend <workflow-name> -n argo
```

### Resume a suspended workflow
```bash
argo resume <workflow-name> -n argo
```

### Check Redis Stream queue depth
```bash
kubectl exec -n argo-events deploy/webhook-gateway -- \
  redis-cli -h ${REDIS_HOST} --tls --pass ${REDIS_AUTH_TOKEN} \
  XLEN bikeleasing-workflow-triggers
```
