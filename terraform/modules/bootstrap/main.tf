
terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# AWS provider configuration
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

# Input variables
variable "aws_region" {
  description = "AWS region for infrastructure deployment"
  type        = string
}

# Retrieve the current AWS account ID
data "aws_caller_identity" "current" {}

# Reusable IAM role identifiers and state paths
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

  # Environment infrastructure state
  state_keys = [
    "dev/terraform.tfstate",
    "prod/terraform.tfstate"
  ]

  # Foundational infrastructure state
  foundational_state_keys = [
    "bootstrap/terraform.tfstate",
    "oidc/terraform.tfstate"
  ]

  # Generate environment state ARNs
  state_arns = [
    for key in local.state_keys :
    "${aws_s3_bucket.state.arn}/${key}"
  ]

  # Generate environment lock ARNs
  lock_arns = [
    for arn in local.state_arns :
    "${arn}.tflock"
  ]

  # Generate foundational state ARNs
  foundational_state_arns = [
    for key in local.foundational_state_keys :
    "${aws_s3_bucket.state.arn}/${key}"
  ]

  # Generate foundational lock ARNs
  foundational_lock_arns = [
    for arn in local.foundational_state_arns :
    "${arn}.tflock"
  ]
}

# S3 bucket for Terraform remote state
resource "aws_s3_bucket" "state" {
  bucket        = "golden-path-state-${data.aws_caller_identity.current.account_id}"
  force_destroy = false
}

# Enable state versioning
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Enable server-side encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Block all public access
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Enforce security restrictions on Terraform state
# Access grants are managed through IAM identity policies
resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id

  depends_on = [
    aws_s3_bucket_public_access_block.state
  ]

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      # Require encrypted HTTPS connections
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

      # Prevent unauthorised identities from listing state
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

      # Prevent unauthorised object access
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

      # Restrict bootstrap and OIDC state to the SSO role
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

      # Prevent unauthorised environment state writes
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

      # Protect state files and previous versions from deletion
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

# ECR repository for container images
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

# Outputs
output "state_bucket_name" {
  description = "Name of the Terraform remote state bucket"
  value       = aws_s3_bucket.state.id
}

output "ecr_repository_url" {
  description = "URL of the ECR repository"
  value       = aws_ecr_repository.main.repository_url
}
