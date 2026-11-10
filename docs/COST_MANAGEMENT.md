# BrinovaX Hosting — Cost Management

> Status: Budget and thresholds decided in Phase 0. Budget alerts **not yet confirmed created** (Phase 1, Step 1.4).

## 1. Cost Philosophy

BrinovaX is intended to be a competitively priced hosting business. Cost efficiency is an architectural requirement, not an afterthought. Every paid resource must have a documented reason to exist.

Principles:

- Prefer serverless, pay-per-use services with zero idle cost.
- No always-on compute in the MVP.
- Alerts before surprises. Budgets do not enforce limits, so visibility is the control.
- Every cost decision is justified in [DECISIONS.md](DECISIONS.md) or here.

## 2. Development Budget

| Item | Value |
|---|---|
| Monthly budget | **$25 USD** |
| Alert 1 | $5 actual spend |
| Alert 2 | $10 actual spend |
| Alert 3 | $20 actual spend |
| Alert 4 | $25 forecasted spend |

These are planning thresholds, not estimates of expected cost. **AWS Budgets sends notifications; it does not stop spending.** Hard limits would require Budget Actions or automation, which are deferred until justified.

### Acceptance for Step 1.4

- Budget exists in the BrinovaX account.
- All four alert subscriptions target a monitored email address.
- The subscription email is confirmed (SNS or Budgets confirmation link accepted).
- Ideally, one alert is proven to fire using a temporarily low threshold.

## 3. Expected Cost Drivers (MVP)

| Service | Driver | MVP expectation | Notes |
|---|---|---|---|
| S3 storage | GB-month stored | Near zero for a small static site | Versioning on the state bucket grows slowly |
| S3 requests | PUT/GET counts | Near zero | Deploys are small; CloudFront absorbs reads via caching |
| CloudFront requests | HTTPS request count | Within Always Free tier for low traffic | Free tier: 10M requests/month, 1 TB transfer/month (verify current terms) |
| CloudFront data transfer | GB out to internet | Within free tier at MVP traffic | |
| CloudFront invalidations | Paths invalidated | First 1,000 paths/month free | Use versioned filenames to avoid invalidation costs; invalidate `/*` sparingly |
| Route 53 | Hosted zone + queries | ~$0.50/zone/month + per-query | One zone for the MVP domain |
| ACM | Public certificates | $0 | Free for use with CloudFront |
| AWS Budgets | Budgets | First two budgets free | |
| CloudWatch / logging | Log storage, metrics | Minimal | Enable only what is needed; set retention |
| GitHub Actions | Minutes | Free tier for public repos; limited minutes for private | Check plan |

Prices change. Verify against the AWS pricing pages before quoting customers.

## 4. Cost Traps to Avoid

- **Wildcard invalidations on every deploy.** Use content-hashed asset filenames so only `index.html` needs invalidation, or accept short TTLs on HTML.
- **Unbounded S3 versioning** on the state bucket without lifecycle rules for noncurrent versions.
- **Verbose CloudFront standard logging** to S3 with no lifecycle expiry.
- **Leaving test resources running.** Destroy experiments; Terraform makes this cheap.
- **Route 53 zones per experiment.** Each zone is billed monthly.
- **DynamoDB lock tables** we do not need (see ADR-005).
- **Overly granular CloudWatch alarms and custom metrics.**

## 5. Per-Customer Cost Model (to be developed)

Each customer adds, per environment:

- 1 S3 bucket (storage + requests)
- 1 CloudFront distribution (requests + transfer)
- DNS records (Route 53 queries if delegated)
- Share of logging and monitoring

Work to complete in later phases:

- [ ] Measure actual monthly cost of one dev + prod site pair.
- [ ] Define service tiers (storage quota, bandwidth quota, invalidation quota).
- [ ] Define customer quotas and what happens when exceeded.
- [ ] Calculate margin per tier.
- [ ] Evaluate whether per-customer cost allocation tags are needed for billing visibility.

## 6. Cost Visibility Tooling

| Tool | Use | Phase |
|---|---|---|
| AWS Budgets | Threshold alerts | Phase 1 |
| Cost Explorer | Monthly review, service breakdown | Phase 1 onward |
| Cost allocation tags (`Customer`, `Environment`, `Project`) | Attribute spend per customer | Phase 7-8 |
| Cost Anomaly Detection | Catch unexpected spikes | Phase 9 |

## 7. Monthly Review Checklist

- [ ] Compare actual spend against the $25 budget.
- [ ] Identify the top three cost line items.
- [ ] Confirm no orphaned resources (`terraform state list` vs. console).
- [ ] Confirm no unexpected invalidation charges.
- [ ] Record the month's total and notes in the cost log below.

## 8. Cost Log

| Month | Actual spend | Notes |
|---|---|---|
| Oct 2026 | TBD | Phase 1 in progress; no hosting resources yet |
