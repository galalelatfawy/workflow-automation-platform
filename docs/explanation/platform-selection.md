# Platform selection

Why **Argo Workflows + Argo Events + ElastiCache Redis** is the recommended stack for Bikeleasing’s PoC.

---

## Requirements that drive the decision

From [requirements-constraints-assumptions.md](../../requirements-constraints-assumptions.md):

| Requirement | Implication |
|-------------|-------------|
| FR-03, FR-04 | PostgreSQL + Redis mandatory |
| FR-07 | MSK, REST, webhooks |
| OPS-01 | GitOps-native deployment preferred |
| SEC-01 | Entra SSO without extra paid licenses |
| NFR-01 | Low scale — avoid over-engineering |
| A-02 | DevOps owns YAML; ops/dev trigger only |

---

## Comparison summary

| Criterion | n8n | **Argo + Events** | Temporal |
|-----------|-----|-------------------|----------|
| Redis queueing | BullMQ (native) | RedisStream EventSource | N/A |
| PostgreSQL | Required | Archive (RDS) | Required |
| Entra SSO | Enterprise license | **Dex (free)** | Custom |
| MSK Kafka | 3rd-party node | **Native EventSource** | Custom |
| GitOps (CRDs) | No | **Yes** | No |
| Visual builder | Strong | YAML + UI forms | Code-only |
| Slack notify | Built-in node | HTTP template (~10 lines) | Activity code |

**Detail:** [`platform-comparison.md`](../../platform-comparison.md)

---

## Decision

**Choose Argo** when:

1. Platform/DevOps owns all WorkflowTemplates (n8n’s visual builder adds little).
2. Native MSK EventSource and free Dex/Entra SSO matter.
3. GitOps alignment with existing Argo CD is desired.
4. Redis is used honestly as **Streams queue** (at-least-once webhooks), not a bolt-on.

**Keep n8n as pivot** if non-DevOps users must self-author workflows — RDS, Redis, and S3 stay unchanged ([assumption A-31](../../requirements-constraints-assumptions.md)).

---

## Architecture consequence

```
Triggers → (Redis | MSK | Cron) → EventSources → NATS JetStream → Sensors → Workflow CRDs → Executors
```

See [data-flow.drawio](../architecture/data-flow.drawio) and [executive diagram](../../architecture.drawio).
