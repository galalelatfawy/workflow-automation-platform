# How to promote to production

Move platform and template changes from dev → stg → prd using Git and Argo CD gates.

---

## Platform chart upgrades (controller / events)

| Step | Action |
|------|--------|
| 1 | Update `appVersion` / image tag in `charts/*/values-dev.yaml` |
| 2 | Merge → Argo CD auto-syncs **dev** |
| 3 | Run smoke tests (UI login, submit workflow, webhook trigger) |
| 4 | PR: copy tag to `values-stg.yaml` → merge → validate **stg** |
| 5 | PR: copy tag to `values-prd.yaml` → merge |
| 6 | **Manual** `argocd app sync argo-workflows-prd` (and argo-events-prd) during maintenance window |
| 7 | Follow [upgrade procedure](upgrade-and-rollback.md) |

**prd platform apps:** automated sync **disabled** — manual sync only ([C-07](../../requirements-constraints-assumptions.md) env gate).

---

## WorkflowTemplate / EventSource changes

| Step | Action |
|------|--------|
| 1 | Commit YAML to `workflow-definitions/` |
| 2 | PR review by DevOps |
| 3 | Merge → Argo CD syncs **all envs** (templates are backward-compatible CRDs) |

---

## Terraform infrastructure changes

| Step | Action |
|------|--------|
| 1 | `terraform plan` in **dev** → apply |
| 2 | Repeat **stg** → **prd** after validation |
| 3 | Never apply prd without stg parity for sizing changes |

---

## Sign-off before prd sync

- [ ] stg soak ≥ 48h at business-hour load (or load test)
- [ ] Datadog monitors green in stg
- [ ] Security: no new public endpoints or overly broad SG rules
- [ ] Stakeholders notified in `#platform-updates`
- [ ] Rollback PR prepared (revert commit ready)
