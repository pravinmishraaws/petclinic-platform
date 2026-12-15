# ECR module (PETPLAT-18, PETPLAT-19)
# One private repository per service, named petclinic-{env}/{service}.
# See docs/technical-spec.md#ecr-container-registry.

locals {
  name_prefix = "${var.project}-${var.environment}"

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

# No repository policy is attached, so only IAM principals in this account that
# are granted ECR permissions can push or pull.
resource "aws_ecr_repository" "service" {
  #checkov:skip=CKV_AWS_51:Tag mutability is set per environment (MUTABLE dev, IMMUTABLE prod, PETPLAT-19)
  #checkov:skip=CKV_AWS_136:AES256 encryption per the spec; a customer managed KMS key adds cost
  for_each = toset(var.service_names)

  name                 = "${local.name_prefix}/${each.value}"
  image_tag_mutability = var.image_tag_mutability
  force_delete         = var.force_delete

  image_scanning_configuration {
    scan_on_push = true
  }

  # Changing encryption settings replaces the repository and its images.
  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = merge(local.tags, {
    Name    = "${local.name_prefix}/${each.value}"
    Service = each.value
  })
}

# Two separate rules, so untagged leftovers (for example from re-pushing a tag
# in dev) never use up the allowance for tagged releases.
resource "aws_ecr_lifecycle_policy" "service" {
  for_each = aws_ecr_repository.service

  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire untagged images after ${var.untagged_expiry_days} days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = var.untagged_expiry_days
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep last ${var.max_tagged_images} tagged images"
        selection = {
          tagStatus      = "tagged"
          tagPatternList = ["*"]
          countType      = "imageCountMoreThan"
          countNumber    = var.max_tagged_images
        }
        action = { type = "expire" }
      },
    ]
  })
}
