output "bucket_name" {
  description = "Name of the site bucket, used by the deploy pipeline to upload files"
  value       = aws_s3_bucket.customer_bucket.bucket
}

output "bucket_arn" {
  description = "ARN of the site bucket, used to scope deploy-role IAM permissions"
  value       = aws_s3_bucket.customer_bucket.arn
}

output "bucket_regional_domain_name" {
  description = "Regional S3 hostname of the bucket, used as the CloudFront origin domain"
  value       = aws_s3_bucket.customer_bucket.bucket_regional_domain_name
}

output "noncurrent_version_retention_days" {
  description = "Days a replaced or deleted object version is kept, which is the S3 rollback window"
  value       = var.noncurrent_version_retention_days
}
