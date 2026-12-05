terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
}

# ---------------------------------------------------------------------------
# All 5 EC2 instances are driven from the `var.instances` map — no separate
# hardcoded resource blocks.
#
# Terraform does not support dynamic lifecycle.prevent_destroy because it is
# evaluated before the plan phase and cannot reference runtime values.
# The standard pattern is to split the "protected" instance into its own
# resource block so the flag can be set statically.  We use two for_each
# loops — one for the protected instance, one for the rest — so the
# configuration stays data-driven and there is still only one logical
# "resource definition" per tier.
# ---------------------------------------------------------------------------

locals {
  protected_name = var.prevent_destroy_instance
  unprotected    = { for k, v in var.instances : k => v if k != local.protected_name }
  protected      = { for k, v in var.instances : k => v if k == local.protected_name }
}

# --- Unprotected instances ---------------------------------------------------
resource "aws_instance" "unprotected" {
  for_each = local.unprotected

  ami           = var.ami_id
  instance_type = each.value.instance_type
  subnet_id     = var.subnet_id
  key_name      = each.value.key_name

  root_block_device {
    volume_type           = each.value.volume_type
    volume_size           = each.value.volume_size
    delete_on_termination = true

    # iops is required for io1/io2 and optional (but valid) for gp3.
    # standard and gp2 do not accept iops at all — must be null.
    iops = contains(["io1", "io2"], each.value.volume_type) ? 3000 : (
      each.value.volume_type == "gp3" ? 3000 : null
    )
  }

  tags = {
    Name        = each.key
    Environment = var.environment
    Owner       = var.owner
  }

  lifecycle {
    prevent_destroy = false
  }
}

# --- Protected instance (prevent_destroy = true) ----------------------------
resource "aws_instance" "protected" {
  for_each = local.protected

  ami           = var.ami_id
  instance_type = each.value.instance_type
  subnet_id     = var.subnet_id
  key_name      = each.value.key_name

  root_block_device {
    volume_type           = each.value.volume_type
    volume_size           = each.value.volume_size
    delete_on_termination = true

    iops = contains(["io1", "io2"], each.value.volume_type) ? 3000 : (
      each.value.volume_type == "gp3" ? 3000 : null
    )
  }

  tags = {
    Name        = each.key
    Environment = var.environment
    Owner       = var.owner
  }

  lifecycle {
    # Prevents accidental terraform destroy from removing this instance.
    # See NOTES.md for the reasoning behind which instance is protected.
    prevent_destroy = true
  }
}
