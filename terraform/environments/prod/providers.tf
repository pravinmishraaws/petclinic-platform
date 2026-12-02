provider "aws" {
  region = var.aws_region

  # Required tags on every taggable resource (docs/technical-spec.md#required-tags-all-aws-resources)
  default_tags {
    tags = local.common_tags
  }
}
