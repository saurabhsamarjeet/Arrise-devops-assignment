terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# ---------------------------------------------------------------------------
# Account A  (000000000000)
# ---------------------------------------------------------------------------

provider "aws" {
  alias  = "account_a"
  region = "eu-west-1"

  # In practice, use an assumed role or named profile:
  # profile = "arrise-account-a"
}

# ── Users ───────────────────────────────────────────────────────────────────

resource "aws_iam_user" "engine" {
  provider = aws.account_a
  name     = "engine"
  tags     = { Owner = "arrise-devops" }
}

resource "aws_iam_user" "ci" {
  provider = aws.account_a
  name     = "ci"
  tags     = { Owner = "arrise-devops" }
}

resource "aws_iam_user" "alice" {
  provider = aws.account_a
  name     = "alice"
  tags     = { Owner = "arrise-devops" }
}

resource "aws_iam_user" "bob" {
  provider = aws.account_a
  name     = "bob"
  tags     = { Owner = "arrise-devops" }
}

# ── Group 1 — CLI/programmatic only (engine, ci) ────────────────────────────

resource "aws_iam_group" "group1" {
  provider = aws.account_a
  name     = "group1"
}

# No console login: users in group1 intentionally have no LoginProfile.
# Access is strictly through access keys (programmatic / CLI).
resource "aws_iam_group_policy" "group1_deny_console" {
  provider = aws.account_a
  name     = "DenyConsoleAccess"
  group    = aws_iam_group.group1.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DenyConsoleLogin"
        Effect = "Deny"
        Action = [
          "iam:CreateLoginProfile",
          "iam:UpdateLoginProfile",
          "iam:GetLoginProfile"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_group_membership" "group1" {
  provider = aws.account_a
  name     = "group1-membership"
  group    = aws_iam_group.group1.name
  users    = [aws_iam_user.engine.name, aws_iam_user.ci.name]
}

# ── Group 2 — full console + CLI access (alice, bob) ────────────────────────

resource "aws_iam_group" "group2" {
  provider = aws.account_a
  name     = "group2"
}

resource "aws_iam_group_policy_attachment" "group2_admin" {
  provider   = aws.account_a
  group      = aws_iam_group.group2.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_group_membership" "group2" {
  provider = aws.account_a
  name     = "group2-membership"
  group    = aws_iam_group.group2.name
  users    = [aws_iam_user.alice.name, aws_iam_user.bob.name]
}

# Allow alice and bob to log in via the console (password is set out-of-band
# or via the Console — Terraform manages the resource but not the password
# value itself to avoid storing secrets in state).
resource "aws_iam_user_login_profile" "alice" {
  provider                = aws.account_a
  user                    = aws_iam_user.alice.name
  password_reset_required = true
}

resource "aws_iam_user_login_profile" "bob" {
  provider                = aws.account_a
  user                    = aws_iam_user.bob.name
  password_reset_required = true
}

# ── roleA — all AWS services except IAM ─────────────────────────────────────

data "aws_iam_policy_document" "roleA_trust" {
  provider = aws.account_a

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::000000000000:root"]
    }
  }
}

resource "aws_iam_role" "roleA" {
  provider           = aws.account_a
  name               = "roleA"
  assume_role_policy = data.aws_iam_policy_document.roleA_trust.json
  tags               = { Owner = "arrise-devops" }
}

resource "aws_iam_role_policy" "roleA_no_iam" {
  provider = aws.account_a
  name     = "AllServicesExceptIAM"
  role     = aws_iam_role.roleA.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowAllExceptIAM"
        Effect   = "Allow"
        Action   = "*"
        Resource = "*"
      },
      {
        Sid      = "DenyIAM"
        Effect   = "Deny"
        Action   = "iam:*"
        Resource = "*"
      }
    ]
  })
}

# ── roleB — only permission is to assume roleC in Account B ─────────────────

data "aws_iam_policy_document" "roleB_trust" {
  provider = aws.account_a

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::000000000000:root"]
    }
  }
}

resource "aws_iam_role" "roleB" {
  provider           = aws.account_a
  name               = "roleB"
  assume_role_policy = data.aws_iam_policy_document.roleB_trust.json
  tags               = { Owner = "arrise-devops" }
}

resource "aws_iam_role_policy" "roleB_assume_roleC" {
  provider = aws.account_a
  name     = "AssumeRoleCInAccountB"
  role     = aws_iam_role.roleB.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AssumeRoleC"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:aws:iam::111111111111:role/roleC"
      }
    ]
  })
}
