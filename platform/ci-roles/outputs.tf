output "terraform_plan_role_arn" {
  description = "Role ARN for the terraform-plan workflow (GitHub variable AWS_PLAN_ROLE_ARN)"
  value       = module.terraform_plan_role.role_arn
}
