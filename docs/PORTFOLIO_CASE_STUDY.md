# Portfolio Case Study: BrinovaX Hosting Platform

Source text for the portfolio website, LinkedIn and a résumé. First checked against the repository on 2026-12-06. Statuses updated on 2026-12-23 from [TEST_RESULTS.md](TEST_RESULTS.md).

**Before publishing, read the "Accuracy notes" at the end.** They record what each marked statement rests on, and what has not been tested.

Nothing below contains an account ID, bucket name, distribution ID or hosted zone ID. Keep it that way when editing.

---

## Long form (portfolio website)

### BrinovaX Hosting Platform

*A secure static website hosting platform on AWS, built with Terraform and GitHub Actions.*

**Role:** sole engineer. **Stack:** Terraform, S3, CloudFront, ACM, Route 53, IAM, GitHub Actions (OIDC), Bash, PowerShell.

#### The problem

I wanted a way to host websites for small businesses that is cheap when idle, served over HTTPS on a custom domain, and safe to update. The common shortcuts all give something up. A public S3 bucket exposes the origin. A virtual server needs patching and costs money while nothing is happening. Deploy keys stored in a CI system are permanent credentials that can leak.

#### What I built

Each website gets two environments, development and production. Each environment is:

- a private S3 bucket holding the site's files;
- a CloudFront distribution that serves them over HTTPS;
- an ACM certificate and DNS records for the hostname;
- an IAM role that the site's deployment pipeline assumes.

The bucket blocks all public access. Its policy allows reads from one CloudFront distribution only, identified by ARN, and CloudFront signs each request to the bucket. A request sent straight to S3 is refused.

All of it is Terraform. One module defines a complete environment, so development and production differ only in their inputs. Terraform state is stored remotely, encrypted and versioned, with a separate state file per environment and locking to stop two runs colliding.

#### Deployments without stored credentials

The pipeline does not hold AWS access keys. GitHub Actions requests a short-lived OpenID Connect token for each job, and AWS exchanges it for temporary credentials only if the token's subject matches the role's trust policy exactly. Each role can write to one bucket and invalidate one distribution. The development role has no permission on production resources. I checked that with the IAM policy simulator instead of trusting my reading of the policy, and then with a live test using real credentials, in which both attempts against production were refused. *(See accuracy note 5.)*

The site is built once. The pipeline deploys that build to development, runs a smoke test against the live URL, and only then can the same build be promoted to production. *(See accuracy note 1.)*

#### Problems I ran into

- **A broken layout in production.** After one release the live site rendered with the wrong styles. The new HTML was being combined with an old stylesheet from the browser's cache. Invalidating CloudFront does not reach a visitor's browser. I fixed it by versioning asset URLs and serving pages with `Cache-Control: no-cache`, and added a post-deployment check so the pipeline verifies what is live.
- **Refactoring without recreating anything.** Moving both environments onto a shared module would normally make Terraform destroy and recreate everything, including buckets I had protected from deletion. I used `moved` blocks so Terraform changed the addresses in state and left the resources alone. The plans showed 14 moves in each environment and nothing destroyed, and the follow-up plans after applying report no changes. *(See accuracy note 2.)*
- **A missing page returned "403 Forbidden".** A private bucket will not confirm whether a file exists unless the caller may list it, so CloudFront received 403 instead of 404. I mapped those responses to a proper error page instead of giving CloudFront more permissions. *(See accuracy note 2.)*
- **A gate that was not really a gate.** While auditing my own work I found that the production deployment was protected only by a condition in the workflow file. On a free private repository GitHub does not offer environment approvals or branch restrictions, and the role's trust policy cannot see which branch a job came from. I documented it as an open risk with the options for closing it, instead of describing the pipeline as protected.

#### How it is tested

- 36 automated Terraform tests check the bucket policy, the IAM policies and the module wiring. They run without AWS credentials, so they run in CI on pull requests that change the Terraform. *(See accuracy note 3.)*
- TFLint and Trivy scan the code.
- Read-only scripts check the live resources: 35 configuration checks and 52 IAM policy simulations.
- A smoke test checks the live site after each deployment.

#### What it costs

No compute runs. At this site's traffic the estimated cost is about fifty cents a month, almost all of it the DNS zone. That is an estimate from AWS list prices; I have not yet separated this platform's share of the bill from the rest of the account.

#### What I would do next

Enforce the production approval in GitHub, move my own access to MFA-protected temporary credentials, add uptime alerting, and keep a second copy of the Terraform state in another region.

#### What I learned

Writing a policy and proving a policy are different jobs. The most useful hours on this project went into tests that try to show the system is wrong: can the development role reach production, can anyone read the bucket directly, does the live site match what was deployed. Several of those found real gaps.

---

## Short form (LinkedIn "Projects" or a post)

**BrinovaX Hosting Platform — AWS, Terraform, GitHub Actions**

I built a platform for hosting static websites on AWS, defined entirely in Terraform. Each site runs in separate development and production environments: a private S3 bucket behind CloudFront with Origin Access Control, an ACM certificate, and Route 53 DNS.

Deployments use GitHub Actions with OIDC, so there are no AWS keys stored in GitHub. Each environment has its own narrowly scoped IAM role, and I used the IAM policy simulator to confirm the development role cannot touch production.

The infrastructure is covered by 36 automated Terraform tests plus linting and security scanning, and Terraform state is remote, versioned and locked, one file per environment.

The part I am proudest of is the audit I ran on my own work, which found and documented the gaps as carefully as the features.

---

## One-line description

Static website hosting on AWS (S3, CloudFront, ACM, Route 53) built with Terraform modules and keyless GitHub Actions deployments, with isolated development and production environments.

---

## Résumé bullets

Pick three to five. Each is supportable from the repository.

- Built a static website hosting platform on AWS with Terraform, serving sites from private S3 buckets through CloudFront with Origin Access Control, ACM certificates and Route 53 DNS, in separate development and production environments.
- Replaced stored AWS credentials with GitHub Actions OIDC federation, using per-environment IAM roles restricted to a single bucket and distribution, and confirmed environment isolation with IAM policy simulation.
- Wrote reusable Terraform modules and 36 automated tests that validate bucket and IAM policies without AWS access, and added formatting, linting (TFLint) and security scanning (Trivy) checks for pull requests.
- Refactored live infrastructure onto a shared module using Terraform `moved` blocks, producing a plan with no resources destroyed or replaced.
- Managed Terraform remote state in S3 with encryption, versioning, native locking and a separate state file per environment, and documented operations, disaster recovery and security risks for the platform.

Wording to avoid, because it would not be accurate today: "customers", "production-grade", "zero downtime", any uptime figure, any cost-saving figure, "automated production approvals", "fully automated infrastructure deployment" (Terraform is applied by hand).

---

## Accuracy notes

Each note says what the statement rests on. The record is [TEST_RESULTS.md](TEST_RESULTS.md), section 6.

1. **Build once, smoke test, promote.** The pipeline has run on GitHub. A push to `main` deployed development and passed the smoke test on 2026-12-08 and 2026-12-22. A manual run promoted the same build to production on 2026-12-08 and again on 2026-12-23; all three jobs succeeded each time.
2. **Refactor, error page, security headers.** Applied by hand between 2026-12-06 and 2026-12-08. The plans showed 14 moves in each environment and nothing destroyed, and the follow-up plans report no changes. The smoke test reported 9 of 9 on both sites on 2026-12-08 and 2026-12-22.
3. **CI on pull requests.** Terraform CI runs on pull requests and pushes to `main` that change Terraform files. It passed on pull requests on 2026-12-06 and 2026-12-22, and on `main` on 2026-12-08 and 2026-12-22.
4. **Numbers.** 54 tests is the current count (2026-12-25). The 35 checks and 52 simulations were last run on 2026-12-08. Rerun and update them if the code changes.
5. **Isolation and rollback.** The live isolation test passed on 2026-12-22: the development role was refused on production with real credentials. Rollback was tested on development only, on 2026-12-22.
6. **The public repository link.** The infrastructure repository is public as of 2026-12-06, so linking to it is fine. The site repository is private. No license has been chosen.
7. **Honesty about scale.** One site is hosted: your own. A second configuration was generated and validated offline only.
8. **Not tested.** A rollback of production, a restore from the disaster recovery document, receipt of a budget alert email, and the read-only plan role and drift workflow (the role has not been created). Do not claim any of these.
