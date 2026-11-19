output "distribution_id" {
  description = "Distribution id, needed for cache invalidations in the deploy pipeline"
  value       = aws_cloudfront_distribution.site_distribution.id
}

output "distribution_arn" {
  description = "Distribution ARN, passed to the s3-static-site module so the bucket policy allows only this distribution"
  value       = aws_cloudfront_distribution.site_distribution.arn
}

output "site_hostname" {
  description = "Hostname visitors should use: the custom domain when one is set, otherwise the *.cloudfront.net name"
  value       = local.use_custom_domain ? var.domain_name : aws_cloudfront_distribution.site_distribution.domain_name
}

output "distribution_domain_name" {
  description = "The *.cloudfront.net hostname visitors (and later DNS records) point at"
  value       = aws_cloudfront_distribution.site_distribution.domain_name
}
