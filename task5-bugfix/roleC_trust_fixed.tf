# ---------------------------------------------------------------------------
# Task 5 — Bug-fixed version of the roleC trust and permissions policy.
#
# The original snippet had TWO bugs.  Both are fixed here.
# See NOTES.md for the full explanation.
# ---------------------------------------------------------------------------

# Bug 1 fix: the trust policy principal must reference roleB's ROLE ARN,
# not an IAM user ARN.  The original used:
#
#   identifiers = ["arn:aws:iam::000000000000:user/roleB"]
#
# roleB is an IAM role (arn:aws:iam::000000000000:role/roleB), not a user.
# Using the wrong resource type means the AssumeRole call is never matched
# and always returns "not authorized to assume role".

data "aws_iam_policy_document" "roleC_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type = "AWS"
      # FIXED: :role/roleB  (was :user/roleB)
      identifiers = ["arn:aws:iam::000000000000:role/roleB"]
    }
  }
}

resource "aws_iam_role" "roleC" {
  name               = "roleC"
  assume_role_policy = data.aws_iam_policy_document.roleC_trust.json
}

# Bug 2 fix: the permissions policy granted s3:* on Resource = "*", which
# means roleC could read/write ANY S3 bucket in the account — far broader
# than the stated requirement of full access to ONE named bucket.
# The fix scopes both the bucket ARN and the object prefix ARN.

resource "aws_iam_role_policy" "roleC_s3" {
  name = "roleC-s3-access"
  role = aws_iam_role.roleC.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "FullAccessToNamedBucket"
        Effect = "Allow"
        Action = "s3:*"
        # FIXED: scoped to the specific bucket and its objects
        # (was Resource = "*")
        Resource = [
          "arn:aws:s3:::arrise-cross-account-data",
          "arn:aws:s3:::arrise-cross-account-data/*"
        ]
      }
    ]
  })
}
