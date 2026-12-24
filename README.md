# BrinovaX Hosting Platform

Secure static website hosting on AWS, built with Terraform and GitHub Actions.

**Live site:** https://portfolio.brinovax.com · **Technical case study:** https://portfolio.brinovax.com/case-study.html

## At a glance

**What it does.** It hosts a static website from a private S3 bucket behind CloudFront, over HTTPS on a custom domain, in separate development and production environments. Every AWS resource is defined in Terraform. Website updates are deployed by GitHub Actions, which holds no AWS access keys.

**The problem it solves.** A small business wants a website on its own domain that is served over HTTPS, costs little while nobody is visiting, and is safe to update. A public S3 bucket, a virtual server, or deploy keys stored in a CI system each give one of those up.

| | |
|---|---|
| **Architecture** | Route 53 points the domain at CloudFront. CloudFront serves the site over HTTPS with an ACM certificate and reads a private S3 bucket through Origin Access Control. Each environment has its own copy. |
| **Technologies** | Terraform, Amazon S3, CloudFront, ACM, Route 53, IAM, GitHub Actions with OIDC, Bash |
| **Security** | No public bucket access, a bucket policy limited to one distribution, HTTPS only, managed security headers, no AWS keys stored in GitHub, and one deploy role per environment limited to one bucket and one distribution |
| **Automation** | Website: build once, deploy to development, smoke test, then promote the same build to production. Terraform: checked in CI when infrastructure files change, then planned and applied by hand. |
| **Deployed and tested** | Two sites are live in development and production: the maintainer's own portfolio, and a second site that belongs to another owner and is managed and updated by the maintainer. 36 Terraform tests, 35 live configuration checks, 52 IAM policy simulations, and a live test in which the development role was refused on production. Rollback was tested on development only. |

It has not hosted a paying customer. A second site's configuration was generated and validated offline, but no second site has been deployed. What was tested, and what was not, is in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md). Open risks are in [docs/SECURITY.md](docs/SECURITY.md).

**How it was built.** I led the architecture and implementation of this AWS hosting platform, made the infrastructure decisions documented in [docs/DECISIONS.md](docs/DECISIONS.md), reviewed Terraform plans, performed infrastructure deployments, and maintain both environments. I used AI coding assistance to develop and review portions of the Terraform configuration, automated tests, GitHub Actions workflows, and documentation. I remain responsible for understanding, validating, and operating the infrastructure.

> **Status, 2026-12-23.** Both environments run on this code. The hardening changes (security headers, error pages, version expiry, a module refactor, CI) were applied between 2026-12-06 and 2026-12-08, and the workflows have run on GitHub. [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md) records what was tested and what was not.

## 1. The problem

A small business wants a website that is served over HTTPS on its own domain, cheap to run, and safe to update. The usual shortcuts each give something up: a public S3 bucket exposes the origin, a virtual server needs patching and costs money while idle, and deploy keys stored in a CI system are a standing credential waiting to leak.

This platform is one repeatable pattern that avoids those trade-offs, with every resource defined in code and every website deployment automated. Terraform changes are applied by hand.

## 2. Live sites

| Environment | URL |
|---|---|
| Production | https://portfolio.brinovax.com |
| Development | https://dev.portfolio.brinovax.com |

The website's own source lives in a separate repository, `brinovax-portfolio-site`.

## 3. Architecture

```mermaid
flowchart LR
    visitor([Visitor])

    subgraph aws[AWS account]
        r53[Route 53<br/>alias A / AAAA]
        acm[ACM certificate<br/>us-east-1, DNS-validated]
        cf[CloudFront distribution<br/>HTTPS, caching, security headers]
        oac{{Origin Access Control<br/>SigV4}}
        s3[(Private S3 bucket<br/>versioned, encrypted)]
        role[IAM deploy role<br/>one per environment]
        state[(Terraform state bucket<br/>versioned, locked)]
    end

    subgraph gh[GitHub]
        site[Site repository<br/>build, deploy, smoke test]
        infra[This repository<br/>Terraform + CI]
    end

    visitor -- DNS lookup --> r53
    visitor -- HTTPS --> cf
    r53 -. points to .-> cf
    acm -. certificate .-> cf
    cf --> oac --> s3
    site -- OIDC token --> role
    role -- upload files --> s3
    role -- invalidate cache --> cf
    infra -- terraform plan / apply<br/>run by the operator --> state
```

The same set of resources exists twice, once for dev and once for prod. Nothing is shared between them except the AWS account, the DNS zone, the OIDC provider and the state bucket (each environment has its own state file).

Request path: the visitor resolves the hostname in Route 53, connects to CloudFront over HTTPS, and CloudFront fetches from S3 using a signed request. The bucket refuses everything else.

More detail: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## 4. Technologies

| Area | Used |
|---|---|
| Infrastructure as code | Terraform 1.11+ (AWS provider 6.x), S3 backend with native locking, `terraform test` |
| AWS | S3, CloudFront, Origin Access Control, ACM, Route 53, IAM, STS. AWS Budgets alerts were set up by hand in the console, not in Terraform. |
| CI/CD | GitHub Actions, OIDC federation, composite actions, GitHub environments |
| Quality and security | `terraform fmt` / `validate` / `test`, TFLint, Trivy, IAM policy simulator |
| Scripting | Bash (tests, build, smoke test), PowerShell (customer generator) |

## 5. Key engineering capabilities

- **Private origin.** Public access is blocked on the bucket. The bucket policy allows reads only from the one CloudFront distribution in front of it.
- **Keyless deployment.** GitHub Actions exchanges a short-lived OIDC token for a role. No AWS access keys exist in GitHub.
- **Least privilege, per environment.** Each deploy role can write to one bucket and invalidate one distribution. The dev role cannot touch prod, verified by policy simulation and by a live test with real credentials.
- **Isolated, locked state.** One state file per environment in a versioned, encrypted bucket, with locking.
- **Build once, promote.** Production receives the exact artifact that passed the smoke test on dev.
- **Reusable.** One wrapper module defines an environment. A script generates a new customer's dev and prod configuration from a template.
- **Tested offline.** 36 Terraform test runs check policies and wiring without AWS credentials.

## 6. Repository structure

```text
.
├── bootstrap/                      Terraform state bucket (its own state lives in that bucket)
├── modules/
│   ├── s3-static-site/             Private, versioned site bucket and its policy
│   ├── cloudfront/                 Distribution, OAC, certificate, DNS records
│   ├── github-deploy-role/         OIDC-trusted deployment role
│   ├── github-terraform-plan-role/ Read-only role for CI plans (not applied yet)
│   └── static-site-hosting/        Wrapper: one complete website environment
├── customers/
│   └── brandon_portfolio/
│       ├── dev/                    Root configuration, state key .../dev/terraform.tfstate
│       └── prod/                   Root configuration, state key .../prod/terraform.tfstate
├── platform/ci-roles/              Root for the CI plan role (not applied yet)
├── templates/customer-environment/ Template the generator copies
├── scripts/New-CustomerConfig.ps1  Generates a new customer's configuration (local files only)
├── tests/                          Offline checks, smoke test, read-only AWS and IAM checks
├── .github/workflows/              Terraform CI; plan and drift check
└── docs/                           Architecture, decisions, security, operations, recovery, cost
```

## 7. Terraform module architecture

```text
customers/<customer>/<env>  (root)
└── module.site  = modules/static-site-hosting
    ├── module.website_storage  = modules/s3-static-site
    ├── module.website_cdn      = modules/cloudfront
    └── module.github_deploy    = modules/github-deploy-role
```

The bucket gives its domain name to the distribution. The distribution gives its ARN to the bucket policy and, with the bucket ARN, to the deploy role. Each module has a README with inputs, outputs and caveats:
[s3-static-site](modules/s3-static-site/README.md), [cloudfront](modules/cloudfront/README.md), [github-deploy-role](modules/github-deploy-role/README.md), [github-terraform-plan-role](modules/github-terraform-plan-role/README.md), [static-site-hosting](modules/static-site-hosting/README.md).

## 8. Deploying the infrastructure

Prerequisites: Terraform 1.11 or later, AWS CLI with credentials for the account, an existing GitHub OIDC provider in the account, and a Route 53 hosted zone for the domain.

```powershell
# 1. Offline checks (no AWS access)
& "C:\Program Files\Git\bin\bash.exe" tests/run-offline.sh

# 2. Plan one environment and read it
cd customers\brandon_portfolio\dev
terraform init
terraform plan

# 3. Apply, dev first, then prod
terraform apply
```

Terraform is applied by a person, on purpose. No workflow in this repository can apply. Read every plan; stop on any unexpected destroy or replacement. The full procedure is in [docs/OPERATIONS_RUNBOOK.md](docs/OPERATIONS_RUNBOOK.md). For a new site, start at [docs/CUSTOMER_ONBOARDING.md](docs/CUSTOMER_ONBOARDING.md).

Variable files: each root has a `terraform.tfvars.example`. The state bucket is created once by `bootstrap/`.

## 9. CI/CD

**Infrastructure (this repository)**

| Workflow | Trigger | What it does | AWS access |
|---|---|---|---|
| [terraform-ci.yml](.github/workflows/terraform-ci.yml) | Pull requests and pushes to `main` that touch Terraform | Format, validate, `terraform test`, TFLint, Trivy | None |
| [terraform-plan.yml](.github/workflows/terraform-plan.yml) | Manual only (weekly schedule removed until the plan role exists) | Read-only plan of each environment; fails if the plan is not empty (drift) | Read-only role, `main` only. Inactive until that role is created. |

**Website (site repository)**

```text
push to main ─► build + link check ─► artifact ─► deploy to dev ─► smoke test
manual run   ─► the same, then ─► promote the same artifact to prod ─► smoke test
manual run   ─► roll back: rebuild a chosen commit ─► deploy ─► smoke test
```

Assets are uploaded before pages so a page never references a file that is not there yet. Pages are served `no-cache`. The pipeline waits for the CloudFront invalidation, then checks the live site, including that it reports the expected commit.

The deploy, rollback, and isolation-test workflows have run on GitHub. The results are in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md), section 6.

## 10. Security architecture

| Layer | Control |
|---|---|
| Storage | Block Public Access, ACLs disabled, HTTPS-only bucket policy, encryption at rest, versioning |
| Origin | Origin Access Control with SigV4; bucket policy conditioned on the distribution's ARN |
| Transport | HTTPS only, TLS 1.2 minimum, DNS-validated certificate |
| Browser | AWS managed security headers policy |
| Identity | OIDC with an exact subject and audience; no wildcards; no stored keys |
| Permissions | Resource-scoped policies; no wildcard resources on S3 or CloudFront actions |
| Pipeline | Actions pinned to commit SHAs; minimal job permissions; no credentials for pull request code |

The permission matrix, proof of isolation, open risks and accepted risks are in [docs/SECURITY.md](docs/SECURITY.md).

## 11. Environment isolation

Dev and prod have separate buckets, distributions, certificates, DNS records, IAM roles and state files. Each root configuration rejects a variable file intended for the other environment. The roles' policies name only their own environment's resources.

The limit: both environments share one AWS account, one state bucket and one DNS zone. Separate accounts would be stronger and are not built.

## 12. Testing and validation

| Layer | Tool | Latest result |
|---|---|---|
| Format, validation, unit tests | `tests/run-offline.sh` | 17 of 17 steps, 36 Terraform test runs |
| Lint and security scan | TFLint, Trivy | Clean; three accepted findings |
| Live configuration | `tests/aws-readonly-checks.sh` | 35 of 35 |
| IAM isolation | `tests/iam-isolation-checks.sh` (policy simulator) | 52 of 52 |
| Live site | `tests/smoke-test.sh` | 9 of 9 on each site (2026-12-22) |
| Live isolation | Isolation-test workflow in the site repository | Dev role refused on prod with `AccessDenied` (2026-12-22) |

Every result, and everything not yet tested, is in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md).

## 13. Monitoring and disaster recovery

- Every deployment ends with a smoke test. Two AWS Budgets with email alerts were set up by hand in the console; they are not managed by Terraform, and receipt of an alert email has not been confirmed.
- There is no uptime alerting between deployments yet. Options and their costs are in [docs/OPERATIONS_RUNBOOK.md](docs/OPERATIONS_RUNBOOK.md).
- Site files and Terraform state are versioned in S3. The site can be redeployed from Git at any commit.
- Recovery procedures are in [docs/DISASTER_RECOVERY.md](docs/DISASTER_RECOVERY.md). They are documented, not rehearsed.

## 14. Cost

No compute runs. The estimated cost of the platform as built is about $0.50 a month, mostly the DNS zone, with CloudFront inside the AWS free allowance at this traffic. That is an estimate from list prices, not a measured bill. Details and the cost of each optional service: [docs/COST_MANAGEMENT.md](docs/COST_MANAGEMENT.md).

## 15. Decisions and trade-offs

Recorded as ADRs in [docs/DECISIONS.md](docs/DECISIONS.md). The ones that shape the project most:

| Decision | Trade-off |
|---|---|
| S3 and CloudFront instead of servers | Static sites only |
| OIDC instead of access keys | Trust policies must be exact, and depend on GitHub settings |
| S3 native state locking instead of DynamoDB | Needs a recent Terraform version |
| Dedicated resources per customer and environment | More resources to manage; mitigated by the wrapper module |
| Terraform applied by hand, CI plans read-only | Slower, but no workflow holds write access to infrastructure |
| Build once and promote | Rollback rebuilds an old commit instead of redeploying a stored artifact |
| No WAF, access logs or KMS key yet | Lower cost; less defence in depth and less evidence after an incident |

## 16. Current limitations

- **The production deployment gate is not enforced by GitHub.** The site repository is private on a free plan, where there are no environment reviewers or branch restrictions, so the gate is a condition in the workflow file.
- **Terraform is run with long-lived administrator access keys.** MFA is enabled on the operator's IAM user, but the keys remain. There is no MFA-protected role for the operator yet.
- **A rollback of production has not been tested.** The rollback workflow was run against development only.
- **One AWS account and one region** for all environments. No cross-region copy of state.
- **Custom domains must be in Route 53** in the same account.
- **No uptime alerting and no access logs.**
- **Two sites have been onboarded.** The first is the maintainer's own. The second belongs to another owner, is managed by the maintainer, and was moved from older hosting in the same AWS account on 2026-12-24. The procedure has not been used for a site whose domain or DNS is outside this account.
- **Static content only**, and only the root path gets an automatic `index.html`.

## 17. Planned improvements

In rough priority order: enforce the production gate; move the operator to MFA-protected temporary credentials; enable the read-only plan and drift workflow; add uptime alerting; replicate Terraform state; support DNS hosted outside Route 53; separate AWS accounts per environment.

## Documentation

| Document | Purpose |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the system is put together |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Why it is built this way |
| [docs/SECURITY.md](docs/SECURITY.md) | Controls, permission matrix, open and accepted risks |
| [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md) | What was tested and what was not |
| [docs/OPERATIONS_RUNBOOK.md](docs/OPERATIONS_RUNBOOK.md) | Routine tasks and incident response |
| [docs/DISASTER_RECOVERY.md](docs/DISASTER_RECOVERY.md) | Recovery procedures |
| [docs/COST_MANAGEMENT.md](docs/COST_MANAGEMENT.md) | Cost model and controls |
| [docs/CUSTOMER_ONBOARDING.md](docs/CUSTOMER_ONBOARDING.md) | Adding and removing a site |
| [docs/SITE_ONBOARDING_CHECKLIST.md](docs/SITE_ONBOARDING_CHECKLIST.md) | Tick-list for adding or migrating a site |
| [docs/PORTFOLIO_CASE_STUDY.md](docs/PORTFOLIO_CASE_STUDY.md) | Project write-up |

## License

No license has been chosen. Until one is added, the default applies: all rights reserved.
