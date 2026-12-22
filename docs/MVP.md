# BrinovaX Hosting — MVP Definition

> Status as of 2026-12-06: the site is live in both environments. Of the nine acceptance criteria, some are met with evidence and some are not. See section 4. The MVP is **not** complete.

## 1. MVP Goal

Serve **one static website**, owned by BrinovaX, over HTTPS on a custom domain, from a private S3 bucket behind CloudFront, with infrastructure fully managed by Terraform and deployments fully automated by GitHub Actions, across separate development and production environments.

If that works end to end, the platform pattern is proven and can be modularized for customers.

## 2. In Scope

### Infrastructure (Terraform)
- Remote-state S3 bucket with versioning, encryption, Block Public Access, HTTPS-only policy, and native S3 lockfile locking.
- One private S3 bucket per environment (dev, prod).
- One CloudFront distribution per environment using Origin Access Control.
- Bucket policies restricting reads to the matching distribution ARN.
- ACM certificate in `us-east-1`, DNS-validated.
- DNS records for the preview hostname (dev) and the customer-facing hostname (prod), on a domain BrinovaX controls.

### Identity
- GitHub Actions OIDC provider in AWS.
- Three IAM roles: Terraform provisioning, dev deploy, prod deploy.
- Trust policies pinned to the repository and environment.
- Permissions policies scoped to specific resource ARNs.

### CI/CD (GitHub Actions)
- `terraform fmt`, `validate`, and `plan` on infrastructure pull requests.
- Frontend test and build.
- Automatic deployment to dev.
- Approval-gated deployment to prod, backed by IAM and repository protections.
- Cache invalidation after deploy.
- Post-deployment verification (HTTP status, content check).
- Documented rollback procedure.

### Operations
- AWS Budgets alerts at the thresholds in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).
- Documentation of architecture, decisions, cost, and progress.

## 3. Out of Scope for MVP

| Excluded | Reason | Revisit in |
|---|---|---|
| Dynamic / server-side applications, databases | Needs compute and data services; static-first proves the pattern cheaply | Post-Phase 10 |
| Customer portal | Requires auth, backend, and billing | Phase 10 |
| Billing and subscriptions | Business layer, not infrastructure | Phase 10 |
| Automated customer onboarding | Needs modules first | Phase 7-8 |
| Multiple customers | Single BrinovaX site proves the pattern | Phase 8 |
| Multi-account AWS Organizations | Added complexity before it is needed | Phase 9+ |
| WAF, Shield Advanced | Cost; evaluate against real threat model | Phase 9 |
| External-registrar customer domains | MVP uses a domain we control | Phase 4 design, Phase 8 delivery |

## 4. Acceptance Criteria

The MVP is complete when **all** of the following are demonstrated, not assumed. Status as of 2026-12-06; evidence in [TEST_RESULTS.md](TEST_RESULTS.md).

| # | Criterion | Status | Evidence or gap |
|---|---|---|---|
| 1 | `curl -I https://<dev-host>` and `https://<prod-host>` return `200` with a valid certificate. | **Met** | Smoke test on both sites |
| 2 | Direct access to any S3 object URL returns `403`. | **Met** | Anonymous request to each bucket returns 403 |
| 3 | The dev deploy role cannot write to the prod bucket or invalidate the prod distribution (verified by a failing test, not by reading the policy). | **Met** | IAM policy simulation shows an implicit deny (52 checks). On 2026-12-22 the isolation workflow used the real dev role and AWS refused both the write to the prod bucket and the prod invalidation with `AccessDenied`. |
| 4 | A workflow run from an unauthorized branch or without approval cannot deploy to prod. | **Not met, accepted** | No GitHub-side enforcement exists on a free private repository. A branch workflow that declares the `prod` environment would be given the prod role. The maintainer accepted this on 2026-12-07 for a single-maintainer project (ADR-009). |
| 5 | Terraform state is stored remotely, encrypted, versioned, and a concurrent `terraform apply` is blocked by the lockfile. | **Met** | Remote, encrypted and versioned are confirmed by read-only checks. Run by the maintainer on 2026-12-22 on dev: `apply` held at its prompt, a second `plan` was refused. Result reported by the maintainer; the terminal output was not captured. |
| 6 | A commit to the dev branch results in an automated dev deployment with no manual steps. | **Met** | A push to `main` builds, deploys dev and smoke tests it. Runs on 2026-12-08 and 2026-12-22 succeeded. |
| 7 | A production deployment can be rolled back to the previous version using the documented procedure. | **Partly met** | On 2026-12-22 the rollback workflow restored dev to the previous release and back, 49 seconds each, confirmed by the smoke test. The same workflow serves prod, but a prod rollback has not been exercised. |
| 8 | Budget alerts are confirmed to fire (test with a low temporary threshold or confirm the subscription email). | **Not met** | Budgets exist and their alerts were pointed at the maintainer's current mailbox on 2026-12-21. Receipt of an alert email has not been confirmed. |
| 9 | All of the above are documented, and the maintainer can explain each design decision without reference material. | **Partly met** | Documented. The explanation part is for the maintainer to demonstrate; [INTERVIEW_PREPARATION.md](INTERVIEW_PREPARATION.md) is the study guide. |

What closes each gap is in [BRANDON_ACTION_CHECKLIST.md](../BRANDON_ACTION_CHECKLIST.md).

### Scope delivered differently from the plan

- **Three IAM roles** became two deploy roles plus a read-only plan role that is written but not created. Terraform is applied by the operator (ADR-018).
- **`terraform plan` on pull requests** became format, validate, test, lint and scan on pull requests, with plans run separately from `main`, so unmerged code never receives AWS credentials.

## 5. Non-Goals

- Speed of delivery over understanding. The maintainer must be able to rebuild this independently.
- Feature completeness over security. Least privilege is enforced from the first resource.
