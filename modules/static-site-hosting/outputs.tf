output "bucket_name" {
  description = "Site bucket the deployment workflow uploads into (GitHub variable S3_BUCKET)"
  value       = module.website_storage.bucket_name
}

output "bucket_arn" {
  description = "ARN of the site bucket"
  value       = module.website_storage.bucket_arn
}

output "distribution_id" {
  description = "CloudFront distribution id, used for cache invalidations (GitHub variable CLOUDFRONT_DISTRIBUTION_ID)"
  value       = module.website_cdn.distribution_id
}

output "distribution_arn" {
  description = "ARN of the CloudFront distribution"
  value       = module.website_cdn.distribution_arn
}

output "distribution_domain_name" {
  description = "The *.cloudfront.net hostname, the target for DNS records kept at an external provider"
  value       = module.website_cdn.distribution_domain_name
}

output "site_hostname" {
  description = "Hostname visitors use: the custom domain when set, otherwise the *.cloudfront.net name"
  value       = module.website_cdn.site_hostname
}

output "site_url" {
  description = "URL to open in a browser (GitHub variable WEBSITE_URL)"
  value       = "https://${module.website_cdn.site_hostname}"
}

output "deploy_role_arn" {
  description = "ARN of the role the deployment workflow assumes (GitHub variable AWS_ROLE_ARN)"
  value       = module.github_deploy.role_arn
}

output "deploy_role_name" {
  description = "Name of the deployment role"
  value       = module.github_deploy.role_name
}
