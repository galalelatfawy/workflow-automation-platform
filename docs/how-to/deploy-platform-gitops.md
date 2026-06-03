# How to deploy the platform via GitOps

Deploy Argo Workflows, Argo Events, and workflow definitions using Argo CD after AWS infrastructure exists.

---

## Prerequisites

- [AWS infrastructure deployed](deploy-aws-infrastructure.md)
- Argo CD installed; App-of-Apps watching `gitops/apps/`
- External Secrets Operator + `ClusterSecretStore` `aws-secretsmanager`
- aws-load-balancer-controller installed
- ACM certificates for `workflows.bikeleasing.de` and `webhooks.bikeleasing.de`
- Cloudflare DNS CNAMEs to ALB

---

## Steps

### 1. Register Argo CD Applications

Ensure these exist under `gitops/apps/` for the target env:

- `argo-workflows-{env}.yaml`
- `argo-events-{env}.yaml`
- `workflow-templates-{env}.yaml`

### 2. Sync platform charts (dev first)

In Argo CD UI or CLI:

```bash
argocd app sync argo-workflows-dev
argocd app sync argo-events-dev
argocd app sync workflow-templates-dev
```

### 3. Verify ExternalSecrets

```bash
kubectl get externalsecrets -n argo
kubectl get externalsecrets -n argo-events
```

Status should be `SecretSynced` / `Ready`.

### 4. Initialize Redis streams

Pre-sync hook Job should create `bikeleasing-workflow-triggers`. Verify:

```bash
# from debug pod with redis-cli
XINFO STREAM bikeleasing-workflow-triggers
```

### 5. Verify ingress and SSO

- Browse `https://workflows.bikeleasing.de` → redirect to Entra ID
- Login with test user in `argo-users`
- UI loads without local login prompt

### 6. Smoke test webhook path

Obtain Entra client-credentials token with `WorkflowTrigger` role:

```bash
curl -X POST https://webhooks.bikeleasing.de/trigger \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"workflowType":"notify-slack","message":"test"}'
```

Expect `202` and a new Workflow in Argo UI.

---

## Verification checklist

- [ ] All Applications `Synced` + `Healthy`
- [ ] Controller and server pods running
- [ ] NATS EventBus pods ready (3 in prd)
- [ ] NetworkPolicies applied
- [ ] Datadog metrics visible within 5 minutes

**Next:** [Getting started tutorial](../tutorials/getting-started-first-workflow.md) or [Promote to production](promote-to-production.md)
