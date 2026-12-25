# static-site-hosting

One hosted website environment: a private bucket, a CloudFront distribution in front of it, and the IAM role its deployment workflow assumes.

A root configuration calls this once per customer per environment. Because the wiring lives here, dev and prod cannot differ in structure, only in input values.

## What it composes

```text
static-site-hosting
├── module.website_storage  ->  ../s3-static-site
├── module.website_cdn      ->  ../cloudfront
└── module.github_deploy    ->  ../github-deploy-role
```

- The bucket's regional domain name becomes the distribution's origin.
- The distribution's ARN goes into the bucket policy, so only that distribution can read the bucket.
- The bucket ARN and distribution ARN scope the deploy role.
- The role is named `brinovax-<customer>-<environment>-deploy`.
- Every resource is tagged `ManagedBy`, `Project`, `Customer` and `Environment`.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `customer_name` | string | required | Used in every resource name. Lowercase letters, numbers, single hyphens |
| `environment` | string | required | `dev` or `prod` |
| `github_oidc_provider_arn` | string | required | ARN of the GitHub OIDC provider in the account |
| `github_oidc_subject` | string | required | Exact `sub` claim of the one context allowed to deploy this environment |
| `domain_name` | string | `null` | Custom hostname. `null` uses only the `*.cloudfront.net` name |
| `additional_domain_names` | list(string) | `[]` | Extra hostnames on the same distribution and certificate, in the same hosted zone as `domain_name` |
| `hosted_zone_id` | string | `null` | Route 53 zone that holds `domain_name` |
| `allow_delete_objects` | bool | `true` | Lets the deploy role delete objects, which `aws s3 sync --delete` needs |
| `noncurrent_version_retention_days` | number | `30` | Days old object versions are kept |
| `price_class` | string | `"PriceClass_100"` | CloudFront price class |
| `enable_security_headers` | bool | `true` | Attach the managed security headers policy |
| `error_document_path` | string | `"/error.html"` | Page returned with 404 for missing content |
| `error_response_code` | number | `404` | Status sent with `error_document_path`. `200` is for a single-page app whose `error_document_path` is `/index.html` |
| `tags` | map(string) | `{}` | Extra tags for every resource |

## Outputs

The first four are the values the website repository's GitHub environment needs.

| Name | GitHub environment variable | Description |
|---|---|---|
| `bucket_name` | `S3_BUCKET` | Bucket the workflow uploads into |
| `distribution_id` | `CLOUDFRONT_DISTRIBUTION_ID` | Distribution to invalidate |
| `site_url` | `WEBSITE_URL` | URL to open and smoke test |
| `deploy_role_arn` | `AWS_ROLE_ARN` | Role the workflow assumes |
| `bucket_arn`, `distribution_arn` | | ARNs |
| `distribution_domain_name` | | Target for DNS records kept at an external provider |
| `site_hostname`, `deploy_role_name` | | Names |

## Example

```hcl
module "site" {
  source = "../../../modules/static-site-hosting"

  customer_name = "acme-bakery"
  environment   = "prod"

  domain_name    = "www.acmebakery.com"
  hosted_zone_id = var.zone_id

  github_oidc_provider_arn = var.github_oidc_provider_arn
  github_oidc_subject      = var.github_oidc_subject
}
```

Do not write a new root by hand. [scripts/New-CustomerConfig.ps1](../../scripts/New-CustomerConfig.ps1) generates both environments from a template.

## Things to know

- **The calling provider must be `us-east-1`**, because of the ACM certificate.
- **Existing environments were moved into this module without recreating anything.** The roots contain `moved` blocks that map the old addresses (`module.website_storage` and so on) to `module.site.module.*`. Once both environments have been applied, the blocks can be removed.
- **The module creates no state backend and no OIDC provider.** Both already exist in the account.

## Tests

```powershell
terraform -chdir=modules/static-site-hosting init -backend=false
terraform -chdir=modules/static-site-hosting test
```

Four runs with a mocked provider. They check that names and outputs follow the platform convention, and that a subject belonging to the other environment, or a branch-based subject, is rejected.
