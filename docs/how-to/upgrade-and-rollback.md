# How to upgrade and rollback the platform

Zero data-loss upgrade procedure for Argo Workflows in production ([NFR-06](../../requirements-constraints-assumptions.md)).

---

## Upgrade (prd)

| # | Action | Purpose |
|---|--------|---------|
| 1 | Announce maintenance in `#platform-updates` | Stakeholder awareness |
| 2 | Drain workflows (wait complete or suspend) | Avoid mid-step pod kill |
| 3 | Pre-sync hook runs `pg_dump` | Point-in-time backup |
| 4 | Manual Argo CD sync new chart version | Rolling update `maxUnavailable: 0` |
| 5 | Controller runs DB migrations on startup | Idempotent schema |
| 6 | Smoke test: submit template from UI | End-to-end validation |
| 7 | Re-enable submissions; announce done | Close maintenance |

**Why safe:** Argo DB migrations are additive; S3 artifacts immutable; Redis Streams independent of controller version.

---

## Rollback

| Condition | Action |
|-----------|--------|
| Smoke test fails, migration non-destructive | Revert `values-prd.yaml` PR → manual Argo CD sync |
| DB migration destructive (rare) | Restore RDS from `pg_dump` from step 3 |
| Partial controller failure | Check PDB; `kubectl rollout undo deployment/workflow-controller -n argo` |

---

## Rollback checklist

- [ ] Previous image tag in Git
- [ ] `pg_dump` artifact location documented
- [ ] Datadog monitors watched during rollback
- [ ] Post-incident review if CRITICAL alert fired
