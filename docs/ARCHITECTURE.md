# BrinovaX Hosting — Architecture

> Status: Phase 0 decisions recorded. This document describes the intended architecture.
> Nothing here should be read as confirmation that a resource exists. See [PROGRESS.md](PROGRESS.md) for actual state.

## 1. Purpose

BrinovaX Hosting is an AWS-based website hosting platform. Customers have websites designed, hosted, managed, and updated through automated infrastructure. The platform is built with Terraform and deployed through GitHub Actions.

The MVP hosts **static websites and frontend applications deployable as static assets**. Dynamic workloads (server-side code, databases, backend APIs) are explicitly out of scope for the MVP and will be evaluated later.

## 2. Core Request Flow

```text
Website Visitor
    │
    ▼
DNS (customer's provider or Route 53)
    │
    ▼
Amazon CloudFront (HTTPS termination, caching, global edge delivery)
    │
    ▼
Origin Access Control (OAC) — SigV4-signed origin requests
    │
    ▼
Private Amazon S3 bucket (static assets, Block Public Access ON)
```

### Why this shape

| Component | Role | Why not the alternative |
|---|---|---|
| S3 | Durable, cheap object storage for static assets | EC2/containers add patching, scaling, and cost for zero benefit on static content |
| CloudFront | HTTPS, caching, edge delivery, custom domains | S3 static website hosting has no HTTPS on custom domains and requires a public bucket |
| OAC | Lets CloudFront read a private bucket | Public bucket exposes objects directly and bypasses caching, logging, and WAF; legacy OAI is deprecated |
| Bucket policy scoped to one distribution ARN | Prevents another distribution (even in another account) from reading the bucket | A policy allowing any CloudFront principal is too broad |

## 3. Identity and Access

### Deployment identities (GitHub Actions via OIDC)

GitHub Actions authenticates to AWS using **OpenID Connect federated with AWS STS**. No long-lived access keys are stored in GitHub.

Three IAM roles, each with its own trust policy and permissions policy:

| Role | Trust scope (intended) | Permissions (intended) |
|---|---|---|
| Terraform provisioning | Specific repo, specific branch / environment | Create and manage hosting infrastructure; read/write Terraform state |
| Dev website deploy | Specific repo, dev branch / `dev` environment | PutObject / DeleteObject / ListBucket on the **dev** bucket, CreateInvalidation on the **dev** distribution |
| Prod website deploy | Specific repo, `prod` environment only (approval-gated) | Same operations, scoped only to **prod** resources |

Key principles:

- **Trust policy** answers "who may assume this role." It must pin `aud` to `sts.amazonaws.com` and `sub` to the exact repository and environment/branch.
- **Permissions policy** answers "what may the role do once assumed." Scoped to specific resource ARNs, never `*` on S3 or CloudFront.
- Dev identities must have **zero** permissions on prod resources. Separation is enforced in IAM, not just by having separate buckets.

### Human access

Operated by the BrinovaX AWS account through a dedicated CLI profile. Root credentials are not used for day-to-day work.

## 4. Environment Separation

Each customer site has two independent environments:

| | Development | Production |
|---|---|---|
| S3 bucket | Private dev bucket | Private prod bucket |
| CloudFront | Dev distribution | Prod distribution |
| Hostname | Preview hostname | Customer-facing domain |
| Deploy role | Dev deploy role | Prod deploy role (approval-gated) |
| Terraform state | Separate state key / workspace | Separate state key / workspace |

Promotion from dev to prod requires passing tests and an approval gate. The approval button alone is **not** the security boundary; IAM trust conditions, repository protections, and workflow permissions must all enforce it. See [DECISIONS.md](DECISIONS.md).

## 5. Customer Isolation

Each customer eventually receives dedicated resources:

- Dedicated S3 bucket per environment.
- Dedicated CloudFront distribution per environment.
- Customer-specific deployment permissions.
- Independent Terraform state boundaries where appropriate.

A compromised or misconfigured deployment for one customer must not be able to touch another customer's assets.

## 6. Domains, DNS, and TLS

- CloudFront alternate domain names (CNAMEs) carry the customer hostname.
- TLS certificates come from **ACM in `us-east-1`** (a hard CloudFront requirement regardless of other regions in use).
- Certificates are **DNS-validated** so renewal is automatic.
- Two DNS models are supported:
  - **External DNS**: customer keeps their registrar and DNS provider and points records at CloudFront.
  - **Route 53 DNS**: customer keeps their registrar but delegates nameservers to a Route 53 hosted zone.
- Apex domains are a known constraint: a bare `example.com` cannot be a CNAME. Route 53 solves this with ALIAS records; external providers vary (ANAME/ALIAS/flattening support is not universal).
- The MVP uses a domain BrinovaX controls.

## 7. Terraform Layout

```text
bootstrap/                      # Creates the remote-state bucket; its own state migrated into that bucket (ADR-014)
modules/
└── s3-static-site/             # Reusable building blocks (Phase 7)
customers/
└── <customer>/
    ├── dev/                    # One root configuration per customer per environment
    └── prod/                   # State key: customers/<customer>/<env>/terraform.tfstate
```

Layout decision 2026-11-17: no `infrastructure/` prefix; the three folders live at the repository root.

### Remote state

- Dedicated S3 bucket, created by `bootstrap/`.
- Versioning, SSE encryption, Block Public Access, HTTPS-only bucket policy, least-privilege access, deletion safeguards.
- **State locking via S3 native lockfile** (`use_lockfile = true`). No DynamoDB table unless a specific compatibility requirement justifies it.
- The bootstrap configuration's own local state must be protected or migrated deliberately. It must never be deleted without a verified recovery plan.

## 8. CI/CD Overview

```text
git push ──► GitHub Actions
               ├── terraform fmt / validate / plan   (infra PRs)
               ├── frontend test + build
               ├── deploy to DEV   (OIDC → dev role → dev bucket → invalidate dev CF)
               ├── [approval gate + protections]
               └── deploy to PROD  (OIDC → prod role → prod bucket → invalidate prod CF)
                     └── post-deploy verification, rollback path
```

## 9. Observability and Cost (later phases)

- CloudFront and S3 access logging, CloudWatch alarms, AWS Budgets alerts.
- Cost model and thresholds in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).

## 10. Future Evolution

| Pressure | Likely change |
|---|---|
| Many customers | Reusable modules (Phase 7) → automated provisioning from validated onboarding input (Phase 8) |
| Dynamic sites | Add API Gateway + Lambda, or container services, behind the same CloudFront layer |
| Multi-account isolation | AWS Organizations with per-environment or per-customer accounts |
| Edge logic | CloudFront Functions / Lambda@Edge for redirects, headers, auth |

## Related Documents

- [MVP.md](MVP.md) — what the first shippable version includes and excludes
- [DECISIONS.md](DECISIONS.md) — architectural decision records
- [COST_MANAGEMENT.md](COST_MANAGEMENT.md) — budget, alerts, cost drivers
- [PROGRESS.md](PROGRESS.md) — phase tracking and verified state
