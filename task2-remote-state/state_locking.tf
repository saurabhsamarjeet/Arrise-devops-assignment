provider "aws" {
  region = "eu-west-1"
}

# ---------------------------------------------------------------------------
# Apply this file first (with a local backend) to create the S3 bucket and
# DynamoDB table, then migrate by adding backend.tf and re-running
# `terraform init -migrate-state`.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "tf_state" {
  bucket = "arrise-devops-tfstate"

  # Prevent accidental deletion of the bucket that holds all state.
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name        = "arrise-devops-tfstate"
    Environment = "shared"
    Owner       = "arrise-devops"
  }
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "tf_locks" {
  name         = "arrise-devops-tf-locks"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  # Prevent accidental deletion of the lock table.
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name        = "arrise-devops-tf-locks"
    Environment = "shared"
    Owner       = "arrise-devops"
  }
}
