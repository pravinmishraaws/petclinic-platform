# Baseline security groups (PETPLAT-8)
# Security groups are the primary access control boundary in the all-public design.
# Rules follow docs/technical-spec.md#security-groups. Rules are separate resources
# (not inline) so the cluster <-> node SG references don't create a dependency cycle.
# Terraform removes AWS's default allow-all egress rule, so each SG only has the
# egress listed here (RDS has none).

# -----------------------------------------------------------------------------
# Security groups
# -----------------------------------------------------------------------------

resource "aws_security_group" "eks_cluster" {
  name        = "${local.name_prefix}-eks-cluster-sg"
  description = "EKS control plane: API server access from worker nodes"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-cluster-sg" })
}

resource "aws_security_group" "eks_node" {
  name        = "${local.name_prefix}-eks-node-sg"
  description = "EKS worker nodes: traffic from control plane, other nodes and ALB"
  vpc_id      = aws_vpc.main.id

  # No kubernetes.io/cluster/* tag here: EKS tags its own cluster SG, and the AWS
  # Load Balancer Controller fails if a node ENI carries two tagged SGs.
  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-sg" })
}

resource "aws_security_group" "rds" {
  name        = "${local.name_prefix}-rds-sg"
  description = "RDS MySQL: port 3306 from EKS worker nodes only"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-rds-sg" })
}

resource "aws_security_group" "alb" {
  name        = "${local.name_prefix}-alb-sg"
  description = "Public ALB: HTTP and HTTPS from the internet"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-alb-sg" })
}

# -----------------------------------------------------------------------------
# EKS cluster SG rules
# -----------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "eks_cluster_https_from_nodes" {
  security_group_id            = aws_security_group.eks_cluster.id
  description                  = "API server access from worker nodes"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.eks_node.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-cluster-in-443-nodes" })
}

resource "aws_vpc_security_group_egress_rule" "eks_cluster_all_out" {
  security_group_id = aws_security_group.eks_cluster.id
  description       = "Control plane outbound to nodes and AWS APIs"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-cluster-out-all" })
}

# -----------------------------------------------------------------------------
# EKS node SG rules
# -----------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "eks_node_all_from_cluster" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "All traffic from the EKS control plane"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.eks_cluster.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-in-all-cluster" })
}

resource "aws_vpc_security_group_ingress_rule" "eks_node_all_from_self" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "Inter-node communication (pod to pod, DNS)"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.eks_node.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-in-all-self" })
}

# Covered by the all-from-cluster rule above; kept as an explicit rule because the
# spec lists it, so the kubelet dependency stays visible if that rule is ever narrowed.
resource "aws_vpc_security_group_ingress_rule" "eks_node_kubelet_from_cluster" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "Kubelet API from the EKS control plane"
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
  referenced_security_group_id = aws_security_group.eks_cluster.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-in-10250-cluster" })
}

resource "aws_vpc_security_group_ingress_rule" "eks_node_nodeport_from_alb" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "NodePort services from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 30000
  to_port                      = 32767
  referenced_security_group_id = aws_security_group.alb.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-in-nodeport-alb" })
}

# Not in the spec's node table, but required by the spec's ALB egress rule
# "Health checks to nodes, TCP 8080": without a matching ingress rule the ALB's
# traffic and health checks to the API Gateway (port 8080) would be dropped.
resource "aws_vpc_security_group_ingress_rule" "eks_node_app_from_alb" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "API Gateway traffic and health checks from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.alb.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-in-8080-alb" })
}

resource "aws_vpc_security_group_egress_rule" "eks_node_all_out" {
  security_group_id = aws_security_group.eks_node.id
  description       = "Nodes outbound (ECR, S3, Secrets Manager, RDS, internet via IGW)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.tags, { Name = "${local.name_prefix}-eks-node-out-all" })
}

# -----------------------------------------------------------------------------
# RDS SG rules: 3306 from EKS nodes ONLY. Never 0.0.0.0/0. No egress.
# -----------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "rds_mysql_from_nodes" {
  security_group_id            = aws_security_group.rds.id
  description                  = "MySQL from EKS worker nodes only"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.eks_node.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-rds-in-3306-nodes" })
}

# -----------------------------------------------------------------------------
# ALB SG rules: the only SG allowed 0.0.0.0/0 ingress (CLAUDE.md security rule 3)
# -----------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "alb_http_from_internet" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (redirected to HTTPS by the ALB)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.tags, { Name = "${local.name_prefix}-alb-in-80-internet" })
}

resource "aws_vpc_security_group_ingress_rule" "alb_https_from_internet" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"

  tags = merge(local.tags, { Name = "${local.name_prefix}-alb-in-443-internet" })
}

resource "aws_vpc_security_group_egress_rule" "alb_nodeport_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward to NodePort targets on worker nodes"
  ip_protocol                  = "tcp"
  from_port                    = 30000
  to_port                      = 32767
  referenced_security_group_id = aws_security_group.eks_node.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-alb-out-nodeport-nodes" })
}

resource "aws_vpc_security_group_egress_rule" "alb_app_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "API Gateway traffic and health checks to worker nodes"
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.eks_node.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-alb-out-8080-nodes" })
}
