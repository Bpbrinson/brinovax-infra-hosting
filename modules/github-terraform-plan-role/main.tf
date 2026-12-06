# Read-only IAM role for running `terraform plan` from GitHub Actions.
#
# It can read Terraform state and the configuration of the resources this
# repository manages, and take the state lock. It cannot change any resource.
# Applying stays a manual, operator-run step.

# 1) WHO can assume the role: one exact GitHub OIDC subject.
data "aws_iam_policy_document" "github_trust" {
  statement {
    sid     = "AllowSpecificGitHubWorkflowContext"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [var.github_subject]
    }
  }
}

resource "aws_iam_role" "plan" {
  name               = var.role_name
  assume_role_policy = data.aws_iam_policy_document.github_trust.json

  tags = merge(var.tags, { Component = "github-terraform-plan-role" })
}

# 2) WHAT the role may do: read state, hold the lock, read resource settings.
data "aws_iam_policy_document" "plan_permissions" {
  statement {
    sid       = "ListStateBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.state_bucket_arn]
  }

  statement {
    sid       = "ReadState"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${var.state_bucket_arn}/*"]
  }

  # The S3 native lock is an object next to the state file. A plan creates it
  # and removes it, so the role may write lock files and nothing else.
  statement {
    sid       = "HoldStateLock"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.state_bucket_arn}/*.tflock"]
  }

  # Bucket settings only. No s3:GetObject here, so website content and other
  # buckets' objects stay unreadable.
  statement {
    sid    = "ReadBucketConfiguration"
    effect = "Allow"
    actions = [
      "s3:GetBucket*",
      "s3:GetAccelerateConfiguration",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
    ]
    resources = ["arn:aws:s3:::${var.managed_bucket_prefix}*"]
  }

  statement {
    sid    = "ReadCloudFrontAcmRoute53"
    effect = "Allow"
    actions = [
      "cloudfront:Get*",
      "cloudfront:List*",
      "acm:DescribeCertificate",
      "acm:ListTagsForCertificate",
      "route53:GetHostedZone",
      "route53:ListResourceRecordSets",
      "route53:ListTagsForResource",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ReadManagedIamRoles"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
    ]
    resources = ["arn:aws:iam::*:role/${var.managed_role_prefix}*"]
  }
}

resource "aws_iam_role_policy" "plan" {
  name   = "${var.role_name}-terraform-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_permissions.json
}
