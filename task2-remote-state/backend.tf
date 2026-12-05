terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # ---------------------------------------------------------------------------
  # Remote S3 backend with DynamoDB state locking.
  #
  # Before running `terraform init` with this backend:
  #   1. Create the S3 bucket (versioning + server-side encryption recommended).
  #   2. Create the DynamoDB table with a partition key named "LockID" (String).
  #   3. Ensure the IAM principal running Terraform has s3:GetObject, s3:PutObject,
  #      s3:DeleteObject on the state prefix, and dynamodb:GetItem, PutItem,
  #      DeleteItem on the lock table.
  #
  # The resources for the bucket and table themselves are defined in
  # state_locking.tf — apply that file first (with a local backend) before
  # switching to this remote backend.
  # ---------------------------------------------------------------------------
  backend "s3" {
    bucket         = "arrise-devops-tfstate"
    key            = "task1-ec2/terraform.tfstate"
    region         = "eu-west-1"
    encrypt        = true
    dynamodb_table = "arrise-devops-tf-locks"
  }
}
