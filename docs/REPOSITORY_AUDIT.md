# Repository Audit

Audit date: 2026-12-06. Scope: this repository (`brinovax-infra-hosting`), the site repository (`brinovax-portfolio-site`), the live AWS resources both manage, and the GitHub settings of both repositories. Live AWS and GitHub were inspected with read-only commands only.

**Update, later on 2026-12-06:** this audit is a record of what was found at the time. Since then the maintainer made this repository public (the site repository remains private), enabled MFA on the root user and removed the root access keys, corrected the dev `WEBSITE_URL` variable, and supplied `resume.pdf`. Both branches were pushed. Current status of every item is in [COMPLETION_REPORT.md](COMPLETION_REPORT.md) and the [checklist](../BRANDON_ACTION_CHECKLIST.md).

Every finding below was observed directly. Where something could not be checked, it says so.

## How to read this

- **Severity** is about consequence if left alone: High (a security boundary or data is at risk), Medium (a real weakness or likely operational failure), Low (hygiene), Info (worth knowing, no action needed).
- **Status** is one of:
  - *Fixed in code*: changed on the `feat/platform-hardening` branch (or `feat/deploy-hardening` in the site repo) and covered by an offline test. Nothing is committed or applied yet.
  - *Fixed in code, needs apply*: as above, and it only takes effect after `terraform apply`.
  - *Needs Brandon*: cannot be resolved without a decision, a credential, an approval or a GitHub/AWS setting change. Each has a task in [BRANDON_ACTION_CHECKLIST.md](../BRANDON_ACTION_CHECKLIST.md).
  - *Accepted*: a deliberate trade-off, recorded in [SECURITY.md](SECURITY.md) or [DECISIONS.md](DECISIONS.md).

## What was already sound

These were verified, not assumed (evidence in [TEST_RESULTS.md](TEST_RESULTS.md)):

- Both site buckets and the state bucket are private: all four Block Public Access settings on, versioning on, default encryption on, HTTPS-only bucket policy. An anonymous request straight to S3 returns 403.
- Each site bucket policy allows `s3:GetObject` to the CloudFront service principal only when `AWS:SourceArn` is that environment's own distribution.
- Each distribution uses Origin Access Control with SigV4 signing always on, redirects HTTP to HTTPS, and uses TLS 1.2 or later.
- GitHub Actions authenticates with OIDC. There are no AWS access keys in either repository, their history, or their GitHub secrets.
- Each deploy role trusts one exact OIDC subject (`StringEquals`, with the audience pinned) and can act only on its own bucket and distribution.
- Dev and prod have separate state files in a locked, versioned backend. `terraform plan` showed no drift in bootstrap, dev or prod before any change was made.
- No secrets were found in the working tree or the Git history of either repository.

## Findings

### Security

| ID | Severity | Finding | Files / location | Remediation | Status |
|---|---|---|---|---|---|
| SEC-1 | High | The production gate is weaker than ADR-009 describes. Both repositories are private on the GitHub Free plan, so environment protection rules (required reviewers, deployment branch policy) and branch protection are unavailable. The `prod` environment has none. The prod role trusts the subject `...:environment:prod`, which carries no branch. Any workflow on any branch that declares `environment: prod` would be given the prod role. Today the only gate is that the workflow file says "manual run from main". Anyone with write access to the site repository can change that file on a branch. | GitHub settings of `brinovax-portfolio-site`; [modules/github-deploy-role/main.tf](../modules/github-deploy-role/main.tf) | One of: make the site repository public (protection rules become free), upgrade to GitHub Pro, or customise the OIDC subject to include the branch and tighten the trust policy. | Needs Brandon (P1-1) |
| SEC-2 | High | The operator identity is an IAM user in an `Admin` group with two active long-lived access keys and no MFA device. The account summary reports root MFA not enabled and root access keys present. All Terraform is applied with this user. | AWS IAM (account level) | Enable MFA on root and the user, delete root access keys, delete the older user key. Longer term, move to IAM Identity Center or an assumed role with MFA. | Needs Brandon (P0-1) |
| SEC-3 | Medium | No security response headers were sent (no HSTS, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`). | [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) | Attach the AWS managed `SecurityHeadersPolicy` to the default cache behaviour. | Fixed in code, needs apply |
| SEC-4 | Medium | ADR-007 describes three roles including a Terraform provisioning role. Only the two deploy roles exist. Terraform runs by hand with admin credentials (see SEC-2), and CI had no AWS identity for plans. | [docs/DECISIONS.md](DECISIONS.md) | A read-only plan role and its root configuration now exist in code. Apply stays manual by decision (ADR-018). | Fixed in code, needs apply (P1-6) |
| SEC-5 | Low | A request for a missing page returned 403 with an S3 XML error body. This is how a private bucket answers when the caller lacks `s3:ListBucket`, and it tells a visitor the origin is S3. | [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) | Map origin 403 and 404 to `/error.html` with status 404. | Fixed in code, needs apply |
| SEC-6 | Low | Bucket object ownership was not declared, so a later change to enable ACLs would not show as drift. | [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf), [bootstrap/main.tf](../bootstrap/main.tf) | Declare `BucketOwnerEnforced`. | Fixed in code, needs apply |
| SEC-7 | Low | The tracked `terraform.tfvars` files contain the AWS account ID, hosted zone ID and GitHub repository IDs, and the account ID appears in Git history. None of these is a credential, but they are detail an attacker would otherwise have to discover. | `bootstrap/terraform.tfvars`, `customers/brandon_portfolio/*/terraform.tfvars` | Decide before the repository is made public: accept, or untrack and rewrite history. History rewriting is not something to do without your approval. | Needs Brandon (P2-1) |
| SEC-8 | Low | Workflow actions were referenced by moving tags (`@v5`). A tag can be repointed by whoever controls the action. | Site repo `.github/workflows/deploy.yml` | Pin every action to a full commit SHA with the version in a comment. | Fixed in code |
| SEC-9 | Low | The site deploy workflow granted `id-token: write` to the whole workflow. | Site repo `.github/workflows/deploy.yml` | Default to `contents: read`; grant `id-token: write` only on the jobs that deploy. | Fixed in code |
| SEC-10 | Info | Trivy reports three finding types: no CloudFront access logging, no WAF, SSE-S3 instead of a customer-managed KMS key. | [.trivyignore](../.trivyignore) | Accepted with reasons; see "Accepted risks" in [SECURITY.md](SECURITY.md). | Accepted |
| SEC-11 | Info | The site's contact form posts to a public API Gateway endpoint that is not managed by this repository. Its throttling, validation and cost exposure were not audited. | Site repo `main.js` | Out of scope here. Worth a separate look, because an open endpoint can be abused. | Not assessed |

### Terraform

| ID | Severity | Finding | Files | Remediation | Status |
|---|---|---|---|---|---|
| TF-1 | Medium | Dev and prod each wired the three modules by hand, so the two environments could drift apart in structure. | `customers/brandon_portfolio/{dev,prod}/main.tf` | New wrapper module [modules/static-site-hosting](../modules/static-site-hosting/README.md). `moved` blocks keep every existing resource; the plan shows 14 moves and no destroy. | Fixed in code, needs apply |
| TF-2 | Medium | Versioned buckets had no lifecycle rule. Observed on 2026-12-06: dev 64 noncurrent versions, prod 29, state bucket 68, growing with every deployment and every apply. | [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf), [bootstrap/main.tf](../bootstrap/main.tf) | Expire noncurrent versions after 30 days (sites) or 90 days while always keeping the 10 newest (state). | Fixed in code, needs apply. This permanently deletes old versions over time; see P0-4. |
| TF-3 | Low | Inputs had little validation. A wrong `environment` value or OIDC subject in a tfvars file would have been accepted. | module and root `variables.tf` | Validation on names, ARNs, price class, retention, and a cross-check that the OIDC subject ends with `:environment:<this environment>`. | Fixed in code |
| TF-4 | Low | No automated tests. | all modules | 36 `terraform test` runs across 7 test files. They run offline. | Fixed in code |
| TF-5 | Low | An unused `data "aws_route53_zone"` in each root; `modules/github-deploy-role` had no `required_version`. | roots, [modules/github-deploy-role/providers.tf](../modules/github-deploy-role/providers.tf) | Removed; added. | Fixed in code |
| TF-6 | Low | No example variable files, so a new environment had to be reverse-engineered from a live one. | roots | `terraform.tfvars.example` in each root and in the customer template. | Fixed in code |
| TF-7 | Info | The bootstrap provider uses the tag values `terraform` / `Brinovax`; the customer roots use `Terraform` / `BrinovaX`. Aligning them makes the state bucket policy show as "known after apply" in the plan, so it was left alone. | [bootstrap/providers.tf](../bootstrap/providers.tf) | Cosmetic. Change it in its own apply if wanted. | Accepted |
| TF-8 | Info | No linting or security scanning. | repo root | TFLint with the AWS ruleset ([.tflint.hcl](../.tflint.hcl)) and Trivy. Both pass. | Fixed in code |

### CI/CD

| ID | Severity | Finding | Files | Remediation | Status |
|---|---|---|---|---|---|
| CI-1 | Medium | This repository had no CI at all. A Terraform change could reach `main` unformatted, invalid or untested. | [.github/workflows](../.github/workflows) | `terraform-ci.yml`: format, validate, test, TFLint, Trivy, with no AWS access. | Fixed in code; not yet run on GitHub |
| CI-2 | Medium | The site workflow deployed the repository folder as-is, with no validation and no check afterwards. Production was uploaded from a second checkout, not from what dev had verified. | Site repo `.github/workflows/deploy.yml` | Build once into an artifact, deploy it to dev, smoke test, then promote the same artifact to prod. | Fixed in code; not yet run on GitHub |
| CI-3 | Medium | HTML was uploaded with no `Cache-Control` header. Browsers kept an old `style.css` against new HTML; this caused the broken layout seen on the live site in December. | Site repo deploy action | Pages are uploaded `no-cache`, assets `max-age=300`, and asset URLs carry a `?v=` version. | Fixed in code |
| CI-4 | Medium | The GitHub `dev` environment variable `WEBSITE_URL` is `https://dev.portfolio.com`, which is not the dev site. Nothing used it before; the new smoke test does, and will fail until it is corrected. | GitHub settings, site repo | Set it to `https://dev.portfolio.brinovax.com`. | Needs Brandon (P0-2) |
| CI-5 | Medium | `index.html` links to `resume.pdf`, which is not in the site repository. The live link returns an error. The new build step fails on broken local links, so the next deployment will stop here. | Site repo | Add the PDF, or remove the link. | Needs Brandon (P0-3) |
| CI-6 | Low | No rollback procedure. | Site repo `.github/workflows/rollback.yml` | Manual workflow that redeploys a chosen commit. | Fixed in code; untested |
| CI-7 | Info | No plan in CI and no drift detection. | [.github/workflows/terraform-plan.yml](../.github/workflows/terraform-plan.yml) | Manual and weekly read-only plan. Skips itself until the plan role exists. | Fixed in code; inactive until P1-6 |

### Documentation

| ID | Severity | Finding | Remediation | Status |
|---|---|---|---|---|
| DOC-1 | Medium | No root README. | Written. | Fixed |
| DOC-2 | Medium | `PROGRESS.md` said Phases 2 to 7 were "Planned" although the resources are live. `ARCHITECTURE.md` described intent only. | Both updated to match what exists. | Fixed |
| DOC-3 | Low | `modules/s3-static-site/README.md` was empty; other modules had none. | README for each module. | Fixed |
| DOC-4 | Low | ADR-013 says a $25 budget with four alerts. The account has a $20 budget and a $15 budget with different thresholds. | Decide which is right, then change the budget or the ADR. | Needs Brandon (P1-5) |
| DOC-5 | Low | No runbook, disaster recovery, security or onboarding documentation. | Written. | Fixed |

### Operations and cost

| ID | Severity | Finding | Remediation | Status |
|---|---|---|---|---|
| OPS-1 | Medium | No alerting on the platform's distributions was found in this repository. The account has four CloudWatch alarms that were not created here and were not inspected. | Options and their costs are in [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md). None was deployed, because each one is a paid or account-level change. | Needs Brandon (P3-2) |
| OPS-2 | Medium | State locking has never been tested with two concurrent runs (open since PROGRESS step 1.7). | A safe test is described in P1-4. | Needs Brandon |
| OPS-3 | Low | The account holds many resources that this repository does not manage: older buckets, distributions, roles, three hosted zones and unused certificates. Each hosted zone costs $0.50 a month. | Review and remove what is no longer needed. Not touched during this work. | Needs Brandon (P3-3) |
| OPS-4 | Info | Budget alert email delivery has not been confirmed. | Confirm in the Budgets console. | Needs Brandon (P1-5) |

## What was not audited

- The legacy resources in OPS-3 and the contact form backend in SEC-11.
- GitHub account security (2FA, personal access tokens, SSH keys).
- CloudTrail configuration and whether account activity is being logged.
- The four existing CloudWatch alarms.
- Anything requiring write access, a live deployment or a production change.
