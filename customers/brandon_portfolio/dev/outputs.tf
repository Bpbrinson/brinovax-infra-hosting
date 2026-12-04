output "bucket_name" {
  description = "Site bucket to upload website files into"
  value       = module.website_storage.bucket_name
}

output "distribution_id" {
  description = "CloudFront distribution id, used for cache invalidations"
  value       = module.website_cdn.distribution_id
}

output "site_url" {
  description = "URL to open in a browser to view the site"
  value       = "https://${module.website_cdn.site_hostname}"
}

output "role_arn" {
  description = "Role arn"
  value       = module.github_deploy.role_arn
}
