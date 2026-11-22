# BrinovaX Hosting — Progress Tracker

> Last updated: 2026-11-09
> Current phase: **Phase 1 — AWS and Terraform Foundation** (in progress)
> Active task: **Step 1.7 — Verify state locking**, then **Step 1.8 — GitHub OIDC provider**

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

**Status: Decisions accepted. Documentation written 2026-10-27; commit not yet confirmed.**

| Task | State | Evidence |
|---|---|---|
| Define vision and MVP scope | Verified complete | [MVP.md](MVP.md) |
| Define core architecture | Verified complete | [ARCHITECTURE.md](ARCHITECTURE.md) |
| Record architectural decisions | Implemented | [DECISIONS.md](DECISIONS.md) ADR-001 to ADR-013 |
| Define cost thresholds | Implemented | [COST_MANAGEMENT.md](COST_MANAGEMENT.md) |
| Commit documentation to repository | In progress | Staged 2026-11-09; first commit blocked by a stray nested `.git` in `bootstrap/` (to be removed) |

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
| 1.5e | State bucket: least-privilege IAM | Planned | Delivered with the Terraform role in 1.9; must exclude `s3:DeleteBucket` |
| 1.5f | State bucket: deletion safeguards | Implemented | `prevent_destroy = true`, `force_destroy = false` (default). Terraform-side only; IAM layer pending in 1.9 (see ADR-014) |
| 1.5g | Bootstrap local-state protection / migration plan | Verified complete | ADR-014 written 2026-10-31; executed 2026-11-09 (see 1.6) |
| 1.6 | Configure S3 remote backend with `use_lockfile = true` | Tested | `backend "s3"` added to bootstrap (key `bootstrap/terraform.tfstate`, `encrypt`, `use_lockfile`). `init -migrate-state` run 2026-11-09; `aws s3 ls` shows the object; plan against remote backend is clean. Local `terraform.tfstate` and `.backup` removed; off-repo safety copy retained for one week. |
| 1.7 | Verify state locking blocks concurrent runs | **In progress** | Test: hold `apply` at its prompt in one terminal, run `plan` in another, expect a lock error. Not yet run. |
| 1.8 | GitHub Actions OIDC provider in IAM | Planned | See ADR-006 |
| 1.9 | Terraform provisioning IAM role (trust + permissions) | Planned | See ADR-007 |
| 1.10 | Security validation of Phase 1 resources | Planned | |
| 1.11 | Phase 1 acceptance testing and understanding review | Planned | |

### Phase 1 Blockers
- Stray nested `.git` directory inside `bootstrap/` (zero commits) prevents `git add`. Remove it, then commit.
- Budget in account does not match ADR-013. Decide which is correct before closing 1.4.

### Phase 1 Risks
- Bootstrap local state is a single point of failure until a protection strategy is in place (1.5g).
- OIDC trust policy `sub` condition must be exact; a wildcard is a critical misconfiguration.

---

## Phase 2 — Private S3 Infrastructure
**Status: Planned.** First private website bucket via Terraform.

## Phase 3 — CloudFront and OAC
**Status: Planned.** Secure delivery from a private S3 origin.

## Phase 4 — DNS, ACM, and HTTPS
**Status: Planned.** Custom domain, `us-east-1` certificate, HTTPS.

## Phase 5 — GitHub Actions CI/CD
**Status: Planned.** Test, build, and dev deployment automation.

## Phase 6 — Development and Production
**Status: Planned.** Separate environments, protected promotion, rollback.

## Phase 7 — Reusable Terraform Modules
**Status: Planned.**

## Phase 8 — Automated Customer Provisioning
**Status: Planned.**

Scope additions:
- Create each customer's GitHub environments and environment variables (role ARN, bucket name, distribution id) automatically from Terraform outputs, instead of by hand. Added 2026-11-21.

## Phase 9 — Monitoring, Security, and Recovery
**Status: Planned.**

## Phase 10 — Business and Production Readiness
**Status: Planned.**

---

## Open Questions

- Budgets: keep $15/$20 as created in the console, or change to the $25 plan with $5/$10/$20 actual and $25 forecast alerts per ADR-013? Whichever wins, the other document changes.

- Which domain will the MVP use, and where is it registered?
- Is the GitHub repository public or private, and does the plan support required environment protections (relevant to ADR-009)?
- Primary AWS region for non-CloudFront resources?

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

## Interview Review Log

After each milestone, record the questions asked and whether the answers were satisfactory.

| Date | Milestone | Questions covered | Result |
|---|---|---|---|
| 2026-10-31 | Bootstrap config complete | Why BPA accepts a Deny with `Principal: *`; what is lost when local state is deleted; bucket policy vs IAM policy | First attempts incomplete on all three; corrected after explanation. Terraform-vs-IAM protection distinction stated correctly on second attempt. |
| 2026-11-03 | First plan review | Implicit dependency order; what a second plan shows; cost of hardcoding an ARN | 1 and 2 correct; 3 half right (missed single-source-of-truth argument). |
| 2026-11-09 | From-memory rebuild | 18 single-part questions covering providers, version constraints, resource structure, sub-resource references, policy data source, backend block, key naming, locking | Most correct first try. Missed: backend block location (said `provider`, is `terraform`); `use_lockfile` needed a hint; outputs consumer needed a hint. |
