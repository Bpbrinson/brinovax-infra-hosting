# s3-static-site

A private S3 bucket that holds one website environment's files. Nothing can read it except the one CloudFront distribution you name.

Most callers should use [static-site-hosting](../static-site-hosting/README.md), which wires this module to the distribution and deploy role.

## What it creates

| Resource | Purpose |
|---|---|
| `random_id.bucket_suffix` | 8 hex characters that make the bucket name globally unique |
| `aws_s3_bucket.customer_bucket` | `brinovax-<customer>-<environment>-<suffix>`, with `prevent_destroy` |
| `aws_s3_bucket_public_access_block` | All four public access settings on |
| `aws_s3_bucket_ownership_controls` | `BucketOwnerEnforced`: ACLs disabled, access decided by policy only |
| `aws_s3_bucket_versioning` | Enabled, so an overwritten or deleted file can be restored |
| `aws_s3_bucket_server_side_encryption_configuration` | SSE-S3 (AES256) by default |
| `aws_s3_bucket_lifecycle_configuration` | Expires noncurrent versions after the retention window, removes leftover delete markers, aborts stale multipart uploads after 7 days |
| `aws_s3_bucket_policy` | Denies any non-HTTPS request. Allows `s3:GetObject` to CloudFront only for the given distribution ARN |

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `customer_name` | string | required | Lowercase letters, numbers, single hyphens, 40 characters or fewer |
| `environment` | string | required | `dev` or `prod` |
| `customer_cloudfront_distribution` | string | `null` | ARN of the one distribution allowed to read the bucket. `null` creates a bucket nothing can read |
| `noncurrent_version_retention_days` | number | `30` | Days a replaced or deleted version is kept (1 to 365). This is the S3 rollback window |
| `tags` | map(string) | `{}` | Extra tags, merged with `Customer` and `Environment` |

## Outputs

| Name | Description |
|---|---|
| `bucket_name` | Bucket name, used by the deployment workflow |
| `bucket_arn` | Bucket ARN, used to scope the deploy role |
| `bucket_regional_domain_name` | Regional S3 hostname, used as the CloudFront origin |
| `noncurrent_version_retention_days` | The retention window in effect |

## Example

```hcl
module "website_storage" {
  source = "../../modules/s3-static-site"

  customer_name                    = "acme-bakery"
  environment                      = "dev"
  customer_cloudfront_distribution = module.website_cdn.distribution_arn
}
```

## Things to know

- **The bucket and the distribution refer to each other.** The distribution needs the bucket's domain name, and the bucket policy needs the distribution's ARN. This is not a cycle, because the policy is a separate resource from the bucket: Terraform creates the bucket, then the distribution, then the policy.
- **`prevent_destroy` only stops Terraform.** A console or CLI deletion is stopped only by IAM.
- **A missing object returns 403, not 404.** CloudFront has `s3:GetObject` but not `s3:ListBucket`, so S3 will not confirm whether a key exists. The CloudFront module turns that into a 404 page.
- **Lifecycle expiry is permanent.** A version older than the retention window is gone. Lengthen the window before you need it, not after.
- **Site content is public by design**, so SSE-S3 is used instead of a KMS key. See "Accepted risks" in [docs/SECURITY.md](../../docs/SECURITY.md).

## Tests

```powershell
terraform -chdir=modules/s3-static-site init -backend=false
terraform -chdir=modules/s3-static-site test
```

Seven runs, no AWS access needed. They check the public access block, versioning, encryption, ownership controls, the two policy statements and the input validation.
