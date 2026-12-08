
terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Restrict deployment to the team AWS account
provider "aws" {
  region              = var.aws_region
  allowed_account_ids = ["673664038538"]

  default_tags {
    tags = {
      Project     = "golden-path"
      Team        = "team-charlie"
      Service     = "platform"
      Environment = "shared"
      CostCentre  = "team-charlie"
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

# IAM roles and Terraform state paths
locals {
  plan_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/team-charlie-terraform-plan"

  apply_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/team-charlie-terraform-apply"

  bootstrap_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-reserved/sso.amazonaws.com/eu-west-2/AWSReservedSSO_TeamCharlie-Engineer-Permission_cb7e2f938a268948"

  authorised_roles = [
    local.plan_role_arn,
    local.apply_role_arn,
    local.bootstrap_role_arn
  ]

  state_write_roles = [
    local.apply_role_arn,
    local.bootstrap_role_arn
  ]

  state_keys = [
    "dev/terraform.tfstate",
    "prod/terraform.tfstate",
    "shared/terraform.tfstate"
  ]

  # Keep foundational state separate from environment state
  foundational_state_keys = [
    "bootstrap/terraform.tfstate",
    "oidc/terraform.tfstate"
  ]

  state_arns = [
    for key in local.state_keys :
    "${aws_s3_bucket.state.arn}/${key}"
  ]

  lock_arns = [
    for arn in local.state_arns :
    "${arn}.tflock"
  ]

  foundational_state_arns = [
    for key in local.foundational_state_keys :
    "${aws_s3_bucket.state.arn}/${key}"
  ]

  foundational_lock_arns = [
    for arn in local.foundational_state_arns :
    "${arn}.tflock"
  ]
}

# Terraform remote state storage
resource "aws_s3_bucket" "state" {
  bucket        = "golden-path-state-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Access is granted through IAM identity policies.
# The bucket policy enforces additional security restrictions.
resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id

  depends_on = [
    aws_s3_bucket_public_access_block.state
  ]

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"

        Resource = [
          aws_s3_bucket.state.arn,
          "${aws_s3_bucket.state.arn}/*"
        ]

        Condition = {
          Bool = {
            "aws:SecureTransport"       = "false"
            "aws:PrincipalIsAWSService" = "false"
          }
        }
      },

      {
        Sid       = "DenyUnauthorisedListing"
        Effect    = "Deny"
        Principal = "*"

        Action = [
          "s3:ListBucket",
          "s3:ListBucketVersions"
        ]

        Resource = aws_s3_bucket.state.arn

        Condition = {
          ArnNotEquals = {
            "aws:PrincipalArn" = local.authorised_roles
          }
        }
      },

      {
        Sid       = "DenyUnauthorisedObjectAccess"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = "${aws_s3_bucket.state.arn}/*"

        Condition = {
          ArnNotEquals = {
            "aws:PrincipalArn" = local.authorised_roles
          }
        }
      },

      # Prevent routine CI pipelines from modifying foundational state
      {
        Sid       = "ProtectFoundationalState"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"

        Resource = concat(
          local.foundational_state_arns,
          local.foundational_lock_arns
        )

        Condition = {
          ArnNotEquals = {
            "aws:PrincipalArn" = local.bootstrap_role_arn
          }
        }
      },

      {
        Sid       = "DenyUnauthorisedStateWrite"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = local.state_arns

        Condition = {
          ArnNotEquals = {
            "aws:PrincipalArn" = local.state_write_roles
          }
        }
      },

      # Protect state history while allowing authorised lock-file deletion
      {
        Sid       = "DenyStateDeletion"
        Effect    = "Deny"
        Principal = "*"

        Action = [
          "s3:DeleteObject",
          "s3:DeleteObjectVersion"
        ]

        Resource = concat(
          local.state_arns,
          local.foundational_state_arns
        )
      }
    ]
  })
}

# Container image registry
resource "aws_ecr_repository" "main" {
  name                 = "golden-path"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}
