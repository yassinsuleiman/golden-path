resource "aws_iam_role" "terraform_plan" {
  name = "team-charlie-terraform-plan"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:yassinsuleiman@211730651/golden-path@1478510907:pull_request"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role" "terraform_apply" {
  name = "team-charlie-terraform-apply"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:yassinsuleiman@211730651/golden-path@1478510907:ref:refs/heads/main"
          }
        }
      }
    ]
  })
}

locals {
  state_arns = [
    for key in var.state_keys :
    "arn:aws:s3:::${var.state_bucket_name}/${key}"
  ]

  lock_arns = [
    for arn in local.state_arns :
    "${arn}.tflock"
  ]
}

resource "aws_iam_role_policy" "plan_state" {
  name = "team-charlie-terraform-plan-state"
  role = aws_iam_role.terraform_plan.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:aws:s3:::${var.state_bucket_name}"
        Condition = {
          StringEquals = {
            "s3:prefix" = tolist(var.state_keys)
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = local.state_arns
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = local.lock_arns
      }
    ]
  })
}

resource "aws_iam_role_policy" "apply_state" {
  name = "team-charlie-terraform-apply-state"
  role = aws_iam_role.terraform_apply.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = "arn:aws:s3:::${var.state_bucket_name}"
        Condition = {
          StringEquals = {
            "s3:prefix" = tolist(var.state_keys)
          }
        }
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject"
        ]
        Resource = local.state_arns
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = local.lock_arns
      }
    ]
  })
}