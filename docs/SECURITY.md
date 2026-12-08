# Security

How the platform is protected, who can do what, what has been proven, and what is knowingly left open. Last reviewed 2026-12-06.

Statements here are tied to evidence in [TEST_RESULTS.md](TEST_RESULTS.md). Where a control exists in code but is not applied yet, it says so.

## 1. Security model in one page

| Layer | Control | Where it is defined |
|---|---|---|
| Content storage | Private S3 bucket. All four Block Public Access settings on, ACLs disabled, HTTPS-only policy, default encryption, versioning. | [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf) |
| Origin access | Only CloudFront can read the bucket, and only the one distribution named in the bucket policy (`AWS:SourceArn`). CloudFront signs origin requests with SigV4 through Origin Access Control. | [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf), [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) |
| Transport | HTTP redirects to HTTPS. Minimum TLS 1.2 (`TLSv1.2_2021`) on custom domains. ACM certificate, DNS-validated, auto-renewing. | [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) |
| Browser protections | AWS managed `SecurityHeadersPolicy` (HSTS, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`). **In code, not applied yet.** | [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) |
| Deployment identity | GitHub Actions OIDC. No stored AWS keys. One role per environment, trusted by one exact subject. | [modules/github-deploy-role/main.tf](../modules/github-deploy-role/main.tf) |
| Deployment permissions | Each role: list, read, write and delete objects in its own bucket; create and read invalidations on its own distribution. Nothing else. | same |
| Terraform state | Private, versioned, encrypted bucket with an HTTPS-only policy and `prevent_destroy`. One state file per environment. S3 native locking. | [bootstrap/main.tf](../bootstrap/main.tf) |
| Pipeline | Infrastructure CI has no AWS access. Actions pinned to commit SHAs. Minimal `permissions` per job. | [.github/workflows](../.github/workflows) |

## 2. Permission matrix

What each identity can do. "Own" means the bucket and distribution of the same environment.

| Identity | How it authenticates | Can | Cannot | Evidence |
|---|---|---|---|---|
| Website visitor | None (anonymous) | `GET`/`HEAD` through CloudFront over HTTPS | Reach S3 directly; use any other HTTP method | Direct S3 request returns 403; see `aws-readonly-checks` |
| CloudFront service (per distribution) | Service principal, SigV4, `AWS:SourceArn` condition | `s3:GetObject` on its own bucket | Read any other bucket; list or write | Bucket policy read back and compared to the distribution ARN |
| `brinovax-<customer>-dev-deploy` | OIDC, subject `...:environment:dev` | `s3:ListBucket`, `GetObject`, `PutObject`, `DeleteObject` on the dev bucket; `cloudfront:CreateInvalidation`, `GetInvalidation` on the dev distribution | Anything on prod; anything on the state bucket; bucket policy changes; IAM; DNS; any other service | Policy simulation: 52 checks passed |
| `brinovax-<customer>-prod-deploy` | OIDC, subject `...:environment:prod` | The same actions on the prod bucket and distribution | Anything on dev, state, IAM, DNS | Same |
| `brinovax-terraform-plan` (**not created yet**) | OIDC, subject `...:environment:terraform-plan` in the infra repository | Read Terraform state; write and delete `*.tflock` objects only; read the configuration of `brinovax-*` buckets, CloudFront, ACM, Route 53 and `brinovax-*` roles | Change any resource; read website objects; write state | Policy content asserted offline. Never exercised against AWS. |
| Operator (IAM user, `Admin` group) | Long-lived access keys, **no MFA** | Everything in the account | Nothing is denied | Observed 2026-12-06. This is the largest open risk; see section 5. |
| Infrastructure CI (`terraform-ci.yml`) | None | Read the repository | Reach AWS at all | Workflow has no `id-token` permission and no credential step |

## 3. Environment isolation

Dev and prod are separated at four points:

1. **Resources.** Separate bucket, distribution, certificate, DNS records and IAM role.
2. **IAM.** The dev role's policy names only dev ARNs. There is no wildcard resource on any S3 or CloudFront statement.
3. **Trust.** Each role's trust policy uses `StringEquals` on one subject and on the audience `sts.amazonaws.com`. No `StringLike`, no wildcard.
4. **State.** Separate state keys. Each root refuses a variable file meant for the other environment: `environment` must equal the directory's environment, and the OIDC subject must end with `:environment:<that environment>` ([variables.tf](../customers/brandon_portfolio/dev/variables.tf)).

What is shared, and therefore the honest limit of the isolation:

- One AWS account. An identity with broad account permissions (the operator) reaches both environments.
- One state bucket. Anyone who can read it can read every environment's state.
- One Route 53 hosted zone and one GitHub OIDC provider.

Separate AWS accounts per environment would remove the first three. That is listed as a future improvement, not built.

## 4. Proof that isolation holds

### Done: policy simulation (no resources touched)

[tests/iam-isolation-checks.sh](../tests/iam-isolation-checks.sh) asks IAM to evaluate each role's policies with `iam:SimulatePrincipalPolicy` and reads each trust policy. Result on 2026-12-06: 52 passed, 0 failed. It showed, for each role:

- allowed: its six actions on its own bucket and distribution;
- implicit deny: the same actions on the other environment, on the state bucket, `s3:PutBucketPolicy` on its own bucket, `iam:CreateRole`, `route53:ChangeResourceRecordSets`;
- trust: exactly one subject, ending in its own environment, compared with `StringEquals`, with the audience pinned.

The limit: a simulation evaluates policies. It is strong evidence, but it is not an attempt with real credentials.

### Done: direct origin access

[tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh) sends an anonymous HTTPS request to each bucket's regional endpoint and expects 403. Passed for dev and prod.

### Not done: live negative test (needs your approval)

The acceptance criterion in [MVP.md](MVP.md) is a failing attempt with real credentials. That requires a workflow run that assumes the dev role and tries to write to prod. It was not run, because it needs a workflow on GitHub and an attempted write against production, both outside what this work was allowed to do.

The test is ready: `.github/workflows/isolation-test.yml` in the site repository, started by hand. It assumes the **dev** role, proves the credentials work by listing the dev bucket, then tries `aws s3 cp` of a small text file to the **prod** bucket and `aws cloudfront create-invalidation` on the **prod** distribution. It passes only if both return `AccessDenied`. If the control works, nothing is written. If it fails, one harmless text file lands in prod and you have found a real problem. Running it is task P1-2 in [BRANDON_ACTION_CHECKLIST.md](../BRANDON_ACTION_CHECKLIST.md).

## 5. Open risks

Ordered by how much they matter.

| Risk | Why it matters | What closes it |
|---|---|---|
| Operator IAM user with admin rights, long-lived keys and no MFA (root was secured on 2026-12-06: MFA on, no access keys) | One leaked key is full control of the account, including every bucket, the state and DNS. Every other control in this document sits below this one. | Checklist P0-1 |
| No enforced production gate | On a free private repository there are no environment reviewers and no branch policy. A workflow on any branch that names `environment: prod` receives the prod role. The current gate is the `if:` condition in the workflow file, which is editable by anyone with write access. With one maintainer the practical exposure is small, but it is not the boundary ADR-009 describes. | Checklist P1-1 |
| No access logging and no CloudTrail review | If something were misused, there may be no record to investigate. CloudTrail was not audited. | Checklist P3-2 |
| No Terraform-managed alerting | An outage or an error spike would be noticed by a visitor first. | Checklist P3-2 |
| `prevent_destroy` is Terraform-side only | It stops a plan from destroying a bucket. It does not stop a console or CLI deletion by an admin identity. | Closing the first risk; optionally a bucket policy `Deny` on `s3:DeleteBucket` |

## 6. Accepted risks

These are the three findings listed in [.trivyignore](../.trivyignore). Each is a decision, not an oversight (ADR-020). Revisit all three before hosting a paying customer.

| Finding | Decision | Reasoning | Revisit when |
|---|---|---|---|
| AWS-0010: CloudFront access logging off | Accepted for now | Standard logging needs a separate log bucket and adds storage. With no one reviewing logs, they would be cost without benefit. | Monitoring is set up, or a customer needs traffic records |
| AWS-0011: no WAF web ACL | Accepted | A web ACL costs about $5 a month plus $1 per rule, per distribution, before requests. The sites are static, allow `GET` and `HEAD` only, and have a private origin, so the attack surface a WAF protects is small. | A site adds forms, logins or an API behind the same distribution, or sees abusive traffic |
| AWS-0132: SSE-S3 instead of a customer-managed KMS key | Accepted for site buckets | Site content is public by design. A CMK costs $1 a month per key plus request charges and needs a key policy for CloudFront. | Worth reconsidering for the state bucket, which holds resource metadata |

Prices above are AWS list prices as understood at the time of writing. Check the pricing pages before relying on them.

## 7. Secrets and sensitive data

- No AWS credentials are stored in either repository or in GitHub secrets. Workflows read non-secret environment **variables** (role ARN, bucket name, distribution ID, site URL).
- `.gitignore` excludes state files, plan files, `.env`, keys and all `*.tfvars` except three explicitly allowed files. Those three hold identifiers (account ID, hosted zone ID, repository IDs), not credentials. Whether they should stay tracked if the repository goes public is task P2-1.
- The plan workflow never prints or uploads a plan. It publishes only resource addresses and the action (create, update, delete) to the job summary, then deletes the plan file.
- Terraform state for these resources contains no passwords or keys. It does contain ARNs and the account ID, and it is readable only with access to the state bucket.

## 8. Reporting a problem

This is a single-maintainer project. If you find a security issue, contact the maintainer privately through the contact details on the portfolio site. Do not open a public issue for it.
