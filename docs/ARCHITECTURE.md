# BrinovaX Hosting — Architecture

> Last updated: 2026-12-23. This document describes what is built. Each section says whether a part is **live** (running in AWS), **in code** (written and tested offline, not yet applied), or **planned**. Evidence is in [TEST_RESULTS.md](TEST_RESULTS.md).

## 1. Purpose

BrinovaX Hosting is an AWS platform for hosting static websites: sites that can be delivered as files. Infrastructure is defined in Terraform. Website deployments run in GitHub Actions.

It hosts three sites today, each in a development and a production environment. Dynamic workloads (server-side code, databases) are out of scope.

## 2. Request flow (live)

```text
Website visitor
    │  DNS lookup
    ▼
Route 53        alias A and AAAA records for the hostname
    │
    ▼
CloudFront      HTTPS termination (ACM certificate), caching, compression
    │           redirects HTTP to HTTPS; GET and HEAD only
    ▼
Origin Access Control    every origin request signed with SigV4
    │
    ▼
Private S3 bucket        Block Public Access on; policy allows only this distribution
```

### Why this shape

| Component | Role | Why not the alternative |
|---|---|---|
| S3 | Durable, cheap object storage for the site's files | Servers or containers add patching, scaling and idle cost for no benefit on static content |
| CloudFront | HTTPS, caching, edge delivery, custom domains | S3 website hosting has no HTTPS on custom domains and needs a public bucket |
| OAC | Lets CloudFront read a private bucket | A public bucket exposes objects directly; the older Origin Access Identity is legacy |
| Bucket policy scoped to one distribution ARN | Stops any other distribution, in any account, from reading the bucket | Allowing the CloudFront service principal without a condition is too broad |

### Behaviours worth knowing

- **Missing pages.** CloudFront has `s3:GetObject` but not `s3:ListBucket`, so S3 answers 403 for a key that does not exist. CloudFront maps origin 403 and 404 to `/error.html` with status 404.
- **Security headers.** The AWS managed `SecurityHeadersPolicy` adds HSTS and related headers.
- **Caching.** The managed `CachingOptimized` policy. The deploy pipeline sets `Cache-Control: no-cache` on pages and a five-minute lifetime on assets, and invalidates the distribution on every deployment.
- **Protocols.** TLS 1.2 minimum, IPv6 on, HTTP/2 and HTTP/3.

## 3. Identity and access

### Deployment identities (live)

GitHub Actions authenticates with OpenID Connect. GitHub issues a short-lived token describing the job; AWS STS exchanges it for temporary credentials if the role's trust policy matches. No long-lived keys are stored in GitHub.

| Role | Trusts | May do |
|---|---|---|
| `brinovax-<customer>-dev-deploy` | The site repository's jobs that use the `dev` GitHub environment | List, read, write and delete objects in the **dev** bucket; create and read invalidations on the **dev** distribution |
| `brinovax-<customer>-prod-deploy` | The site repository's jobs that use the `prod` GitHub environment | The same, on **prod** resources only |
| `brinovax-terraform-plan` (**in code, not created**) | This repository's jobs that use the `terraform-plan` environment | Read state and resource configuration; hold the state lock. No changes. |

Two policies per role, answering two different questions:

- The **trust policy** says who may assume the role. It pins the token's audience to `sts.amazonaws.com` and its subject to one exact string, with `StringEquals`.
- The **permissions policy** says what the role may do. Every statement names specific ARNs.

The original design (ADR-007) included a Terraform provisioning role that could apply changes from CI. That was not built. Terraform is applied by the operator; see ADR-018.

### Human access (live, and a known weakness)

The operator uses an IAM user with administrator rights and long-lived access keys. MFA is enabled on the user, but the keys remain long-lived. This is the largest open risk in the system. See [SECURITY.md](SECURITY.md).

## 4. Environment separation (live)

| | Development | Production |
|---|---|---|
| S3 bucket | Its own | Its own |
| CloudFront distribution | Its own | Its own |
| Certificate and DNS records | `dev.portfolio.brinovax.com` | `portfolio.brinovax.com` |
| Deploy role | Trusts the `dev` environment | Trusts the `prod` environment |
| Terraform state | `customers/brandon_portfolio/dev/terraform.tfstate` | `customers/brandon_portfolio/prod/terraform.tfstate` |

Each root refuses variables meant for the other environment, and both roots call the same wrapper module, so the two can differ only in input values.

Shared between them: the AWS account, the state bucket, the hosted zone and the OIDC provider.

Promotion to production: the site workflow deploys to dev on every push to `main`. A manual run from `main` deploys to dev and then promotes the same build to prod. The gate is the workflow's own condition. GitHub-side enforcement (required reviewers, branch restrictions) is **not in place**, because the repository is private on a free plan. ADR-009 describes the intended boundary; it is not yet met.

## 5. Customer isolation (designed; one customer exists)

Each customer gets dedicated resources per environment: bucket, distribution, certificate, role and state file. Resource names carry the customer name. A deploy role names only its own bucket and distribution, so one customer's pipeline has no permission on another's resources.

This has been exercised three times: for the portfolio site, on 2026-12-24 for a second site that was moved from older hosting, and on 2026-12-25 for a third. The second site belongs to another owner and is managed by the maintainer. The third is the maintainer's own business site; it is a single-page app served on two hostnames, which needed two new module inputs (`additional_domain_names` and `error_response_code`).

## 6. Domains, DNS and TLS

- **Live:** ACM certificate in `us-east-1` (a CloudFront requirement), validated through a DNS record so renewal is automatic. Alias A and AAAA records in Route 53 point the hostname at the distribution.
- **Supported:** hostnames in a Route 53 hosted zone in this account, including a customer domain delegated to a new zone.
- **Not supported yet:** customers who keep DNS at another provider. ADR-011 intends this; the module needs a variant that outputs the records for the customer to create.
- Route 53 answers the DNS query only. Traffic goes from the visitor straight to CloudFront.

## 7. Terraform layout

```text
bootstrap/                         State bucket. Its own state lives in that bucket (ADR-014).
modules/
├── s3-static-site/                Bucket, protections, lifecycle, policy
├── cloudfront/                    Distribution, OAC, certificate, DNS
├── github-deploy-role/            Deployment role
├── github-terraform-plan-role/    Read-only CI role (in code)
└── static-site-hosting/           Wrapper: one complete environment
customers/<customer>/{dev,prod}/   One root configuration per customer per environment
platform/ci-roles/                 Root for account-level CI roles (in code, not applied)
templates/customer-environment/    Source for the generator
```

The live roots call the wrapper module. They were migrated from calling the three building-block modules directly, using `moved` blocks so existing resources kept their identity: 14 moves and nothing destroyed. The change was applied to dev and prod on 2026-12-08 and the `moved` blocks were removed on 2026-12-21, after which both plans report no changes.

### Remote state (live)

- One S3 bucket, created by `bootstrap/`, holding one object per root.
- Versioning, default encryption, Block Public Access, an HTTPS-only policy and `prevent_destroy`.
- Locking with the S3 native lock file (`use_lockfile = true`). No DynamoDB table.
- A lifecycle rule that expires old state versions after 90 days while always keeping the 10 newest.

## 8. CI/CD

### Infrastructure

```text
pull request ─► Terraform CI: fmt, validate, test, TFLint, Trivy      (no AWS access)
manual run on main      ─► read-only plan per environment             (needs the plan role)
apply ─► the operator, by hand
```

Terraform CI runs on pull requests and pushes to `main` that change Terraform files. The plan workflow is inactive until its role is created.

### Website

```text
push to main ─► build and link check ─► artifact
                   └─► deploy dev (OIDC ─► dev role) ─► invalidate ─► smoke test
manual run from main ─► the same, then promote the same artifact to prod ─► smoke test
manual run ─► roll back: rebuild a chosen commit, deploy, smoke test
```

## 9. Observability and cost

- **Live:** AWS Budgets with email alerts, set up by hand in the console and not managed by Terraform; CloudFront's default metrics.
- **Live:** a smoke test at the end of every deployment.
- **Not built:** uptime alerting, access logs. Options are in [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md); costs in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).

## 10. Future evolution

| Pressure | Likely change |
|---|---|
| More customers | Automate the GitHub side of onboarding (environments and variables from Terraform outputs) |
| Customers with external DNS | A module variant that outputs validation and CNAME records |
| Stronger isolation | AWS Organizations with separate accounts per environment or per customer |
| Dynamic sites | API Gateway and Lambda, or containers, behind the same CloudFront layer |
| Edge logic | CloudFront Functions for redirects and subdirectory index pages |

## Related documents

- [../README.md](../README.md) — overview
- [DECISIONS.md](DECISIONS.md) — architectural decision records
- [SECURITY.md](SECURITY.md) — controls, permission matrix and risks
