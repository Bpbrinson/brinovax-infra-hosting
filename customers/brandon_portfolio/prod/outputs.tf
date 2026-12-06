# These four values are what the website repository's GitHub environment needs.

output "bucket_name" {
  description = "Site bucket to upload website files into (GitHub variable S3_BUCKET)"
  value       = module.site.bucket_name
}

output "distribution_id" {
  description = "CloudFront distribution id, used for cache invalidations (GitHub variable CLOUDFRONT_DISTRIBUTION_ID)"
  value       = module.site.distribution_id
}

output "site_url" {
  description = "URL to open in a browser to view the site (GitHub variable WEBSITE_URL)"
  value       = module.site.site_url
}

output "role_arn" {
  description = "ARN of the role the deployment workflow assumes (GitHub variable AWS_ROLE_ARN)"
  value       = module.site.deploy_role_arn
}
