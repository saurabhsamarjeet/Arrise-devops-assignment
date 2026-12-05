# ---------------------------------------------------------------------------
# Account B  (111111111111)
# ---------------------------------------------------------------------------

provider "aws" {
  alias  = "account_b"
  region = "eu-west-1"

  # In practice, assume a role in Account B from Account A's credentials:
  # assume_role {
  #   role_arn = "arn:aws:iam::111111111111:role/TerraformBootstrap"
  # }
}

# ── S3 bucket that roleC has full access to ──────────────────────────────────

resource "aws_s3_bucket" "cross_account_bucket" {
  provider = aws.account_b
  bucket   = "arrise-cross-account-data"

  tags = {
    Name        = "arrise-cross-account-data"
    Environment = "prod"
    Owner       = "arrise-devops"
  }
}

resource "aws_s3_bucket_public_access_block" "cross_account_bucket" {
  provider = aws.account_b
  bucket   = aws_s3_bucket.cross_account_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ── roleC — full access to the named S3 bucket, assumable ONLY by roleB ─────
#
# Trust policy pins the principal to the specific ARN of roleB, not to the
# whole Account A root.  See NOTES.md for why that distinction matters.

data "aws_iam_policy_document" "roleC_trust" {
  provider = aws.account_b

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type = "AWS"
      # Pinned to roleB's ARN, not the account root — only roleB can assume this role.
      identifiers = ["arn:aws:iam::000000000000:role/roleB"]
    }
  }
}

resource "aws_iam_role" "roleC" {
  provider           = aws.account_b
  name               = "roleC"
  assume_role_policy = data.aws_iam_policy_document.roleC_trust.json
  tags               = { Owner = "arrise-devops" }
}

resource "aws_iam_role_policy" "roleC_s3" {
  provider = aws.account_b
  name     = "roleC-s3-access"
  role     = aws_iam_role.roleC.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "FullAccessToNamedBucket"
        Effect = "Allow"
        Action = "s3:*"
        Resource = [
          aws_s3_bucket.cross_account_bucket.arn,
          "${aws_s3_bucket.cross_account_bucket.arn}/*"
        ]
      }
    ]
  })
}
