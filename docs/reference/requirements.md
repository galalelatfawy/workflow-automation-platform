# Requirements, constraints & assumptions

The **canonical** document for all requirement IDs, constraints, assumptions, business value, goals, objectives, and KPIs is maintained at the repository root:

**→ [`requirements-constraints-assumptions.md`](../../requirements-constraints-assumptions.md)**

---

## Contents (in canonical doc)

| Section | IDs |
|---------|-----|
| Functional requirements | FR-01 – FR-12 |
| Non-functional requirements | NFR-01 – NFR-06 |
| Security & compliance | SEC-01 – SEC-05 |
| Operational requirements | OPS-01 – OPS-04 |
| Hard constraints | C-01 – C-23 |
| Assumptions | A-01 – A-31 |
| Business value | §4 |
| Goals | G-01 – G-10 |
| Objectives & KPIs | O-01 – O-12 |

---

## Traceability

| Requirement area | Design doc | Implementation |
|------------------|------------|----------------|
| AWS (FR-03, FR-04, SEC-02) | [aws-infrastructure.md](aws-infrastructure.md) | `infra/modules/workflow-platform/` |
| EKS / GitOps (OPS-01) | [kubernetes-platform.md](kubernetes-platform.md) | `charts/`, `gitops/` |
| SSO (SEC-01) | [security-encryption.md](security-encryption.md) | `charts/argo-workflows/values.yaml` |
| Observability (OPS-02) | [observability.md](observability.md) | `datadog/monitors/` |
| Triggers (FR-07) | [architecture overview](../architecture/overview.md) | `workflow-definitions/eventsources/` |

Do not duplicate tables here — edit the canonical file only to avoid drift.
