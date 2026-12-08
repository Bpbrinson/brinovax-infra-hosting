output "state_bucket_name" {
  value       = aws_s3_bucket.state_bucket.bucket
  description = "Name of the state bucket, used in every backend block"
}

output "state_bucket_arn" {
  value       = aws_s3_bucket.state_bucket.arn
  description = "ARN of the state bucket, used to scope IAM policies"
}

output "state_bucket_region" {
  value       = aws_s3_bucket.state_bucket.region
  description = "Region of the state bucket"
}
