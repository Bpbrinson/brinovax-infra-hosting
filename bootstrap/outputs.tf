output "state_bucket_name" {
  value       = aws_s3_bucket.state_bucket.bucket
  description = "The name of our backend s3 bucket"
}

output "state_bucket_arn" {
  value       = aws_s3_bucket.state_bucket.arn
  description = "The bucket's arn"
}

output "state_bucket_region" {
  value       = aws_s3_bucket.state_bucket.region
  description = "Region of the bucket"
}