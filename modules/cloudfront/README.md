# cloudfront

A CloudFront distribution in front of a private S3 bucket, with an optional custom domain, certificate and DNS records.

Most callers should use [static-site-hosting](../static-site-hosting/README.md).

## What it creates

| Resource | When | Purpose |
|---|---|---|
| `aws_cloudfront_origin_access_control` | always | Signs every origin request with SigV4, so the bucket can stay private |
| `aws_cloudfront_distribution` | always | HTTPS delivery, caching and compression |
| `aws_acm_certificate` | custom domain | Certificate for the hostname, DNS-validated, `create_before_destroy` |
| `aws_route53_record` (validation) | custom domain | The CNAME that proves domain ownership to ACM |
| `aws_acm_certificate_validation` | custom domain | Waits until the certificate is issued before the distribution uses it |
| `aws_route53_record` (A and AAAA alias) | custom domain | Points the hostname at the distribution over IPv4 and IPv6 |

It also looks up two AWS managed policies by name: `Managed-CachingOptimized` and `Managed-SecurityHeadersPolicy`.

## Behaviour

- HTTP is redirected to HTTPS. Only `GET` and `HEAD` are allowed.
- Minimum TLS is `TLSv1.2_2021` when a custom domain is set. The default `*.cloudfront.net` certificate does not allow choosing a minimum version.
- HTTP/2 and HTTP/3, IPv6 and compression are on.
- The managed security headers policy adds HSTS, `X-Content-Type-Options`, `X-Frame-Options` and `Referrer-Policy` to every response.
- An origin 403 or 404 becomes `error_document_path` with status `error_response_code` (404 by default). The site must contain that page.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `customer_name` | string | required | Used in resource names and tags |
| `environment` | string | required | `dev` or `prod` |
| `bucket_regional_domain_name` | string | required | Regional domain name of the origin bucket |
| `default_root_object` | string | `"index.html"` | Object returned for `/` |
| `price_class` | string | `"PriceClass_100"` | `PriceClass_100`, `PriceClass_200` or `PriceClass_All` |
| `enable_security_headers` | bool | `true` | Attach the managed security headers policy |
| `error_document_path` | string | `"/error.html"` | Page returned with 404 for missing content. `null` passes origin errors through |
| `error_response_code` | number | `404` | Status sent with `error_document_path`. `200` is for a single-page app whose `error_document_path` is `/index.html` |
| `domain_name` | string | `null` | Custom hostname. `null` uses only the `*.cloudfront.net` name |
| `additional_domain_names` | list(string) | `[]` | Extra hostnames on the same distribution and certificate, in the same hosted zone as `domain_name` |
| `hosted_zone_id` | string | `null` | Route 53 zone that holds `domain_name`. Required with `domain_name` |
| `tags` | map(string) | `{}` | Extra tags |

## Outputs

| Name | Description |
|---|---|
| `distribution_id` | Used for cache invalidations |
| `distribution_arn` | Passed to the bucket module so the bucket policy allows only this distribution |
| `distribution_domain_name` | The `*.cloudfront.net` hostname |
| `site_hostname` | The custom domain when set, otherwise the `*.cloudfront.net` name |

## Things to know

- **The provider must be `us-east-1`.** CloudFront accepts ACM certificates only from that region. This module has no provider alias, so the calling root's AWS provider must use `us-east-1`.
- **Route 53 only.** The custom domain path assumes the hostname lives in a Route 53 zone in the same account. A customer who keeps DNS elsewhere needs the validation and CNAME records created by hand; see [docs/CUSTOMER_ONBOARDING.md](../../docs/CUSTOMER_ONBOARDING.md).
- **Subdirectory index pages are not rewritten.** `/about/` does not serve `/about/index.html`. Only the root object is automatic. A CloudFront Function would be needed for that.
- **Changes take minutes.** A distribution update deploys to every edge location before it is complete.
- **No access logging and no WAF.** Both are deliberate; see "Accepted risks" in [docs/SECURITY.md](../../docs/SECURITY.md).

## Tests

```powershell
terraform -chdir=modules/cloudfront init -backend=false
terraform -chdir=modules/cloudfront test
```

Ten runs with a mocked provider. They check the viewer protocol policy and TLS version, origin request signing, error responses, the resources created with and without a custom domain, and input validation.
