# AWS infrastructure reference

Terraform-managed resources for the workflow platform. Pattern: **three-tier on EKS** (ALB + cluster workloads + managed data stores) per AWS well-architected guidance for internal tools at low scale.

**Module:** [`infra/modules/workflow-platform/`](../../infra/modules/workflow-platform/)  
**Environments:** [`infra/envs/{dev,stg,prd}/`](../../infra/envs/)

---

## Account & network model

| Item | Configuration |
|------|----------------|
| Accounts | Separate AWS account per env (assumed) |
| Region | `eu-central-1` (assumed) |
| VPC | Private subnets for RDS, Redis, EKS nodes |
| Peering | Between env accounts (assumed existing) |
| Shared state | `terraform_remote_state` for VPC, EKS, node SG |

---

## Amazon RDS for PostgreSQL

| Attribute | dev / stg | prd |
|-----------|-----------|-----|
| Instance | `db.t3.micro` | `db.t3.medium` |
| Storage | 10 GiB gp3 | 20 GiB gp3 (autoscale → 100 GiB) |
| Multi-AZ | No | **Yes** (~60s failover) |
| Backup retention | 7 days | 30 days + PITR (5 min) |
| Public | **No** | **No** |
| Encryption | CMK `alias/workflow-rds-{env}` | Same |
| SG inbound | TCP 5432 from EKS node SG only | Same |

**Purpose:** Workflow execution archive (not primary app DB for n8n-style config).

**Sizing:** ~100 runs/day × 30 KB × 365 days ≈ 1.1 GB/year active archive.

---

## Amazon ElastiCache for Redis

| Attribute | dev / stg | prd |
|-----------|-----------|-----|
| Engine | Redis 7.x | Redis 7.x |
| Node | `cache.t3.micro` | `cache.t3.small` |
| Topology | Single node | Replication group (1 + 1) |
| Cluster mode | **No** (RedisStream needs master) | **No** |
| TLS | Enabled | Enabled |
| At-rest encryption | KMS CMK | KMS CMK |
| Auth | AUTH token in ASM | Same |
| SG inbound | TCP 6379 from EKS node SG | Same |

**Roles:**

| Role | Mechanism |
|------|-----------|
| Queueing | Stream `bikeleasing-workflow-triggers`, consumer group `argo-events-cg` |
| Caching | Executor `SET`/`GET` with TTL (optional) |

**Pre-requisite:** Stream must exist before EventSource starts (Argo CD pre-sync Job).

---

## Amazon S3

### Artifacts (PII)

| Attribute | Value |
|-----------|--------|
| Bucket | `bikeleasing-workflows-artifacts-{env}` |
| Encryption | SSE-KMS `alias/workflow-artifacts-pii-{env}` |
| Versioning | On |
| Public access | Blocked (all four settings) |
| Lifecycle | Standard → IA 90d → expire 365d |
| Access | IRSA: Get/Put/Delete on workflow-controller SA |

### Logs (operational)

| Attribute | Value |
|-----------|--------|
| Bucket | `bikeleasing-workflows-logs-{env}` |
| Encryption | SSE-KMS `alias/workflow-logs-{env}` |
| Versioning | Off |
| Lifecycle | Standard → IA 30d → Glacier IR 90d → expire 365d |
| Access | IRSA: Put only |

---

## AWS KMS

| CMK alias | Protects |
|-----------|----------|
| `workflow-rds-{env}` | RDS storage |
| `workflow-artifacts-pii-{env}` | PII S3 objects |
| `workflow-logs-{env}` | Operational logs |

Annual key rotation enabled. Key policies scope decrypt to IRSA roles and KMS admins.

---

## Security groups

| SG | Inbound |
|----|---------|
| `cloudflare-ip-whitelist-sg` | 443 from Cloudflare IP ranges → ALB |
| `rds-workflow-sg` | 5432 from EKS node SG |
| `redis-workflow-sg` | 6379 from EKS node SG |

**Firewall layers:** Security Groups (primary) → NACLs (default) → private route tables (no IGW to data tier).

---

## Amazon MSK

| Item | Note |
|------|------|
| Ownership | **Existing** cluster — not provisioned by this module |
| Auth | SCRAM + TLS (port 9096) |
| Usage | Argo Events Kafka EventSource only |

---

## Terraform operations

```bash
cd infra/envs/prd
terraform init
terraform plan -var-file=terraform.tfvars
terraform apply -var-file=terraform.tfvars
```

| Output | Consumer |
|--------|----------|
| `rds_endpoint` | ExternalSecret → controller env |
| `redis_primary_endpoint` | EventSource + webhook gateway |
| `s3_bucket_arns` | Helm artifactRepository |
| `irsa_role_arn` | ServiceAccount annotation |

**State:** S3 backend + DynamoDB lock per account.

---

## Cost posture (low scale)

At &lt; 100 runs/day, smallest instance classes are appropriate. Review after 30 days in Datadog before Reserved Instances (RDS only, after 60 days steady usage).
