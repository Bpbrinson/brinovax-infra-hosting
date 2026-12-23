# BrinovaX Hosting — Architectural Decision Records

Each record captures a decision, the context, alternatives considered, and consequences. Decisions are numbered and never deleted; a superseded decision is marked as such and linked to its replacement.

Status values: **Accepted**, **Proposed**, **Superseded**, **Deprecated**.

---

## ADR-001: Static hosting on S3 + CloudFront for the MVP

- **Status:** Accepted (Phase 0)
- **Context:** The MVP must host websites cheaply, securely, and with minimal operational burden.
- **Decision:** Host static assets in S3 and deliver them through CloudFront.
- **Alternatives considered:**
  - EC2 / Lightsail with nginx: requires patching, scaling, and uptime management; higher baseline cost.
  - Containers (ECS / App Runner): unnecessary compute for static content.
  - Amplify Hosting: convenient but abstracts away the primitives the maintainer wants to learn and reduces control over IAM boundaries.
  - S3 static website hosting alone: no HTTPS on custom domains; requires a public bucket.
- **Consequences:** Dynamic workloads are deferred. Pay-per-use pricing with near-zero idle cost. Strong learning coverage of S3, CloudFront, IAM, ACM, Route 53.

---

## ADR-002: Private S3 bucket with Origin Access Control

- **Status:** Accepted (Phase 0)
- **Context:** S3 objects must not be reachable except through CloudFront.
- **Decision:** Enable S3 Block Public Access, use CloudFront OAC, and write a bucket policy that allows `s3:GetObject` only to the CloudFront service principal **when `AWS:SourceArn` equals the specific distribution ARN**.
- **Alternatives considered:**
  - Public bucket: bypasses caching, logging, and any future WAF; exposes objects directly.
  - Legacy Origin Access Identity (OAI): deprecated, no SSE-KMS support, no SigV4.
- **Consequences:** Every distribution needs its own bucket policy statement. Direct S3 URLs return 403 (this is an acceptance test).

---

## ADR-003: Terraform as the sole infrastructure tool

- **Status:** Accepted (Phase 0)
- **Context:** Infrastructure must be reproducible, reviewable, and portable across customers.
- **Decision:** All AWS resources are defined in Terraform. Console changes are not permitted outside emergencies and must be reconciled into code.
- **Alternatives considered:** CloudFormation / CDK (AWS-only, different skill market), Pulumi (smaller ecosystem), ClickOps (not reproducible).
- **Consequences:** Terraform state becomes a critical asset requiring protection (see ADR-004, ADR-005).

---

## ADR-004: Remote state in a dedicated S3 bucket created by a separate bootstrap configuration

- **Status:** Accepted (Phase 0)
- **Context:** Terraform state must be shared, durable, and protected. Terraform cannot store its own state in a bucket it has not yet created.
- **Decision:** A standalone `bootstrap/` configuration with **local state** creates the state bucket. All other configurations use that bucket as their S3 backend.
- **Alternatives considered:**
  - Create the bucket manually in the console: not reproducible, undocumented.
  - Terraform Cloud / HCP Terraform: adds a vendor dependency; not needed at this scale.
- **Consequences:** The bootstrap local state file is a single point of failure for managing the state bucket itself. It must be backed up or migrated deliberately and never deleted without a verified recovery plan. Required bucket controls: versioning, SSE, Block Public Access, HTTPS-only policy, least-privilege IAM, deletion protection.

---

## ADR-005: S3 native lockfile for state locking, not DynamoDB

- **Status:** Accepted (Phase 0)
- **Context:** Concurrent Terraform runs must be prevented. Historically this required a DynamoDB table.
- **Decision:** Use `use_lockfile = true` in the S3 backend. Do not create a DynamoDB table.
- **Alternatives considered:** DynamoDB locking: an extra resource, extra IAM, extra cost, and now unnecessary for supported Terraform versions.
- **Consequences:** Requires a Terraform version that supports the S3 lockfile backend option. If a tooling compatibility requirement ever forces DynamoDB, that must be documented as a new ADR.

---

## ADR-006: GitHub Actions OIDC with STS instead of static access keys

- **Status:** Accepted (Phase 0)
- **Context:** CI/CD needs AWS credentials. Long-lived keys in GitHub secrets are a common breach vector.
- **Decision:** Register GitHub as an OIDC identity provider in IAM. Workflows request short-lived credentials via `sts:AssumeRoleWithWebIdentity`.
- **Alternatives considered:** IAM user access keys in GitHub secrets: rotatable but long-lived, leak-prone, and not scoped to a workflow context.
- **Consequences:** Trust policies must pin `token.actions.githubusercontent.com:aud` to `sts.amazonaws.com` and `:sub` to the exact repo and environment/branch. A loosely written `sub` condition (for example `repo:org/*`) is a critical misconfiguration.

---

## ADR-007: Three separate IAM roles for Terraform, dev deploy, and prod deploy

- **Status:** Accepted (Phase 0)
- **Context:** A single CI role would let any workflow do anything.
- **Decision:** Separate roles with separate trust and permissions policies. Dev deploy has no access to prod ARNs. Prod deploy trusts only the protected `prod` GitHub environment.
- **Alternatives considered:** One broad role with branch-based logic in the workflow. Logic in YAML is not a security boundary.
- **Consequences:** Separation is enforced by AWS, not by GitHub. Acceptance requires a negative test proving dev cannot touch prod.
- **Implementation note (2026-12-06):** The two deploy roles exist and are scoped as described; a policy simulation shows the dev role is denied on prod resources. The Terraform provisioning role was not built. Terraform is applied by the operator, and CI gets a read-only plan role instead. See ADR-018. The live negative test is still outstanding.

---

## ADR-008: Separate dev and prod environments per site

- **Status:** Accepted (Phase 0)
- **Context:** Changes must be previewed before customers see them.
- **Decision:** Each site has an independent dev and prod bucket, distribution, hostname, deploy role, and Terraform state boundary.
- **Alternatives considered:** Single environment with path prefixes: no isolation, one bad deploy breaks production.
- **Consequences:** Roughly doubles per-site resource count. Cost impact is small for static hosting but is tracked in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).

---

## ADR-009: Production approval is enforced by IAM and repository protections, not only the approval button

- **Status:** Accepted (Phase 0)
- **Context:** GitHub environment approvals are a UX gate; a modified workflow could bypass them unless the AWS side also refuses.
- **Decision:** The prod role trust policy accepts only the `prod` environment subject. The GitHub `prod` environment requires reviewers and is restricted to protected branches. Workflow permissions are minimal. Branch protection prevents direct pushes.
- **Consequences:** Must verify the GitHub plan supports required protections for the repository's visibility. Acceptance includes a test showing an unauthorized workflow cannot deploy to prod.
- **Implementation note (2026-12-06): not yet met.** The trust policy part is in place: the prod role accepts only the `prod` environment subject. The GitHub part is not: the site repository, which is the one that deploys, is private on the Free plan (the infrastructure repository became public later on 2026-12-06, which does not change this), where required reviewers, deployment branch policies and branch protection are unavailable. An environment-based subject carries no branch, so any branch's workflow that declares `environment: prod` would receive the prod role. Options: make the site repository public, upgrade the plan, or customise the OIDC subject to include the branch and tighten the trust policy. **Decided 2026-12-07:** the maintainer keeps the site repository private and accepts the risk for now, because he is the only person with write access. The gate remains a condition in the workflow file. To be revisited if a second contributor or a customer site is added.

---

## ADR-010: Dedicated infrastructure per customer

- **Status:** Accepted (Phase 0)
- **Context:** Customers must not be able to affect each other.
- **Decision:** Dedicated bucket and distribution per customer per environment, with customer-scoped deploy permissions.
- **Alternatives considered:** Shared bucket with prefixes: cheaper, but a policy mistake leaks or overwrites another customer's site; harder to offboard cleanly.
- **Consequences:** More resources to manage, which motivates Phase 7 modules and Phase 8 automation. Watch CloudFront distribution and S3 bucket service quotas as customer count grows.

---

## ADR-011: Support external DNS and Route 53 delegation; do not require domain transfer

- **Status:** Accepted (Phase 0)
- **Context:** Customers often own domains at GoDaddy or similar and will not transfer them.
- **Decision:** Support both pointing external DNS at CloudFront and delegating nameservers to Route 53. MVP uses a BrinovaX-controlled domain.
- **Consequences:** Apex-domain handling differs by provider. Domain ownership verification and safe cutover procedures must be designed in Phase 4 and documented before Phase 8.
- **Implementation note (2026-12-06):** Only the Route 53 path is implemented. The CloudFront module creates validation and alias records in a hosted zone in this account. External DNS is not supported yet; see [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md).

---

## ADR-012: ACM certificates in us-east-1 with DNS validation

- **Status:** Accepted (Phase 0)
- **Context:** CloudFront only accepts ACM certificates from `us-east-1`. Email validation does not auto-renew reliably.
- **Decision:** Provision a dedicated `us-east-1` provider alias in Terraform for ACM, use DNS validation.
- **Consequences:** Terraform configurations need two provider configurations if the primary region differs. Customers on external DNS must add a validation CNAME.

---

## ADR-013: Two small monthly budgets with email alerts

- **Status:** Accepted (Phase 0)
- **Context:** Learning environment; costs must stay visible and small.
- **Decision:** Two AWS Budgets, both monthly, both alerting by email:
  - "My Monthly Cost Budget": $20 for the whole account. Alerts at 85% actual ($17), 100% actual ($20) and 100% forecast.
  - "brinovax-brinovax-budget-dev": $15, filtered by cost allocation tags. Alerts at 100% actual ($15) and 80% forecast ($12).
- **Consequences:** Budgets alert but do not enforce. Resources must be designed for near-zero idle cost. Details in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).
- **Revision (2026-12-21):** this ADR originally described one $25 budget with alerts at $5, $10 and $20 actual and $25 forecast. The account never matched that. The maintainer chose to keep the budgets as they are and correct the record: the real limits are stricter than $25, and with spend near $4 a month a $5 alert would fire most months. Still open: confirming that an alert email is actually received (checklist P1-5).

---

## ADR-014: Migrate bootstrap local state into the state bucket it creates

- **Status:** Accepted (Phase 1, 2026-10-31)
- **Context:** The `bootstrap/` configuration creates the remote-state S3 bucket (ADR-004). It cannot store its own state in that bucket on the first run, so it starts with a local `terraform.tfstate`. That file is the only record linking the bootstrap configuration to the real bucket. ADR-004 requires a verified protection or migration strategy before the local file is ever deleted.
- **Decision:** After the bootstrap `apply` succeeds and the bucket's protections are verified, add a `backend "s3"` block to the bootstrap configuration pointing at the bucket it created, using the key `bootstrap/terraform.tfstate` and `use_lockfile = true`. Run `terraform init -migrate-state` to copy the local state into the bucket. From then on, bootstrap is managed like every other configuration.
- **Alternatives considered:**
  - Commit the local state file to git. The bootstrap state holds no secrets, but this normalizes committing state, and later state files will contain sensitive values. Rejected.
  - Keep the state local and back it up manually. Depends on one laptop and human discipline. A lost file means importing six resources by hand. Rejected.
  - Store bootstrap state in a second, separate bucket. Solves self-reference but creates a second bucket that needs its own bootstrap. Infinite regress for marginal benefit. Rejected.
- **Consequences:**
  - The bucket stores the state that describes itself. If the bucket is lost, recovery is `terraform import` of the six bootstrap resources, then import or recreation of every other configuration's resources. This is acceptable only because of the protection layers below.
  - Protection layers, each guarding a different threat:
    - `lifecycle { prevent_destroy = true }` and the default `force_destroy = false` stop **Terraform** from destroying the bucket. They do nothing against the console, CLI, or another configuration.
    - S3 versioning allows recovery of a state object that was overwritten or deleted.
    - IAM is the control against humans and automation. No Terraform or deploy role may hold `s3:DeleteBucket` on this bucket (enforced in Step 1.9). A bucket-policy Deny on `s3:DeleteBucket` is an optional later hardening.
  - Blast radius: this bucket will hold dev, prod, and every customer's state. Losing it means Terraform forgets the entire platform, not only the bucket.
  - Order of operations is fixed: apply, verify behaviorally, migrate, confirm with a zero-change `terraform plan` against the remote backend, then and only then delete the local copy.
  - Backend blocks cannot reference variables. The bucket name is hardcoded in the backend block or passed with `-backend-config`.

---

## ADR-015: One wrapper module per website environment, adopted with `moved` blocks

- **Status:** Accepted (2026-12-06). In code; takes effect on the next apply.
- **Context:** The dev and prod roots each wired the bucket, distribution and role modules by hand. The two copies could drift apart, and a new customer meant copying and editing that wiring.
- **Decision:** Add `modules/static-site-hosting`, which composes the three modules. Each root calls it once. `moved` blocks in the roots map the old module addresses to the new ones, so Terraform updates state addresses instead of destroying and recreating resources.
- **Alternatives considered:**
  - Leave the duplication: simple, but every structural change must be made twice and can be made differently.
  - Refactor without `moved` blocks: Terraform would plan to destroy and recreate both sites, including buckets protected by `prevent_destroy`.
  - `terraform state mv` by hand: works, but it edits state outside a reviewable plan.
- **Consequences:** Dev and prod can differ only in inputs. The plan shows 14 moves, 2 additions, 1 in-place change and no destroy per environment. The `moved` blocks can be deleted once both environments have been applied. A change to the wrapper affects every customer, so it must go through dev first.

---

## ADR-016: AWS managed security headers policy and a custom error page

- **Status:** Accepted (2026-12-06). In code; takes effect on the next apply.
- **Context:** Responses carried no security headers. A missing page returned S3's 403 XML error, because a private bucket does not reveal whether a key exists.
- **Decision:** Attach the AWS managed `SecurityHeadersPolicy` to the default cache behaviour. Map origin 403 and 404 to `/error.html` with status 404.
- **Alternatives considered:**
  - A custom response headers policy with a Content-Security-Policy: stronger, but a CSP has to be written for each site's scripts and can break a site silently. Left as a per-site improvement.
  - Granting CloudFront `s3:ListBucket` so S3 returns a real 404: widens the origin's permissions to fix a presentation problem.
  - A CloudFront Function: more moving parts than a built-in setting.
- **Consequences:** Every hosted site must ship an `error.html`. A genuine origin permission problem also presents as a 404 to visitors, so diagnosis must look at S3 and the bucket policy directly. HSTS, once sent, commits the hostname to HTTPS in visitors' browsers for the policy's duration.

---

## ADR-017: Expire old object versions with lifecycle rules

- **Status:** Accepted (2026-12-06). In code; takes effect on the next apply.
- **Context:** Versioning protects against bad writes, but every deployment and every apply adds versions that were never removed. On 2026-12-06 the dev, prod and state buckets held 64, 29 and 68 noncurrent versions.
- **Decision:** Site buckets expire noncurrent versions after 30 days (configurable from 1 to 365). The state bucket expires them after 90 days and always keeps the 10 newest. Both remove leftover delete markers and abort incomplete multipart uploads after 7 days.
- **Alternatives considered:** Keep everything (cost and clutter grow without limit); turn versioning off (removes the recovery path); transition old versions to a colder storage class (minimum durations and per-object overhead cost more than they save at this size).
- **Consequences:** The recovery window from S3 is finite: 30 days for site files, 90 days for state. Expiry is permanent. The first run after apply removes versions already older than the window. Site content remains fully recoverable from Git.

---

## ADR-018: CI validates and plans; a person applies

- **Status:** Accepted (2026-12-06). Supersedes the "Terraform provisioning role" part of ADR-007. CI has run on GitHub since 2026-12-06; the plan role is not created.
- **Context:** The repository had no CI. ADR-007 imagined a CI role that could apply infrastructure. Such a role needs broad write access, including IAM, and on a repository without enforceable branch protection that is a large standing risk.
- **Decision:**
  - `terraform-ci.yml` runs format, validate, tests, TFLint and Trivy on pull requests and pushes to `main` that change Terraform files, with no AWS access at all.
  - `terraform-plan.yml` runs read-only plans from `main` only, by hand (the weekly drift schedule was removed on 2026-12-22 until the plan role is created), using a role that cannot change anything. It publishes resource addresses, never the plan itself.
  - `terraform apply` is run by the operator from a workstation.
- **Alternatives considered:**
  - Apply from CI after approval: the standard at larger scale, but it needs protected branches and environments to be safe, which this repository's plan does not provide.
  - Plan on pull requests: would give AWS credentials and state access to unmerged code.
  - Post the plan as a pull request comment: plans can contain sensitive values.
- **Consequences:** Applies depend on the operator's credentials, which are currently the weakest part of the system. Drift is detected within a week, not prevented. Revisit when branch protection is available.

---

## ADR-019: Build once and promote; roll back by rebuilding a commit

- **Status:** Accepted (2026-12-06). Live in the site repository since 2026-12-08.
- **Context:** The site workflow uploaded the repository folder separately to dev and to prod, with no validation and no check afterwards. A release mixed new HTML with a cached old stylesheet in visitors' browsers.
- **Decision:** A build step produces one artifact containing only site files and a `build-info.json` with the commit. Dev receives it and is smoke tested. A manual run promotes the same artifact to prod. Assets upload before pages; pages are sent `no-cache`; the pipeline waits for the invalidation and then verifies the live site reports the expected commit. Rollback is a separate manual workflow that rebuilds a chosen commit and deploys it the same way.
- **Alternatives considered:**
  - Content-hashed asset filenames with long cache lifetimes: the better long-term answer, but it needs a real build tool. A `?v=` query string and short lifetimes are enough for a hand-written site.
  - Roll back by restoring S3 object versions: possible, but it needs permissions the deploy role does not have and restores file by file.
  - Keep artifacts for rollback: GitHub artifacts expire, so a rollback path that depends on them eventually fails.
- **Consequences:** Rollback depends on the old commit still building with the current build script. A deployment takes longer because it waits for the invalidation. The site must pass a link check to deploy.

---

## ADR-020: Accept three scanner findings for now

- **Status:** Accepted (2026-12-06). Review before hosting a paying customer.
- **Context:** Trivy reports CloudFront access logging disabled (AWS-0010), no WAF (AWS-0011) and no customer-managed KMS key on buckets (AWS-0132).
- **Decision:** Accept all three and list them in `.trivyignore` with reasons, so the scan stays meaningful for anything new.
- **Reasoning:** Logging adds a bucket and storage that nobody would review yet. A web ACL has a fixed monthly charge per distribution, and these sites accept only `GET` and `HEAD` against a private origin. Site content is public, so a managed key adds cost without protecting a secret.
- **Consequences:** Less evidence after an incident and less defence in depth. The state bucket is the best candidate for a customer-managed key later. Detail in [SECURITY.md](SECURITY.md).

---

## ADR-021: Track the environments' non-secret variable files

- **Status:** Accepted by the maintainer before this review; recorded 2026-12-06. The repository was made public later that day with these files and their history, so the values below are now public. They are identifiers, not credentials; the history was scanned for access keys and private keys and none were found.
- **Context:** `.gitignore` ignores every `*.tfvars` file except three that are explicitly allowed: bootstrap, dev and prod. They contain the AWS account ID, the hosted zone ID and GitHub repository IDs.
- **Decision:** Keep tracking them. They make the environments reproducible from the repository alone, and none of the values is a credential.
- **Alternatives considered:** Untrack them and keep only `.example` files: cleaner for a public repository, but the real values then live only on one laptop. Supplying values through CI variables: there is no CI apply.
- **Consequences:** The account ID and zone ID are in Git history. If the repository is made public they become public; removing them afterwards requires rewriting history. Example files now exist beside each real one, so either choice is ready.

---

## Template for new decisions

```markdown
## ADR-0XX: <Title>

- **Status:** Proposed | Accepted | Superseded by ADR-0YY | Deprecated
- **Context:** What problem or force prompted this?
- **Decision:** What was decided?
- **Alternatives considered:** What else was evaluated and why it lost.
- **Consequences:** What becomes easier, harder, or newly required.
```
