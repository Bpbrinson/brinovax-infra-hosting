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
- **Decision:** A standalone `infrastructure/bootstrap/` configuration with **local state** creates the state bucket. All other configurations use that bucket as their S3 backend.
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

---

## ADR-012: ACM certificates in us-east-1 with DNS validation

- **Status:** Accepted (Phase 0)
- **Context:** CloudFront only accepts ACM certificates from `us-east-1`. Email validation does not auto-renew reliably.
- **Decision:** Provision a dedicated `us-east-1` provider alias in Terraform for ACM, use DNS validation.
- **Consequences:** Terraform configurations need two provider configurations if the primary region differs. Customers on external DNS must add a validation CNAME.

---

## ADR-013: $25/month development budget with tiered alerts

- **Status:** Accepted (Phase 0)
- **Context:** Learning environment; costs must stay visible and small.
- **Decision:** AWS Budgets at $25 monthly with alerts at $5, $10, $20 actual and $25 forecasted.
- **Consequences:** Budgets alert but do not enforce. Resources must be designed for near-zero idle cost. Details in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).

---

## ADR-014: Migrate bootstrap local state into the state bucket it creates

- **Status:** Accepted (Phase 1, 2026-10-31)
- **Context:** The `infrastructure/bootstrap/` configuration creates the remote-state S3 bucket (ADR-004). It cannot store its own state in that bucket on the first run, so it starts with a local `terraform.tfstate`. That file is the only record linking the bootstrap configuration to the real bucket. ADR-004 requires a verified protection or migration strategy before the local file is ever deleted.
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

## Template for new decisions

```markdown
## ADR-0XX: <Title>

- **Status:** Proposed | Accepted | Superseded by ADR-0YY | Deprecated
- **Context:** What problem or force prompted this?
- **Decision:** What was decided?
- **Alternatives considered:** What else was evaluated and why it lost.
- **Consequences:** What becomes easier, harder, or newly required.
```
