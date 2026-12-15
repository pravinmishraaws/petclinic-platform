# VPC module (PETPLAT-6, PETPLAT-8)
# All-public subnet design: no NAT Gateway, no private subnets, no VPC endpoints.
# Security groups are the perimeter. See docs/technical-spec.md#vpc-network-design and ADR-0001.

locals {
  name_prefix  = "${var.project}-${var.environment}"
  cluster_name = "${var.project}-${var.environment}"

  # Caller tags first so the required tags (CLAUDE.md) can never be overridden.
  tags = merge(
    var.tags,
    {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    },
  )
}

# -----------------------------------------------------------------------------
# VPC
# -----------------------------------------------------------------------------

# VPC flow logs intentionally not enabled: observability is in-cluster only
# (PETPLAT-61 removed CloudWatch resources). Revisit for real production.
resource "aws_vpc" "main" {
  #checkov:skip=CKV2_AWS_11:Flow logs out of scope; observability is in-cluster (PETPLAT-61)
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, { Name = "${local.name_prefix}-vpc" })

  lifecycle {
    precondition {
      condition     = length(var.public_subnet_cidrs) == length(var.availability_zones)
      error_message = "public_subnet_cidrs and availability_zones must have the same number of entries."
    }

    precondition {
      condition = alltrue([
        for c in var.public_subnet_cidrs :
        tonumber(split("/", c)[1]) >= tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrhost("${split("/", c)[0]}/${split("/", var.vpc_cidr)[1]}", 0) == cidrhost(var.vpc_cidr, 0)
      ])
      error_message = "Every entry in public_subnet_cidrs must fall inside vpc_cidr."
    }
  }
}

# Lock down the VPC's default security group (no rules = deny all).
# Nothing should use it; every resource gets one of the SGs below.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-default-sg-unused" })
}

# -----------------------------------------------------------------------------
# Internet Gateway, subnets, routing
# -----------------------------------------------------------------------------

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.tags, { Name = "${local.name_prefix}-igw" })
}

resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.public_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  # Required by the all-public design (ADR-0001): EKS nodes need public IPs to
  # reach ECR, S3 and Secrets Manager without a NAT Gateway.
  #checkov:skip=CKV_AWS_130:Public IPs are intentional in the all-public design (ADR-0001)
  map_public_ip_on_launch = true

  tags = merge(local.tags, {
    Name                                          = "${local.name_prefix}-public-${substr(var.availability_zones[count.index], -1, 1)}"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
    "kubernetes.io/role/elb"                      = "1"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(local.tags, { Name = "${local.name_prefix}-public-rt" })
}

resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
