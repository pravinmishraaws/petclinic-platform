# Remote state: S3 + DynamoDB locking (see docs/technical-spec.md#terraform-state-backend).
#
# The bucket name contains the AWS account ID (petclinic-terraform-state-<account-id>),
# and backend blocks cannot use variables or data sources, so the bucket is supplied
# at init time instead of being hardcoded:
#
#   terraform init -backend-config="bucket=petclinic-terraform-state-$(aws sts get-caller-identity --query Account --output text)"
#
# Run scripts/bootstrap-state.sh once before the first init.
terraform {
  backend "s3" {
    key            = "petclinic/prod/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "petclinic-terraform-locks"
    encrypt        = true
  }
}
