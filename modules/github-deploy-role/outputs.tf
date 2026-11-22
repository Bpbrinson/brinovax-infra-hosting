output "role_arn" {
  description = "ARN for aws-actions/configure-aws-credentials role-to-assume."
  value       = aws_iam_role.deploy.arn
}

output "role_name" {
  description = "Name of the IAM role created for this environment."
  value       = aws_iam_role.deploy.name
}
