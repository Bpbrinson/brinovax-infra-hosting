# 1) WHO can assume the role? The specific GitHub OIDC subject and AWS audience.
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

resource "aws_iam_role" "deploy" {
  name               = var.role_name
  assume_role_policy = data.aws_iam_policy_document.github_trust.json

  tags = merge(var.tags, { ManagedBy = "Terraform", Component = "github-deploy-role" })
}

# 2) WHAT may the assumed role do? Only operate on this website bucket/distribution.
data "aws_iam_policy_document" "deploy_permissions" {
  statement {
    sid       = "ListOnlyDeploymentBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
  }

  statement {
    sid    = "ReadAndUploadWebsiteObjects"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = ["${var.bucket_arn}/*"]
  }

  dynamic "statement" {
    for_each = var.allow_delete_objects ? [1] : []
    content {
      sid       = "OptionalDeleteWebsiteObjects"
      effect    = "Allow"
      actions   = ["s3:DeleteObject"]
      resources = ["${var.bucket_arn}/*"]
    }
  }

  statement {
    sid    = "InvalidateOnlyDeploymentDistribution"
    effect = "Allow"

    actions = [
      "cloudfront:CreateInvalidation",
      "cloudfront:GetInvalidation"
    ]

    resources = [var.cloudfront_distribution_arn]
  }
}

# Inline policy remains attached to this specific role and limits its access.
resource "aws_iam_role_policy" "deploy" {
  name   = "${var.role_name}-website-deploy"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy_permissions.json
}
