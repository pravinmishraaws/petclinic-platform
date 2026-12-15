# Managed node group (PETPLAT-13).
#
# A launch template is used so the vpc module's node security group is
# attached to the nodes (EKS otherwise attaches only its own cluster security
# group, and the RDS security group trusts the node SG). When the launch
# template sets security groups, EKS attaches only those: the EKS-managed
# cluster security group is not added to the nodes. With a launch template,
# disk size is set in block_device_mappings, not disk_size.

resource "aws_launch_template" "nodes" {
  name        = "${local.name_prefix}-nodes-lt"
  description = "Launch template for the ${local.name_prefix}-nodes managed node group"

  vpc_security_group_ids = [var.node_sg_id]

  block_device_mappings {
    device_name = "/dev/xvda" # root device for the EKS-optimized Amazon Linux AMIs

    ebs {
      volume_size           = var.node_disk_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  # IMDSv2 only, hop limit 1: pods on the pod network cannot reach IMDS and
  # so cannot use the node role. hostNetwork add-ons (aws-node, kube-proxy,
  # ebs-csi-node) still can; the EBS CSI controller uses IRSA.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  monitoring {
    enabled = false # detailed monitoring costs extra; in-cluster observability is used
  }

  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.tags, { Name = "${local.name_prefix}-node" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(local.tags, { Name = "${local.name_prefix}-node-root" })
  }

  tag_specifications {
    resource_type = "network-interface"
    tags          = merge(local.tags, { Name = "${local.name_prefix}-node-eni" })
  }

  tags = merge(local.tags, { Name = "${local.name_prefix}-nodes-lt" })
}

resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${local.name_prefix}-nodes"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = var.subnet_ids

  # Follow the control plane, so a cluster_version bump also upgrades nodes.
  version = aws_eks_cluster.main.version

  ami_type       = var.node_ami_type
  capacity_type  = var.node_capacity_type
  instance_types = var.node_instance_types

  launch_template {
    id      = aws_launch_template.nodes.id
    version = aws_launch_template.nodes.latest_version
  }

  scaling_config {
    min_size     = var.node_min_size
    max_size     = var.node_max_size
    desired_size = var.node_desired_size
  }

  update_config {
    max_unavailable = 1
  }

  labels = merge(
    var.node_labels,
    {
      environment = var.environment
      managed-by  = "terraform"
    },
  )

  dynamic "taint" {
    for_each = var.node_taints

    content {
      key    = taint.value.key
      value  = taint.value.value
      effect = taint.value.effect
    }
  }

  tags = merge(local.tags, { Name = "${local.name_prefix}-nodes" })

  lifecycle {
    precondition {
      condition     = var.node_min_size <= var.node_desired_size && var.node_desired_size <= var.node_max_size
      error_message = "Node group sizes must satisfy min_size <= desired_size <= max_size."
    }

    # Sizes are set at creation only. scripts/stop-env.sh and start-env.sh
    # (and later Karpenter work) change min, max and desired outside
    # Terraform; ignoring them stops a plan from undoing a stopped env.
    # To change sizes deliberately, use the AWS CLI or the scripts.
    ignore_changes = [
      scaling_config[0].desired_size,
      scaling_config[0].min_size,
      scaling_config[0].max_size,
    ]
  }

  # IAM permissions must exist before nodes join and be removed only after the
  # node group is deleted. vpc-cni and kube-proxy are in place before nodes start.
  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_eks_addon.vpc_cni,
    aws_eks_addon.kube_proxy,
  ]
}
