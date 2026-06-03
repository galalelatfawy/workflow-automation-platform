# How to deploy AWS infrastructure

Provision RDS, ElastiCache, S3, KMS, and security groups with Terraform before deploying workloads to EKS.

**Prerequisites:** VPC and EKS exist; `terraform_remote_state` outputs available; AWS credentials for target account.

---

## Steps

### 1. Select environment

```bash
cd infra/envs/dev   # or stg, prd
```

### 2. Initialize backend

```bash
terraform init
```

Verify S3 backend and DynamoDB lock table for this account.

### 3. Review plan

```bash
terraform plan -var-file=terraform.tfvars
```

Confirm:

- RDS `publicly_accessible = false`
- Redis in private subnets
- S3 public access block enabled
- KMS keys created with rotation

### 4. Apply

```bash
terraform apply -var-file=terraform.tfvars
```

### 5. Store credentials in Secrets Manager

Ensure ASM paths match ESO expectations:

- `workflow-platform/{env}/rds`
- `workflow-platform/{env}/redis`
- Sync from Doppler if used

### 6. Validate connectivity from EKS

From a debug pod in the cluster:

- `nc -zv <rds-endpoint> 5432`
- `redis-cli -h <redis-endpoint> --tls -a $TOKEN PING`

---

## Post-deploy checklist

- [ ] RDS not publicly accessible (AWS console)
- [ ] Redis primary endpoint resolves privately
- [ ] S3 bucket policies deny insecure transport
- [ ] IRSA role ARN recorded for Helm values
- [ ] Outputs exported for Argo/Helm configuration

**Next:** [Deploy platform via GitOps](deploy-platform-gitops.md)
