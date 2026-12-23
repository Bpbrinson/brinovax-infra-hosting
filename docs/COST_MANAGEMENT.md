# BrinovaX Hosting — Cost Management

> Last updated: 2026-12-06. Figures marked **observed** were read from the AWS account on that date. Figures marked **estimate** come from AWS list prices and have not been measured against a bill. Prices change; confirm on the AWS pricing pages before quoting anyone.

## 1. Cost philosophy

BrinovaX is intended to be a competitively priced hosting business. Cost efficiency is an architectural requirement, not an afterthought. Every paid resource must have a documented reason to exist.

- Prefer serverless, pay-per-use services with zero idle cost.
- No always-on compute.
- Alerts before surprises. Budgets do not enforce limits, so visibility is the control.
- No paid service is added without an estimate and a decision.

## 2. What the account shows today (observed)

| Item | Value |
|---|---|
| Month-to-date spend, whole account, 2026-12-06 | $4.05 |
| Budget "My Monthly Cost Budget" | $20 a month. Alerts at 85% and 100% actual, 100% forecast. Has an email subscriber. |
| Budget "brinovax-brinovax-budget-dev" | $15 a month, filtered by cost allocation tags. Alerts at 100% actual, 80% forecast. Has an email subscriber. |
| Hosted zones in the account | 3 (this platform uses one) |

Important limits on these numbers:

- **The $4.05 is the whole account**, not this platform. The account also holds older resources this repository does not manage. The platform's own share has not been separated out.
- **ADR-013 now describes these two budgets.** It was corrected on 2026-12-21; it previously described a single $25 budget that never existed.
- **Alert delivery is unconfirmed.** Nobody has checked that the emails arrive.

## 3. What this platform costs (estimate)

For one website with a dev and a prod environment, at low traffic:

| Service | What is billed | Estimate | Notes |
|---|---|---|---|
| S3 storage | GB stored per month, including old versions | Under $0.01 | The site is a few hundred kilobytes. About $0.023 per GB-month. |
| S3 requests | Uploads and lists during deployments; reads by CloudFront on cache misses | Under $0.01 | |
| CloudFront | Requests and data transfer out | $0 while inside the free allowance | The always-free allowance (1 TB transfer and 10 million requests a month) is **per account**, shared by every site. |
| CloudFront invalidations | Paths invalidated | $0 | First 1,000 paths a month are free. `/*` counts as one path. |
| ACM certificates | | $0 | Public certificates are free. |
| Route 53 hosted zone | Per zone per month | $0.50 | One zone serves both environments. Alias queries to CloudFront are free. |
| IAM, OIDC, STS | | $0 | |
| Terraform state bucket | Storage and requests | Under $0.01 | Shared by all environments. |
| AWS Budgets | | $0 | The first two budgets are free. |
| GitHub Actions | Minutes on private repositories | $0 within the plan's included minutes | A deployment takes a few minutes. Public repositories are not metered. |

**Estimated total for the platform as built: about $0.50 a month**, almost all of it the hosted zone. This is an estimate, not a measurement. To measure it, activate the cost allocation tags below and read one full month.

### Marginal cost of another customer (estimate)

| Case | Added monthly cost |
|---|---|
| Hostname under a zone you already host | A few cents: storage and requests |
| Customer domain delegated to a new hosted zone | About $0.50 plus a few cents |
| A site with real traffic | CloudFront usage beyond the shared free allowance: roughly $0.085 per GB and $0.01 per 10,000 HTTPS requests in the cheapest price class |

Not counted: your time, GitHub plan fees, and any optional service from section 5.

## 4. Cost controls built into the design

| Control | Where | Effect |
|---|---|---|
| No compute, no database, no NAT, no load balancer | Architecture | Idle cost is near zero |
| `PriceClass_100` | [modules/cloudfront/variables.tf](../modules/cloudfront/variables.tf) | Cheapest edge locations (North America and Europe). Visitors elsewhere are still served, from a farther edge. |
| Lifecycle expiry of old versions | [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf), [bootstrap/main.tf](../bootstrap/main.tf) | Storage stays flat instead of growing with every deployment. **Not applied yet.** On 2026-12-06 the buckets held 64, 29 and 68 old versions. |
| S3 native state locking | all backends | No DynamoDB table |
| One wildcard invalidation per deployment | site deploy action | Stays far inside the free 1,000 paths |
| Managed cache policy and compression | CloudFront module | Fewer origin requests and less transfer |
| Tags `Project`, `Customer`, `Environment`, `ManagedBy` on every resource | [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf) | Makes per-customer cost reporting possible once the tags are activated |

## 5. Optional services and what they would cost (estimate)

None of these is deployed. Each needs a decision first.

| Service | Purpose | Approximate cost |
|---|---|---|
| CloudWatch alarm on CloudFront error rate | Know when a site is failing | About $0.10 per alarm per month |
| Route 53 health check | Know when a site is unreachable | About $0.50 to $2.75 per check per month, depending on options |
| CloudFront standard access logs to S3 | Investigation and traffic records | Storage only; cents at low traffic |
| AWS WAF web ACL | Filtering and rate limiting | About $5 per web ACL per month, plus $1 per rule, plus requests |
| KMS customer-managed key | Key control for bucket encryption | $1 per key per month, plus requests |
| Cost Anomaly Detection | Alert on unusual spend | Free |
| Cost allocation tag activation | Break the bill down by `Customer` and `Environment` | Free. Tags appear in Cost Explorer about a day after activation and are not retroactive. |
| State bucket replication to a second region | Protect Terraform state | Cents |

AWS also offers flat-rate CloudFront pricing plans. They were not evaluated here.

## 6. Cost traps to avoid

- **Hosted zones left behind.** Each is $0.50 a month whether used or not. The account has three.
- **Old resources nobody owns.** The account contains buckets, distributions and certificates from earlier work. Unused distributions cost nothing idle, but unused zones and stored data do (checklist P3-3).
- **Unbounded versioning.** Fixed: lifecycle rules now expire old versions.
- **Access logs without a lifecycle rule.** If logging is ever turned on, expire the logs.
- **Per-file invalidations in a loop.** Each path counts. Keep the single `/*`.
- **Cost Explorer API calls.** The console is free; the API is billed per request.
- **An open API endpoint.** The contact form's API Gateway endpoint is public and outside this repository. Abuse of it would show up on the bill.

## 7. Monthly review checklist

- [ ] Compare actual spend with the budget.
- [ ] Identify the top three line items in Cost Explorer.
- [ ] Confirm nothing exists that Terraform does not know about (`terraform plan` shows no changes; nothing new in the console with a `brinovax-` name).
- [ ] Confirm no unexpected CloudFront or Route 53 charges.
- [ ] Record the month in the log below.

## 8. Cost log

Account-wide totals. The platform's own share is not yet separable.

| Month | Actual spend | Notes |
|---|---|---|
| Dec 2026 (to the 6th) | $4.05 | Whole account, including resources outside this repository |
