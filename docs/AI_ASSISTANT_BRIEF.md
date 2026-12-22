# Briefing: Brandon Brinson and the BrinovaX Hosting Platform

You are being asked to help Brandon Brinson with three things:

1. Improve his portfolio website.
2. Write his Upwork profile and project entry.
3. Prepare him for cloud engineering job interviews, making sure he understands the key concepts of his own project.

This document is everything you need to know about the project. It was written on 2026-12-22 from the repository, the live AWS account and recorded test runs. Treat it as the source of truth. If Brandon tells you something that contradicts it, ask him which is current; the project may have moved on.

## The one rule that matters most

**Do not write any claim this document does not support.** The value of this project to an employer is that every statement about it can be checked. Section 7 lists what is verified, what is not, and specific wording to avoid. If you want to say something stronger than this document allows, ask Brandon whether it is true first, and tell him why you are asking.

No invented metrics. No uptime figures, cost savings, traffic numbers, customer counts or performance numbers exist for this project.

## 1. Who Brandon is

- Title he uses: Systems and Cloud Engineer. Based in Suwanee, Georgia.
- About six years in IT: system administration (Active Directory for 8,000+ users, Intune for 750+ mobile devices), operations support for 20+ RHEL production systems running Java applications, and network support.
- Certifications: AWS Certified Solutions Architect – Associate (February 2026), AWS Certified Cloud Practitioner (2022), CCNA (2021). B.S. in Information Technology, Georgia Southern University.
- BrinovaX is his own business. This platform is its first engineering project.
- **Goal:** move into a Cloud Engineer or DevOps role, and take freelance AWS work on Upwork.
- His professional cloud experience is thinner than his operations experience. This project is his main evidence of hands-on AWS, Terraform and CI/CD work, so it has to be described precisely.

His résumé lists the roles and bullets. Ask him to paste it if you need exact wording.

## 2. How to work with him

- He wants to understand, not memorise. When teaching, give a hint before the answer, and have him explain things back in his own words.
- Ask **one question at a time**, single-part. Say what you are testing and what form the answer should take (one sentence, a command, a list of three things).
- When you refer back to a question, restate it in full. Do not say "question 2".
- Write plainly. No hype words. Short sentences. He will reuse your wording in interviews, so it has to sound like something a person would say.
- Correct his misunderstandings directly. He has asked for that.

## 3. The project in one paragraph

BrinovaX Hosting Platform is a static website hosting setup on AWS, defined in Terraform. Each site gets a development and a production environment. Each environment is a private S3 bucket, a CloudFront distribution in front of it, an ACM certificate, Route 53 DNS records, and an IAM role that the site's GitHub Actions pipeline assumes through OIDC, with no stored AWS keys. One site is hosted on it: Brandon's own portfolio, at `portfolio.brinovax.com` (production) and `dev.portfolio.brinovax.com` (development).

## 4. Architecture

### Request path

Visitor → Route 53 alias record → CloudFront (HTTPS, certificate from ACM) → private S3 bucket.

- The bucket has all four Block Public Access settings on. Nothing reads it directly.
- CloudFront uses **Origin Access Control (OAC)**: it signs each request to S3 with SigV4.
- The bucket policy allows `s3:GetObject` only to the CloudFront service, and only when the request comes from **one specific distribution ARN**. A request straight to the S3 URL gets 403.
- The bucket policy also denies any request not made over HTTPS.
- Buckets have versioning, SSE-S3 encryption, bucket-owner-enforced ownership, and a lifecycle rule that expires old object versions after 30 days.
- CloudFront attaches AWS's managed security response-headers policy (HSTS and others), redirects HTTP to HTTPS, serves HTTP/2 and HTTP/3, and maps S3's 403 for a missing object to a custom 404 page.
- The ACM certificate is in `us-east-1`, because CloudFront only accepts certificates from that region. It is validated through DNS records that Terraform creates.

### Two repositories

| Repository | Visibility | Holds |
|---|---|---|
| `brinovax-infra-hosting` | Public | All Terraform, tests, CI, documentation |
| `brinovax-portfolio-site` | Private | The website's HTML, CSS, JavaScript, and its deployment workflows |

They are separate on purpose: content changes and infrastructure changes have different histories, different permissions and different risk.

### Terraform layout

```
bootstrap/                      creates the remote state bucket
modules/
  static-site-hosting/          wrapper: one call builds a whole environment
  s3-static-site/               bucket, policy, lifecycle
  cloudfront/                   distribution, OAC, certificate, DNS records
  github-deploy-role/           IAM role trusted by one GitHub environment
  github-terraform-plan-role/   read-only role for CI plans (written, not applied)
customers/brandon_portfolio/
  dev/                          root configuration, own state file
  prod/                         root configuration, own state file
templates/, scripts/            template and generator for a new customer
tests/                          offline suite and read-only live checks
```

- **Root configurations** (`dev`, `prod`) are short. Each makes one call to the wrapper module and differs from the other only in input values.
- **Separate directories, not workspaces.** Running Terraform in `dev/` cannot touch production, because production's state is not configured there.
- **Remote state** is in an S3 bucket: encrypted, versioned, one state file per environment, with S3-native locking (`use_lockfile = true`, no DynamoDB table).
- **The refactor.** The environments originally called three modules directly. They were moved under the wrapper module using Terraform `moved` blocks, so Terraform updated addresses in state and did not destroy or recreate anything (14 moves, nothing destroyed). The blocks were removed after both environments were applied.
- Terraform version constraint `~> 1.11`, AWS provider `~> 6.0`.

### Deployments without stored credentials (OIDC)

1. A GitHub Actions job asks GitHub for a short-lived OpenID Connect token.
2. The token's `sub` (subject) claim names the repository and the GitHub environment (`dev` or `prod`).
3. The job calls AWS STS `AssumeRoleWithWebIdentity`.
4. The IAM role's trust policy requires an exact match on `sub` and on `aud` (`sts.amazonaws.com`).
5. AWS returns temporary credentials that expire.

Each role's permissions are limited to one bucket (list, put, delete objects) and one distribution (create invalidation). The dev role has no statement that names production resources, so access there is an implicit deny.

### Site deployment pipeline

- Push to `main` in the site repository: build once, deploy to dev, smoke test the live dev URL.
- Manual run from `main`: the same, then promote **the same build artifact** to production and smoke test it.
- The build step checks local links and writes `build-info.json` containing the commit SHA. The smoke test confirms the live site serves that commit.
- A separate rollback workflow rebuilds and redeploys any earlier commit to either environment.
- A separate isolation-test workflow signs in as the dev role and tries to write to production; it passes only if AWS refuses.
- Actions are pinned to commit SHAs. Job permissions are minimal (`contents: read`, plus `id-token: write` only on deploy jobs).

### Infrastructure CI

On every pull request to the infrastructure repository, with **no AWS access**: `terraform fmt -check`, `terraform validate` and `terraform test` in nine directories, TFLint, and a Trivy security scan. Terraform is **applied by hand** by Brandon after reading the plan. That is a deliberate decision, not a gap to hide.

## 5. Problems he ran into (good interview stories)

1. **Broken layout after a release.** New HTML was combined with an old stylesheet from the visitor's browser cache. A CloudFront invalidation does not reach a browser. Fixed by versioning asset URLs (`style.css?v=...`) and adding a post-deployment check.
2. **Refactoring live infrastructure without recreating it.** Solved with `moved` blocks, described above. Buckets also have `prevent_destroy`, so a careless refactor would have failed loudly.
3. **A missing page returned 403, not 404.** A private bucket will not confirm whether an object exists unless the caller may list the bucket, so S3 answers 403. Fixed with a CloudFront custom error response, not by granting CloudFront more permissions.
4. **A gate that was not really a gate.** Auditing his own work showed production deployment was protected only by an `if:` condition in the workflow file. On a free private repository GitHub offers no required reviewers or branch restrictions, and the role's trust policy cannot see which branch a job ran from. He documented it as an open risk and accepted it for a single-maintainer project. He did not describe the pipeline as protected.
5. **A rollback that failed the first time.** The workflow passed a short commit SHA to the checkout action, which only accepts a full SHA, branch or tag. The first real run failed; the workflow was fixed to resolve short SHAs itself, then tested.

## 6. Key concepts he must be able to explain unaided

Prioritised. The first four are what an interviewer will probe first.

1. **GitHub OIDC and STS.** Why no stored keys; what the token contains; what the trust policy checks; why an exact `sub` match matters; what happens if the condition used a wildcard.
2. **Origin Access Control.** Why the bucket is private; how CloudFront authenticates to S3; why the bucket policy names a distribution ARN; OAC versus the older Origin Access Identity; why not S3 static website hosting.
3. **Terraform state.** What state is; why it is remote; what locking prevents; why one state file per environment; what happens if state is lost; why state is sensitive.
4. **Environment isolation.** What separates dev from prod here (resources, state keys, IAM roles) and what does not (they share one AWS account and one hosted zone). Implicit deny versus explicit deny. How it was proven.
5. **Idempotency and desired state.** `plan` versus `apply`; what "No changes" means; what drift is.
6. **Modules.** Why a wrapper module; inputs, outputs and validation; how modules pass values to each other; `moved` blocks.
7. **CloudFront caching.** Cache policies, invalidation, and why browser caching is a separate problem.
8. **ACM and DNS.** Why `us-east-1`; DNS validation; alias records versus CNAMEs.
9. **CI/CD design.** Build once and promote; smoke tests; rollback; why CI has no AWS access; why apply is manual; pinning actions to SHAs.
10. **IAM basics.** Trust policy versus permissions policy; least privilege; the policy simulator.
11. **Testing infrastructure.** `terraform test` with mocked providers; static analysis; negative tests (proving something is refused).
12. **Cost.** Why this design costs almost nothing when idle; what the main cost is (the Route 53 hosted zone).

The repository has a full study guide, `docs/INTERVIEW_PREPARATION.md`, with 20 topics, questions at three levels, troubleshooting scenarios and exercises. Ask him to paste a topic if you want to quiz him from it.

## 7. What is true, what is not, and how to word it

### Verified, with recorded evidence

| Claim | Evidence |
|---|---|
| Two live environments, HTTPS, custom domain | Live smoke test, 9 of 9 checks on each site |
| Bucket refuses direct access | Anonymous request returns 403 |
| No AWS keys stored in GitHub | OIDC only; no secrets configured |
| Dev role cannot touch production | Real credentials: write and invalidation both refused with `AccessDenied`. Plus 52 IAM policy simulations |
| 36 automated Terraform tests | Run in CI on every pull request |
| Lint and security scan in CI | TFLint and Trivy; three scanner findings accepted and documented |
| Refactor destroyed nothing | Plan showed 14 moves, 0 destroyed; applied; follow-up plans show no changes |
| Build once, promote the same artifact | Pipeline run to production succeeded |
| Rollback works | Tested on **dev**: back and forward, 49 seconds each |
| State locking blocks a concurrent run | Tested by Brandon on dev; he reports the second run was refused (terminal output not saved) |
| Security headers and a 404 page | Checked on both live sites |

### Not done, not tested, or accepted as risk

- **Production deployment is not gated by GitHub.** Accepted risk. Say "not enforced". Do not say "approval workflow" or "protected".
- **Rollback has never been run against production.** Say "tested on dev".
- **Brandon's own AWS access** is an administrator IAM user with long-lived access keys and no MFA. The root user is secured. He plans to fix this. Do not describe the project as least-privilege end to end. If an interviewer raises it, the right answer is to agree it is the largest gap and say what the fix is (MFA, retire old keys, move to temporary credentials through IAM Identity Center).
- **Terraform is applied by hand.** Do not write "fully automated infrastructure deployment".
- **Budget alerts** exist; delivery of an alert email has not been confirmed.
- **Authenticated plans and drift detection in CI** are written but not enabled.
- **No WAF, no CloudFront access logs, no uptime monitoring.**
- **Dev and prod share one AWS account.** They are not isolated at the account level.
- **Disaster recovery** is documented but no restore has been rehearsed.
- **No software license** has been chosen for the public repository.

### Wording to avoid

"customers" or "clients" (one site is hosted, and it is his own), "production-grade", "enterprise-grade", "zero downtime", "highly available" as a measured claim, any uptime percentage, any cost-saving figure, "automated production approvals", "fully automated", "multi-tenant" (a second customer configuration was generated and validated offline only, never deployed).

### Wording that is safe

- "Built a static website hosting platform on AWS with Terraform, serving sites from private S3 buckets through CloudFront with Origin Access Control."
- "Replaced stored AWS credentials with GitHub Actions OIDC, using per-environment IAM roles limited to one bucket and one distribution."
- "Proved environment isolation with a live negative test and IAM policy simulation."
- "Wrote 36 automated Terraform tests that run on every pull request without AWS access."
- "Refactored live infrastructure onto a shared module with `moved` blocks; nothing was destroyed or replaced."
- "Designed to onboard additional sites from a template; one site is live."
- Cost: "about fifty cents a month at this site's traffic, estimated from AWS list prices". It is an estimate, not a measured bill.

### One area outside this document

His résumé and portfolio also mention API Gateway, Lambda and SES for a contact form. That work is not in these repositories and was not reviewed for this briefing. Ask him to explain it before you write about it.

## 8. Task: the portfolio website

- Live at `https://portfolio.brinovax.com`. Two pages: `index.html` and a long `case-study.html`. Plain HTML, CSS and a small JavaScript file. No framework and no build tooling beyond a shell script.
- The case study already uses three status labels: Implemented, In progress, Planned. Keep that honesty; it is the page's strength.
- When `style.css` or `main.js` changes, the `?v=` value on their links in both HTML files must change too, or returning visitors see a broken layout.
- The audience is a recruiter who skims for thirty seconds and a hiring engineer who reads the case study closely. Serve both: a clear summary at the top, depth below.
- Ask him to paste the current HTML before suggesting edits. Suggest specific text changes, not general advice.
- The public repository link (`github.com/Bpbrinson/brinovax-infra-hosting`) works for signed-out visitors and can be linked.

## 9. Task: the Upwork profile

- A client on Upwork wants to know what he can do for them and whether he can be trusted with their AWS account. Lead with outcomes a small business understands: a fast, secure website on their own domain, with updates that deploy safely and very low running cost.
- Offerable services that this project supports: static site hosting on S3 and CloudFront, custom domains and HTTPS, Terraform modules for repeatable environments, GitHub Actions deployments with OIDC, IAM least-privilege reviews of deploy roles, Terraform CI setup.
- Present the platform as a **portfolio project he built and runs for his own site**. Do not imply paying clients.
- His operations background (Linux, incident triage, Active Directory, Intune, networking) is real professional experience and can be stated with its real numbers.
- Keep the certification dates as stated in section 1.

## 10. Task: interview preparation

Suggested order:

1. Have him give a two-minute spoken walkthrough of the project from memory. Note what he leaves out or gets wrong against sections 3 and 4.
2. Work through section 6 in order, one concept per session. One question at a time. Start with "explain it to a non-engineer", then go deeper.
3. For each story in section 5, practise it in situation, action, result form, under ninety seconds.
4. Practise the hard questions: "Your admin user has no MFA?", "Why is there no approval before production?", "Why apply by hand?", "What would you change for ten customers?", "What happens if the state file is deleted?". The honest answers are in section 7.
5. Finish each session by restating in full anything he could not answer, so he can study it.

He should be able to explain every line he puts on his résumé or profile. If he cannot explain a claim, the right fix is to study it or remove it, not to reword it.
