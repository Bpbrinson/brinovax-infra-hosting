output "role_arn" {
  description = "ARN for aws-actions/configure-aws-credentials role-to-assume"
  value       = aws_iam_role.plan.arn
}

output "role_name" {
  description = "Name of the plan role"
  value       = aws_iam_role.plan.name
}
