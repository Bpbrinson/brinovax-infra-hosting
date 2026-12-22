# BrinovaX Hosting — Progress Tracker

> Last updated: 2026-12-06
> Current position: Phases 2 to 7 are built and live. A hardening pass (2026-12-06) is in code on the `feat/platform-hardening` branch, tested offline, and waiting for review, apply and push.
> Active tasks: see [BRANDON_ACTION_CHECKLIST.md](../BRANDON_ACTION_CHECKLIST.md).
>
> Note on the 2026-12-06 update: statuses below were reconciled against the live account with read-only checks. Nothing was moved to **Verified complete** in that pass, because that state requires the maintainer's demonstrated understanding. Items with evidence are marked **Tested**. Evidence is in [TEST_RESULTS.md](TEST_RESULTS.md).

## Status Vocabulary

A task moves through these states. Code existing is not completion.

| State | Meaning |
|---|---|
| Planned | Defined, not started |
| In progress | Being worked on |
| Implemented | Code or configuration exists |
| Tested | Behaviour verified with evidence |
| **Verified complete** | Acceptance criteria met, documented, and understanding demonstrated |

## Phase Advancement Rules

A phase closes only when all of the following are true:

1. All required tasks are Verified complete.
2. Infrastructure has been validated with tests, not assumptions.
3. Security requirements have been reviewed.
4. Documentation is updated.
5. The maintainer has demonstrated understanding (interview-style review).
6. Blockers are resolved.
7. The maintainer explicitly approves moving forward.

---

## Phase 0 — Architecture and Planning

**Status: Decisions accepted. Documentation committed.**

| Task | State | Evidence |
|---|---|---|
| Define vision and MVP scope | Verified complete | [MVP.md](MVP.md) |
| Define core architecture | Verified complete | [ARCHITECTURE.md](ARCHITECTURE.md) |
| Record architectural decisions | Implemented | [DECISIONS.md](DECISIONS.md) ADR-001 to ADR-021 |
| Define cost thresholds | Implemented | [COST_MANAGEMENT.md](COST_MANAGEMENT.md) |
| Commit documentation to repository | Tested | Documents are tracked in Git (checked 2026-12-06) |

---

## Phase 1 — AWS and Terraform Foundation

**Status: In progress.**

| Step | Task | State | Evidence / Notes |
|---|---|---|---|
| 1.1 | Install AWS CLI, Terraform, Git | Verified complete | Confirmed by maintainer |
| 1.2 | Verify AWS identity; create dedicated BrinovaX CLI profile | Verified complete | Confirmed by maintainer |
| 1.3 | Create GitHub repository | Verified complete | Confirmed by maintainer |
| 1.4 | AWS Budget alerts ($5/$10/$20 actual, $25 forecast) | Implemented | `describe-budgets` 2026-11-09 shows two budgets: `brinovax-brinovax-budget-dev` ($15, alerts at 100% actual and 80% forecast) and `My Monthly Cost Budget` ($20, alerts at 85%/100% actual, 100% forecast). **Does not match ADR-013** ($25 with $5/$10/$20 actual + $25 forecast). Reconcile: change the budget or amend the ADR. Email subscription confirmation not yet verified. |
| 1.5 | Terraform remote-state bootstrap (`bootstrap/`) | **Verified complete** | Applied 2026-11-04 (5 resources). Rebuilt from memory 2026-11-09 and reconciled to live state with a zero-change plan (one intentional `sid` rename). Bucket `brinovax-state-bucket-7598`, us-east-1. |
| 1.5a | State bucket: versioning | Verified complete | `get-bucket-versioning` → `Enabled` |
| 1.5b | State bucket: server-side encryption | Verified complete | `get-bucket-encryption` → `AES256` default |
| 1.5c | State bucket: Block Public Access | Verified complete | `get-public-access-block` → all four true |
| 1.5d | State bucket: HTTPS-only bucket policy | Verified complete | `get-bucket-policy` shows Deny `s3:*` when `aws:SecureTransport` = false on bucket and `/*` ARNs. Negative test: `list-objects --endpoint-url http://` as an AdministratorAccess user → `AccessDenied ... explicit deny in a resource-based policy`. HTTPS call succeeds. |
| 1.5e | State bucket: least-privilege IAM | Tested (partly) | Policy simulation 2026-12-06: both deploy roles are denied read, write and list on the state bucket. The operator identity is still an administrator; see [SECURITY.md](SECURITY.md). |
| 1.5f | State bucket: deletion safeguards | Implemented | `prevent_destroy = true`, `force_destroy = false` (default). Terraform-side only. A lifecycle rule keeping the 10 newest state versions is in code (ADR-017), not applied. |
| 1.5g | Bootstrap local-state protection / migration plan | Verified complete | ADR-014 written 2026-10-31; executed 2026-11-09 (see 1.6) |
| 1.6 | Configure S3 remote backend with `use_lockfile = true` | Tested | `backend "s3"` added to bootstrap (key `bootstrap/terraform.tfstate`, `encrypt`, `use_lockfile`). `init -migrate-state` run 2026-11-09; `aws s3 ls` shows the object; plan against remote backend is clean. Local `terraform.tfstate` and `.backup` removed; off-repo safety copy retained for one week. |
| 1.7 | Verify state locking blocks concurrent runs | **Done** | Run by the maintainer on 2026-12-22 on dev: `apply` held at its prompt, a second `plan` was refused. Result reported by the maintainer; the terminal output was not captured. Earlier note: Test: hold `apply` at its prompt in one terminal, run `plan` in another, expect a lock error. Still not run as of 2026-12-06 (checklist P1-4). Both backends are confirmed to set `use_lockfile = true`. |
| 1.8 | GitHub Actions OIDC provider in IAM | Tested | Provider exists in the account and both deploy roles federate through it (read-only check 2026-12-06). It was created outside this repository's Terraform. |
| 1.9 | Terraform provisioning IAM role (trust + permissions) | Replaced | Not built. ADR-018: apply stays manual; a read-only plan role is in code ([modules/github-terraform-plan-role](../modules/github-terraform-plan-role/README.md)), not applied. |
| 1.10 | Security validation of Phase 1 resources | Tested | `tests/aws-readonly-checks.sh` 2026-12-06: state bucket checks all pass. |
| 1.11 | Phase 1 acceptance testing and understanding review | Planned | |

### Phase 1 Blockers
- Budget in account does not match ADR-013. Decide which is correct before closing 1.4.
- Operator IAM user has administrator rights, long-lived keys and no MFA (found 2026-12-06).

### Phase 1 Risks
- Bootstrap local state is a single point of failure until a protection strategy is in place (1.5g).
- OIDC trust policy `sub` condition must be exact; a wildcard is a critical misconfiguration.

---

## Phase 2 — Private S3 Infrastructure
**Status: Tested.** Private site bucket per environment, live. Read-only checks 2026-12-06: Block Public Access, versioning, encryption and HTTPS-only policy confirmed; anonymous S3 requests return 403. Module: [s3-static-site](../modules/s3-static-site/README.md). In code, not applied: ownership controls, lifecycle expiry.

## Phase 3 — CloudFront and OAC
**Status: Tested.** Distribution per environment with OAC, live. Confirmed: SigV4 signing always on, HTTPS redirect, bucket policy names only its own distribution. In code, not applied: security headers, custom error page, HTTP/3.

## Phase 4 — DNS, ACM, and HTTPS
**Status: Tested.** `portfolio.brinovax.com` and `dev.portfolio.brinovax.com` serve over HTTPS with valid certificates (smoke test 2026-12-06). Route 53 only; external DNS is not supported.

## Phase 5 — GitHub Actions CI/CD
**Status: Implemented.** A basic deploy workflow is live and has deployed both environments. The rebuilt pipeline (build, artifact, smoke test, rollback) and this repository's Terraform CI are in code and have not run on GitHub.

## Phase 6 — Development and Production
**Status: Partly tested.** Separate environments, roles and state are live; policy simulation shows each role is denied on the other environment. Not done: an enforced production gate (ADR-009 not met), a live negative test, a rollback test.

## Phase 7 — Reusable Terraform Modules
**Status: Implemented.** Three building-block modules are live. The wrapper module, tests and READMEs are in code. 36 Terraform test runs pass offline.

## Phase 8 — Automated Customer Provisioning
**Status: Implemented (local generation only).** `scripts/New-CustomerConfig.ps1` generates a customer's dev and prod configuration; tested with a throwaway customer. No second customer has been provisioned. [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md) is written and unrehearsed.

Scope additions:
- Create each customer's GitHub environments and environment variables (role ARN, bucket name, distribution id) automatically from Terraform outputs, instead of by hand. Added 2026-11-21. Still planned.

## Phase 9 — Monitoring, Security, and Recovery
**Status: Documented, mostly not built.** [SECURITY.md](SECURITY.md), [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md) and [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md) are written. No uptime alerting. No recovery procedure has been rehearsed.

## Phase 10 — Business and Production Readiness
**Status: Planned.**

---

## Open Questions

- ~~Budgets: keep $15/$20 as created in the console, or change to the $25 plan with $5/$10/$20 actual and $25 forecast alerts per ADR-013? Whichever wins, the other document changes.~~ Answered 2026-12-21: keep the $15 and $20 budgets; ADR-013 was corrected to describe them.

- ~~Which domain will the MVP use?~~ Answered: `portfolio.brinovax.com`, in a Route 53 zone in this account.
- ~~Is the GitHub repository public or private, and does the plan support required environment protections?~~ Answered 2026-12-06: both repositories were private on the Free plan, which does **not** support environment protection rules or branch protection. Later that day the infrastructure repository was made public; the site repository, which holds the deploy workflow, is still private. How to enforce the production gate is now the open question (checklist P1-1).
- ~~Primary AWS region?~~ Answered: `us-east-1` for everything.
- Should the tracked `terraform.tfvars` files stay tracked if the repository becomes public (ADR-021)?
- Which license, if any?

## Lessons Learned

Record what went wrong, what was non-obvious, and what you would do differently.

| Date | Lesson |
|---|---|
| 2026-10-28 | `terraform validate` checks syntax and types, not meaning. `.id` passed validate where `.json` was required; a swapped `variable`/`values` in a condition also passes. Only `plan` output and behavioral tests prove correctness. |
| 2026-10-29 | The Effect field was set to `Action`, then `Allow`, on the HTTPS guardrail across rewrites. An Allow with `Principal: "*"` would have granted anonymous unencrypted access. Guardrails are always Deny. |
| 2026-10-30 | Bootstrap local state is not "backed up in S3" until it is deliberately migrated. Until then it lives only on one laptop. |
| 2026-10-31 | `prevent_destroy` protects against Terraform only. Console, CLI, and other configurations are stopped only by IAM. Versioning covers bad writes. |
| 2026-11-09 | Terraform identifies resources by address (type + name). Renaming a resource in code plans a destroy and create, not a rename. Rebuilt config had to match `terraform state list` exactly. |
| 2026-11-09 | A plan summary counts managed resources only; data sources are read, not created (5, not 6). |
| 2026-11-09 | `AccessDenied ... explicit deny in a resource-based policy` names the layer that refused. Read the last clause first when troubleshooting. |
| 2026-12-02 | The live site showed a broken layout after a deployment: new HTML, old `style.css` from the browser cache. Files uploaded without a `Cache-Control` header are cached by browsers on their own terms, and a CloudFront invalidation does not reach a browser. Fix: version the asset URL (`?v=`) and send pages as `no-cache`. |
| 2026-12-06 | A private bucket returns 403, not 404, for a missing key when the caller lacks `s3:ListBucket`. That is S3 refusing to confirm whether the object exists. |
| 2026-12-06 | An environment-based OIDC subject contains no branch. Restricting which branch may use an environment is a GitHub setting, not something the AWS trust policy can see, and it is not available on a free private repository. |
| 2026-12-06 | Changing a provider's `default_tags` made a bucket policy show as "known after apply": the data source depended on a resource with pending changes, so Terraform deferred reading it. A noisy plan hides real changes; keep refactors and cosmetic changes in separate applies. |

## Interview Review Log

After each milestone, record the questions asked and whether the answers were satisfactory.

| Date | Milestone | Questions covered | Result |
|---|---|---|---|
| 2026-10-31 | Bootstrap config complete | Why BPA accepts a Deny with `Principal: *`; what is lost when local state is deleted; bucket policy vs IAM policy | First attempts incomplete on all three; corrected after explanation. Terraform-vs-IAM protection distinction stated correctly on second attempt. |
| 2026-11-03 | First plan review | Implicit dependency order; what a second plan shows; cost of hardcoding an ARN | 1 and 2 correct; 3 half right (missed single-source-of-truth argument). |
| 2026-11-09 | From-memory rebuild | 18 single-part questions covering providers, version constraints, resource structure, sub-resource references, policy data source, backend block, key naming, locking | Most correct first try. Missed: backend block location (said `provider`, is `terraform`); `use_lockfile` needed a hint; outputs consumer needed a hint. |
