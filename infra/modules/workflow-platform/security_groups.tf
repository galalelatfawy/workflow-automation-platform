# ---------------------------------------------------------------------------
# Security Groups — Primary Firewall Layer
#
# Security Groups are the primary network firewall for RDS and Redis:
#   - Stateful (return traffic is automatically allowed)
#   - Instance-level (attached to each ENI/network interface)
#   - Implicit deny: no rule = deny; we only allow what is explicitly needed
#
# Defense-in-depth note: Private subnet route tables have no IGW route
# (second layer), and default NACLs allow all (we rely on SGs here).
# NACLs remain available for CIDR-level blocking during incidents.
#
# Both SGs source inbound from eks_node_sg_id — no CIDR ranges used.
# SG-to-SG referencing is preferred: it tracks EKS node IP changes automatically,
# whereas a CIDR rule requires manual updates when node groups scale or rotate.
# ---------------------------------------------------------------------------

resource "aws_security_group" "rds" {
  name        = "rds-workflow-sg"
  description = "Controls access to the workflow-platform RDS PostgreSQL instance. Only EKS worker nodes may connect on port 5432."
  vpc_id      = var.vpc_id

  ingress {
    description     = "PostgreSQL from EKS nodes only — workflow-controller, argo-server, and executor pods"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.eks_node_sg_id]
  }

  # Egress allow-all is standard for RDS; it cannot initiate outbound connections
  # in practice, but AWS requires egress rules to be explicit or use allow-all.
  egress {
    description = "Allow all egress (RDS does not initiate connections; rule is required by AWS SG model)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "rds-workflow-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "redis" {
  name        = "redis-workflow-sg"
  description = "Controls access to the workflow-platform ElastiCache Redis cluster. Only EKS worker nodes may connect on port 6379."
  vpc_id      = var.vpc_id

  ingress {
    description     = "Redis from EKS nodes only — Argo Events EventSource pods and webhook-gateway pods"
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [var.eks_node_sg_id]
  }

  egress {
    description = "Allow all egress (ElastiCache does not initiate connections; rule required by AWS SG model)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "redis-workflow-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}
