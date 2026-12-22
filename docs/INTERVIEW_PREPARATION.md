# Interview Preparation

This guide covers the BrinovaX hosting platform as it stands on the `feat/platform-hardening` branch. It is a study guide, not a record of what I know. Code existing in the repository does not mean I understand it. Nothing here is marked as mastered, and a topic only counts as learned when I can explain it aloud, without notes, to someone who pushes back.

## How to use this guide

1. Pick one category. Open the files listed under "Relevant files" and read them first.
2. Cover the rest of the section. Answer each interview question aloud, in full sentences, as if an interviewer were listening.
3. Only then read "A strong answer includes" and compare. Write down what I missed.
4. Do the practice exercise. All of them are read-only or run in the offline tests. None of them changes production.
5. Come back a few days later and repeat without reading the files first.

Three rules for the interview itself:

- Say what is implemented, what is verified, and what is neither. Several features in this repository are written and tested offline but not yet applied to AWS. [COMPLETION_REPORT.md](COMPLETION_REPORT.md) and [TEST_RESULTS.md](TEST_RESULTS.md) hold the current status. Check them before any interview, because the status will change as I apply things.
- Name the weaknesses before the interviewer finds them. This guide lists them on purpose.
- If I do not know, say so, then say how I would find out.

Site-repo files named below (for example `.github/workflows/deploy.yml`) live in the separate `brinovax-portfolio-site` repository, so they are not linked.

---

## 1. Terraform fundamentals

**Relevant files**

- [customers/brandon_portfolio/dev/providers.tf](../customers/brandon_portfolio/dev/providers.tf)
- [customers/brandon_portfolio/dev/main.tf](../customers/brandon_portfolio/dev/main.tf)
- [customers/brandon_portfolio/dev/variables.tf](../customers/brandon_portfolio/dev/variables.tf)
- [customers/brandon_portfolio/dev/terraform.tfvars.example](../customers/brandon_portfolio/dev/terraform.tfvars.example)
- [modules/s3-static-site/variables.tf](../modules/s3-static-site/variables.tf)
- [tests/run-offline.sh](../tests/run-offline.sh)

**What I implemented**

- Root configurations for `bootstrap`, `customers/brandon_portfolio/dev`, `customers/brandon_portfolio/prod` and `platform/ci-roles`, each with its own backend key.
- Version constraints: Terraform `~> 1.11`, AWS provider `~> 6.0`, random provider `~> 3.0`, with committed `.terraform.lock.hcl` files.
- Input validation on variables such as `customer_name` (regex and length), `environment` (dev or prod), `price_class` and `domain_name`.
- Provider `default_tags` in the environment roots (`ManagedBy`, `Project`).

**Why it was built this way**

- Pessimistic version constraints plus a lock file give repeatable runs. The trade-off is that upgrades are a deliberate task, not something that happens on its own.
- Validation fails at plan time with a readable message. The alternative is an AWS API error halfway through an apply, after some resources already exist.
- One root per environment keeps the blast radius of any single `terraform apply` small. The cost is some duplicated files.

**Concepts I must understand**

- The core workflow: `init`, `validate`, `plan`, `apply`, and what each one reads and writes.
- The difference between configuration, state, and real infrastructure, and that a plan is a comparison of all three.
- What `~> 1.11` and `~> 6.0` allow and forbid.
- What the lock file records (provider versions and hashes) and why it is committed.
- Variable precedence: defaults, `terraform.tfvars`, `-var`, environment variables.
- Data sources versus resources.

**Interview questions**

Beginner

1. What does `terraform plan` compare, and what does it not change?
2. In `customers/brandon_portfolio/dev/providers.tf`, what is the difference between the `required_providers` block and the `provider "aws"` block?

Intermediate

3. Why is `.terraform.lock.hcl` committed while the `.terraform/` directory is ignored?
4. The `environment` variable in the dev root has a default of `dev` and a validation that only accepts `dev`. Why have a variable at all if it can only hold one value?

Advanced

5. The same `data "aws_iam_policy_document"` can be fully known at plan time in one run and "known after apply" in another. What decides that, and why does it matter for reviewing a plan?
6. The AWS provider in the environment roots sets `default_tags`, and the modules also set `tags`. How are the two merged, and what plan noise can appear if the same key is set in both places?

**Troubleshooting scenario**

Symptom: `terraform init` in `customers/brandon_portfolio/prod` fails with "Failed to query available provider packages" or a checksum mismatch after pulling the branch on another machine.

Diagnostic path: read the error to see which provider and version. Compare the `required_providers` constraints with the versions in `.terraform.lock.hcl`. If the constraint changed and the lock file did not, run `terraform init -upgrade` on a branch and commit the lock file change. If the hashes are missing for the other operating system, run `terraform providers lock -platform=windows_amd64 -platform=linux_amd64` so CI on Linux and my Windows laptop agree.

**Common mistakes**

- Describing `terraform validate` as a check against AWS. It only checks syntax and internal consistency. It never calls AWS.
- Saying the lock file pins the Terraform version. It pins providers. `required_version` constrains Terraform itself.
- Treating a plan as proof the apply will work. IAM permissions, name collisions and service limits only show up on apply.

**A strong answer includes** (question 5)

- A data source is read during plan only when all of its arguments are known and nothing it depends on has pending changes.
- If a resource it references is being changed in the same plan, Terraform defers the read to apply, and everything derived from it shows as "known after apply".
- I saw this in this project: moving tags changed the bucket, which deferred the bucket policy document, and the plan showed the policy as changing even though the final JSON was identical.
- The fix was to keep the tags identical so the bucket had no pending change, which brought the plan back to only the intended changes.

**Practice exercise**

Run `bash tests/run-offline.sh` and, for each step it prints, say aloud what that command checks and whether it contacts AWS. Then run `terraform validate` in `modules/cloudfront` after temporarily setting `price_class` default to `PriceClass_999` and read the error. Revert the change.

---

## 2. Terraform modules

**Relevant files**

- [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf)
- [modules/static-site-hosting/variables.tf](../modules/static-site-hosting/variables.tf)
- [modules/static-site-hosting/outputs.tf](../modules/static-site-hosting/outputs.tf)
- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf)
- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf)
- [modules/github-deploy-role/main.tf](../modules/github-deploy-role/main.tf)
- [modules/static-site-hosting/tests/static_site_hosting.tftest.hcl](../modules/static-site-hosting/tests/static_site_hosting.tftest.hcl)

**What I implemented**

- Three single-purpose modules: `s3-static-site` (private bucket and its policy), `cloudfront` (distribution, OAC, certificate, DNS records) and `github-deploy-role` (OIDC role).
- A wrapper module, `static-site-hosting`, that wires the three together so an environment root is one module call.
- `moved` blocks in the dev and prod roots that relocate `module.website_storage`, `module.website_cdn` and `module.github_deploy` to `module.site.module.*`.
- `terraform test` suites for every module (36 test runs in total at the time of writing).

**Why it was built this way**

- The wrapper removes the chance of wiring a customer incorrectly, for example passing the dev distribution ARN to the prod bucket. The trade-off is one more layer to read through when debugging.
- The small modules stay usable on their own and stay easy to test in isolation.
- `moved` blocks let the refactor happen with no destroy and create. The plan showed 14 resources "has moved" and zero replacements. That plan has not been applied yet.

**Concepts I must understand**

- Module inputs, outputs, and why a child module cannot read a parent's values unless they are passed in.
- Resource addresses, and how nesting changes them (`module.site.module.website_storage.aws_s3_bucket.customer_bucket`).
- What a `moved` block does to state, and when it is safe to delete it.
- Why modules here do not contain `provider` or `backend` blocks.
- Composition versus one large module.

**Interview questions**

Beginner

1. What is the difference between a root module and a child module in this repository?
2. Name the outputs of `static-site-hosting` and say which later step uses each one.

Intermediate

3. Why does the bucket policy live in `s3-static-site` and not in the `cloudfront` module, even though it references the distribution ARN?
4. What would the plan have shown if I had wrapped the three modules without adding `moved` blocks?

Advanced

5. Walk through the order of operations I used to prove the wrapper refactor was safe before proposing an apply.
6. The wrapper passes `platform_tags` to the storage and CDN modules and a different `environment_tags` map to the deploy role. Why not just rely on the provider's `default_tags`?

**Troubleshooting scenario**

Symptom: after adding the wrapper, `terraform plan` in dev shows the bucket, distribution and role as "will be destroyed" and identical ones as "will be created".

Diagnostic path: this means the addresses changed and Terraform has no mapping. Run `terraform state list` to see the old addresses. Check that each `moved` block has the exact old address in `from` and the exact new one in `to`. With `prevent_destroy` on the bucket, the plan would fail outright, which is the guard doing its job. Do not apply. Fix the `moved` blocks until the plan reports moves and no destroys.

**Common mistakes**

- Saying `moved` moves the resource in AWS. It only changes the address recorded in state.
- Deleting `moved` blocks before every state that used the old address has been applied.
- Building one module with dozens of boolean switches instead of composing small ones.

**A strong answer includes** (question 5)

- Baseline first: a plan before any change showed "No changes" in bootstrap, dev and prod, so any later difference was caused by my edits.
- After the refactor, the plan showed 14 moves, 2 additions, 1 in-place change and 0 destroys in each environment, and I could name each of the three non-move changes.
- The first attempt showed 5 in-place changes. I traced the extras to tag differences and removed them.
- I am clear that this is plan evidence only. The apply is still mine to run, dev first.

**Practice exercise**

Without looking at the file, draw the module tree for the dev root on paper, with every input the wrapper passes down. Then open [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf) and correct the drawing.

---

## 3. Terraform state management

**Relevant files**

- [bootstrap/main.tf](../bootstrap/main.tf)
- [bootstrap/providers.tf](../bootstrap/providers.tf)
- [customers/brandon_portfolio/dev/providers.tf](../customers/brandon_portfolio/dev/providers.tf)
- [customers/brandon_portfolio/prod/providers.tf](../customers/brandon_portfolio/prod/providers.tf)
- [platform/ci-roles/providers.tf](../platform/ci-roles/providers.tf)
- [tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh)
- [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md)

**What I implemented**

- An S3 backend with `encrypt = true` and `use_lockfile = true`. Locking is S3 native. There is no DynamoDB table.
- Separate state keys: `bootstrap/terraform.tfstate`, `customers/brandon_portfolio/dev/terraform.tfstate`, `customers/brandon_portfolio/prod/terraform.tfstate`, and `platform/ci-roles/terraform.tfstate` (defined, not yet initialised).
- A state bucket with versioning, SSE-S3, Block Public Access, a TLS-only bucket policy and `prevent_destroy`.
- A lifecycle rule (planned, not applied) that expires noncurrent state versions after 90 days while always keeping the newest 10.

**Why it was built this way**

- One state per environment means a mistake in dev cannot corrupt prod state, and each plan is small and fast. The cost is that nothing crosses environments automatically.
- S3 native locking removes a DynamoDB table to pay for and manage. It needs Terraform 1.10 or later, which the version constraint already requires.
- All states share one bucket. That is simple, and it is also a real limit: anyone who can read the bucket can read every environment's state.

**Concepts I must understand**

- What state contains and why it can hold sensitive values.
- How `use_lockfile` works: a `.tflock` object written with a conditional put, removed on completion.
- What happens on a crashed run and when `terraform force-unlock` is appropriate.
- How S3 versioning gives state recovery, and what the lifecycle rule takes away.
- The bootstrap problem: the state bucket's own state lives in the bucket it creates.
- State drift and how a plan detects it.

**Interview questions**

Beginner

1. What is Terraform state for, and why not keep it on my laptop?
2. Where is the prod state stored, and what stops two people applying at the same time?

Intermediate

3. Why did I choose S3 native locking over a DynamoDB lock table, and what Terraform version does that require?
4. `prevent_destroy = true` is set on the state bucket. What does that protect against, and what does it not protect against?

Advanced

5. The prod state file is corrupted or an apply wrote a bad state. Walk through the recovery.
6. The bootstrap configuration stores its state in the bucket it manages. How was that bucket created the first time, and what are the risks of that arrangement?

**Troubleshooting scenario**

Symptom: `terraform plan` in prod fails with "Error acquiring the state lock" and shows a lock ID, but nobody is running Terraform.

Diagnostic path: read the lock info in the error (who, when, operation). Confirm no run is in progress, including the scheduled plan workflow. List the lock object with `aws s3 ls s3://<state-bucket>/customers/brandon_portfolio/prod/` and look for `terraform.tfstate.tflock`. If the run that held it is confirmed dead, use `terraform force-unlock <LOCK_ID>`. Never use `-lock=false` to get around it.

**Common mistakes**

- Saying state locking prevents drift. It only prevents concurrent writes to state.
- Claiming the lock was tested under contention. I have not run a concurrency test yet. It is on my checklist.
- Forgetting that the lifecycle rule also limits how far back state can be restored.

**A strong answer includes** (question 5)

- Stop all runs. Do not apply anything.
- List object versions for the key with `aws s3api list-object-versions`, download the previous version to a local file, and inspect it (serial number, resource count).
- Restore by copying the chosen version over the current object, or with `terraform state push` if the serial requires it, then run `terraform plan` and expect the plan to match reality.
- Explain the limit: recovery only goes back as far as retained versions, which will be the newest 10 plus anything under 90 days once the lifecycle rule is applied.

**Practice exercise**

Run `aws s3api list-object-versions --bucket <state-bucket> --prefix customers/brandon_portfolio/dev/terraform.tfstate --max-items 5` (read-only). Identify the current version, the previous version and any delete markers. Explain aloud which one I would restore and how.

---

## 4. Terraform resource dependencies

**Relevant files**

- [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf)
- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf)
- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf)

**What I implemented**

- Implicit dependencies through references, for example the distribution origin uses the bucket's regional domain name, and the bucket policy uses the distribution ARN.
- Explicit `depends_on` in two places: the bucket policy waits for the public access block, and the lifecycle configuration waits for versioning.
- `aws_acm_certificate_validation`, a resource that creates nothing and exists to make the distribution wait for an issued certificate.
- `create_before_destroy` on the certificate.

**Why it was built this way**

- Implicit dependencies are preferred because Terraform derives them from the references and they cannot go stale. `depends_on` is used only where there is an ordering need that no reference expresses.
- The bucket and distribution look circular (each needs something from the other) but are not: the distribution needs the bucket, and only the bucket policy, a separate resource, needs the distribution.
- `create_before_destroy` on the certificate avoids a window where the distribution references a deleted certificate.

**Concepts I must understand**

- The dependency graph and how Terraform orders and parallelises work.
- Why splitting the bucket and the bucket policy into separate resources breaks what would otherwise be a cycle.
- Module-level dependencies are per resource, not per module, so two modules can reference each other without a cycle.
- When a data source read is deferred to apply.
- `for_each` over values that are unknown at plan time, and why the validation records are keyed by domain name.

**Interview questions**

Beginner

1. How does Terraform know to create the bucket before the distribution?
2. What is the difference between an implicit dependency and `depends_on`?

Intermediate

3. The storage module needs the distribution ARN and the CDN module needs the bucket domain name. Why is that not a dependency cycle?
4. Why does the distribution take its certificate ARN from `aws_acm_certificate_validation` and not directly from `aws_acm_certificate`?

Advanced

5. For a brand new customer, in what order are the bucket, OAC, certificate, validation records, distribution, bucket policy, alias records and deploy role created, and which can run in parallel?
6. Why does the `for_each` on `certificate_validation` use `option.domain_name` as the key and not the record name?

**Troubleshooting scenario**

Symptom: on a first apply for a new customer, the apply fails at the bucket policy with `AccessDenied` or a conflict from S3, and a second apply succeeds.

Diagnostic path: this is an ordering race. Check whether the policy was sent while the public access block was still being applied. The `depends_on` on `aws_s3_bucket_policy.customer_s3_bucket_policy_attachment` exists for this. If it happens anyway, read the exact S3 error code, and check for another concurrent bucket configuration call (S3 rejects overlapping configuration writes on one bucket).

**Common mistakes**

- Calling the bucket and distribution wiring a "circular dependency that Terraform resolves". It is not circular once the resources are listed individually.
- Adding `depends_on` to a whole module, which makes every data source inside it defer to apply.
- Assuming resources are created in file order.

**A strong answer includes** (question 3)

- Terraform builds the graph from individual resources, not from modules.
- `aws_cloudfront_distribution` depends on `aws_s3_bucket`. `aws_s3_bucket_policy` depends on both the bucket and the distribution. Nothing depends on the bucket policy.
- So there is a clear order: bucket, then distribution, then policy.
- It would become a real cycle if the bucket resource itself needed the distribution ARN, for example with an inline `policy` argument on the bucket.

**Practice exercise**

In `customers/brandon_portfolio/dev`, run `terraform graph -type=plan > graph.dot` (read-only, uses the existing plan logic; delete the file afterwards). Search the output for the bucket policy node and list what it points to. Confirm nothing points back at it.

---

## 5. AWS IAM

**Relevant files**

- [modules/github-deploy-role/main.tf](../modules/github-deploy-role/main.tf)
- [modules/github-terraform-plan-role/main.tf](../modules/github-terraform-plan-role/main.tf)
- [modules/github-deploy-role/tests/github_deploy_role.tftest.hcl](../modules/github-deploy-role/tests/github_deploy_role.tftest.hcl)
- [tests/iam-isolation-checks.sh](../tests/iam-isolation-checks.sh)
- [SECURITY.md](SECURITY.md)

**What I implemented**

- One deploy role per environment (`brinovax-<customer>-<env>-deploy`) with a single inline policy: `s3:ListBucket` on one bucket, `s3:GetObject`, `s3:PutObject` and optional `s3:DeleteObject` on that bucket's objects, and `cloudfront:CreateInvalidation` and `cloudfront:GetInvalidation` on one distribution.
- No managed policies attached and no wildcards in resources.
- A read-only plan role module for CI (written and tested offline, not applied).
- A simulator-based check script. Its last run reported 52 passed and 0 failed.

**Why it was built this way**

- The role can only do what a deployment needs. If the workflow or a dependency is compromised, the attacker can change site content in one environment and nothing else.
- Inline policy keeps the permissions and the role together, so deleting the role removes the policy. The trade-off is no reuse across roles, which is what I want here.
- The honest weakness: Terraform itself is applied by hand with an IAM user in an `Admin` group that has long-lived access keys and no MFA device. The pipeline is least-privilege. The operator is not.

**Concepts I must understand**

- Trust policy (who may assume the role) versus permissions policy (what the role may do).
- Policy evaluation: explicit deny, then allow, otherwise implicit deny.
- Identity-based policies versus resource-based policies, and how both apply to an S3 request.
- Why `s3:ListBucket` targets the bucket ARN while object actions target `bucket/*`.
- What `iam simulate-principal-policy` evaluates and what it leaves out.

**Interview questions**

Beginner

1. What is the difference between an IAM user and an IAM role, and which does the deployment pipeline use?
2. List every action the dev deploy role is allowed to perform.

Intermediate

3. Why are the S3 permissions split into one statement on the bucket ARN and another on `bucket/*`?
4. The simulator showed `implicitDeny` when the dev role was tested against the prod bucket. What is the difference between that and `explicitDeny`, and does it matter?

Advanced

5. My isolation evidence comes from `aws iam simulate-principal-policy`. What does that prove, what does it not prove, and how would I close the gap safely?
6. An interviewer points out that I run `terraform apply` as an admin user with static keys. What do I say, and what is the plan?

**Troubleshooting scenario**

Symptom: the deploy job fails at `aws s3 sync` with `AccessDenied` on `ListObjectsV2`.

Diagnostic path: confirm which role was assumed (the role ARN is shown in the "Assume the ... deploy role" step of the run). Confirm the `S3_BUCKET` environment variable matches the Terraform output `bucket_name` for that environment. A dev role pointed at the prod bucket fails exactly like this. Then check the inline policy with `aws iam get-role-policy`, and check the bucket policy for an explicit deny (for example the TLS condition).

**Common mistakes**

- Saying the bucket policy grants the deploy role access. It does not mention the role. Same-account access comes from the role's identity policy.
- Treating the simulator results as a live penetration test.
- Calling the setup "least privilege end to end" while an admin user with static keys runs Terraform.

**A strong answer includes** (question 6)

- Agree plainly: it is the largest gap in the project. The audit found two active access keys, one more than a year old, and no MFA device on the user. Root had no MFA and had access keys; that part was fixed on 2026-12-06.
- Immediate steps: enable MFA on root (done) and the user, delete the root access keys (done), delete the older user key, rotate the other.
- Better: stop using static keys, for example IAM Identity Center with short-lived credentials, or assume an admin role that requires MFA.
- Longer term: a scoped apply role used from a protected pipeline, so no human holds standing admin access.

**Practice exercise**

Run `bash tests/iam-isolation-checks.sh customers/brandon_portfolio` (read-only). Pick three lines of output and explain, for each, which policy statement or absence of a statement produced the result.

---

## 6. GitHub OIDC and STS

**Relevant files**

- [modules/github-deploy-role/main.tf](../modules/github-deploy-role/main.tf)
- [modules/github-deploy-role/variables.tf](../modules/github-deploy-role/variables.tf)
- [customers/brandon_portfolio/dev/variables.tf](../customers/brandon_portfolio/dev/variables.tf)
- [customers/brandon_portfolio/dev/tests/environment_guard.tftest.hcl](../customers/brandon_portfolio/dev/tests/environment_guard.tftest.hcl)
- [platform/ci-roles/main.tf](../platform/ci-roles/main.tf)
- Site repo: `.github/workflows/deploy.yml`, `.github/actions/deploy/action.yml`

**What I implemented**

- Trust policies that allow `sts:AssumeRoleWithWebIdentity` only when `aud` equals `sts.amazonaws.com` and `sub` exactly equals one string, using `StringEquals` for both.
- The subject uses GitHub's immutable-ID format, in the shape `repo:<owner>@<owner-id>/<repo>@<repo-id>:environment:dev`. The real value is in the dev `terraform.tfvars`.
- A root-level validation that the subject ends with `:environment:<env>` for that directory, with tests that expect failure when the wrong environment is supplied.
- No AWS access keys stored in GitHub. There are no repository secrets at all.

**Why it was built this way**

- OIDC gives the workflow credentials that last for one job, so there is nothing long-lived to leak or rotate.
- An exact subject match, with IDs, means a renamed or recreated repository with the same name cannot assume the role.
- The trust is environment-based. That is only as strong as GitHub's control over who may use the environment, which is where the current weakness sits (see below).

**Concepts I must understand**

- The flow: the job requests a JWT from GitHub, sends it to STS, STS validates the signature against the OIDC provider and evaluates the trust policy, then returns temporary credentials.
- What `aud` and `sub` mean, and why both are checked.
- `StringEquals` versus `StringLike`, and why wildcards in `sub` are dangerous.
- What the `id-token: write` permission does in a workflow.
- That the IAM OIDC provider is one per account per issuer, and that here it pre-dates this Terraform and is not managed by it.
- How the `sub` claim changes with `environment:`, branch and pull request contexts.

**Interview questions**

Beginner

1. Why is OIDC better than storing an access key as a GitHub secret?
2. In the workflow, which permission must be set before a job can request an OIDC token?

Intermediate

3. What exactly does the trust policy on the prod deploy role check, and what happens if the `aud` condition is removed?
4. Why does the subject contain numeric IDs after the owner and repository names?

Advanced

5. The prod role trusts `...:environment:prod`. On a free plan with a private repository there are no environment protection rules and no branch protection. What can go wrong, and what are the options?
6. The OIDC provider is not in this repository's Terraform state. What are the consequences, and how would I bring it under management without breaking the existing roles?

**Troubleshooting scenario**

Symptom: the `deploy-dev` job fails at "Configure AWS credentials" with `Not authorized to perform sts:AssumeRoleWithWebIdentity`.

Diagnostic path: this is the trust policy rejecting the token. Check that the job declares `environment: dev` (without it the subject is a branch ref, not an environment). Check the job has `id-token: write`. Compare the actual subject with the trust policy: `aws iam get-role --role-name <role> --query Role.AssumeRolePolicyDocument`. If the repository's subject claim format was customised or the repository was recreated, the string will differ. CloudTrail records the failed `AssumeRoleWithWebIdentity` call with the presented subject.

**Common mistakes**

- Using `StringLike` with `repo:owner/*` and calling it secure.
- Believing the manual `workflow_dispatch` trigger protects prod. It is a convenience, not a security boundary.
- Forgetting that the role's permissions policy is irrelevant if the trust policy is too loose.

**A strong answer includes** (question 5)

- State the finding: anyone who can push a branch to the site repository can add a workflow that declares `environment: prod` and receive a token with the prod subject. Environment-based trust assumes GitHub restricts the environment, and on this plan it cannot.
- Scope the risk honestly: today the only person with write access is me, so the exposure is a compromised account or a future collaborator.
- Options: GitHub Pro or a public repository to get required reviewers and deployment branch rules, or customise the repository's OIDC subject claim to include the ref and tighten the trust policy to `main`.
- Each option has a cost (money, exposure, or a subject string that must be verified before changing trust), and I have not picked or applied one yet.

**Practice exercise**

In `customers/brandon_portfolio/prod`, run `terraform test` and read `tests/environment_guard.tftest.hcl`. For each run block, say what input it gives and which validation it expects to fail. Then write, from memory, the trust policy JSON for the prod role and compare with the module.

---

## 7. S3

**Relevant files**

- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf)
- [modules/s3-static-site/variables.tf](../modules/s3-static-site/variables.tf)
- [modules/s3-static-site/tests/s3_static_site.tftest.hcl](../modules/s3-static-site/tests/s3_static_site.tftest.hcl)
- [bootstrap/main.tf](../bootstrap/main.tf)
- [tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh)

**What I implemented**

- A private bucket per environment named `brinovax-<customer>-<env>-<random hex>`, with all four Block Public Access settings on, versioning enabled and SSE-S3 (AES256) default encryption.
- A bucket policy with two statements: `DenyInsecureTransport` (deny everything when `aws:SecureTransport` is false) and `AllowCloudFrontAccess` (`s3:GetObject` for the CloudFront service principal, conditioned on one distribution ARN).
- Planned, not applied: `BucketOwnerEnforced` ownership controls and a lifecycle rule that expires noncurrent versions after `noncurrent_version_retention_days` (default 30), removes expired delete markers and aborts incomplete multipart uploads after 7 days.
- `prevent_destroy` on the bucket.

**Why it was built this way**

- The bucket is a REST origin, not an S3 website endpoint. That allows it to stay fully private behind OAC. The trade-off is no S3-side index documents for subdirectories and no S3-side redirects.
- Versioning gives a second rollback path that does not depend on Git. The lifecycle rule limits how long that path exists so storage does not grow forever.
- SSE-S3 instead of a customer managed KMS key: no key cost and no key policy to get wrong, at the price of no separate key-level access control or audit trail. This is an accepted risk recorded in `.trivyignore`.

**Concepts I must understand**

- Block Public Access: what each of the four settings does.
- Bucket policy versus ACLs, and what `BucketOwnerEnforced` disables.
- Versioning: current versions, noncurrent versions and delete markers.
- Lifecycle rules act asynchronously, usually within a day, and deletion by lifecycle is permanent.
- REST endpoint versus website endpoint.
- Why a private bucket returns 403 and not 404 for a missing key when the caller lacks `s3:ListBucket`.

**Interview questions**

Beginner

1. How is the bucket kept private while the website is public?
2. What does S3 versioning do when the deploy workflow overwrites `index.html`?

Intermediate

3. Why does the bucket policy have an explicit deny on `aws:SecureTransport` when CloudFront already uses HTTPS to the origin?
4. With versioning on, what happens when `aws s3 sync --delete` removes a file, and what does the `expired_object_delete_marker` setting clean up?

Advanced

5. The lifecycle rule has not been applied. The dev bucket currently holds dozens of noncurrent versions, some older than 30 days. What happens after the apply, and what should I confirm first?
6. `prevent_destroy` is set on the bucket. Describe two ways the bucket could still be deleted and what control would actually stop each.

**Troubleshooting scenario**

Symptom: a file deleted from the repository still appears on the site after deployment, or an old version of a page comes back.

Diagnostic path: check whether the sync step with `--delete` ran (workflow log). List the key's versions: `aws s3api list-object-versions --bucket <bucket> --prefix <key>`. If the newest entry is a delete marker, S3 is correct and the page is being served from CloudFront or browser cache, so check the invalidation and the `Cache-Control` header. If the newest entry is an object, something re-uploaded it.

**Common mistakes**

- Saying "the bucket is encrypted so the data is safe". SSE-S3 protects disks at rest. Anyone with `s3:GetObject` still reads plaintext.
- Thinking Block Public Access stops CloudFront. The policy grants a service principal with a source condition, which is not public.
- Forgetting that lifecycle expiry of noncurrent versions cannot be undone.

**A strong answer includes** (question 5)

- Once applied, S3 will permanently remove noncurrent versions older than 30 days in the site buckets, on its own schedule.
- That shortens the S3-version rollback window to 30 days. Git-based rollback through the rollback workflow is unaffected.
- Before applying, I should confirm that nothing I need exists only as an old S3 version, and that the current site is the one I want to keep.
- The state bucket rule is more conservative: 90 days and always the newest 10 versions.

**Practice exercise**

Run `bash tests/aws-readonly-checks.sh customers/brandon_portfolio` and then try `curl -I https://<bucket>.s3.us-east-1.amazonaws.com/index.html` using the dev bucket name from `terraform output`. Explain why the response is 403 and which policy element caused it.

---

## 8. CloudFront

**Relevant files**

- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf)
- [modules/cloudfront/variables.tf](../modules/cloudfront/variables.tf)
- [modules/cloudfront/tests/cloudfront.tftest.hcl](../modules/cloudfront/tests/cloudfront.tftest.hcl)
- [tests/smoke-test.sh](../tests/smoke-test.sh)
- Site repo: `.github/actions/deploy/action.yml`

**What I implemented**

- One distribution per environment with a single S3 origin, `redirect-to-https`, GET and HEAD only, compression on, and the AWS managed cache policy `Managed-CachingOptimized` looked up by name.
- Custom domain support: alias, ACM certificate, SNI, minimum protocol `TLSv1.2_2021`.
- Planned, not applied: `http_version = "http2and3"`, the managed response headers policy `Managed-SecurityHeadersPolicy`, and `custom_error_response` blocks mapping 403 and 404 to `/error.html` with status 404.
- Deployment-side cache control: HTML uploaded with `no-cache`, assets with `public, max-age=300`, followed by an invalidation of `/*` that the workflow waits for.

**Why it was built this way**

- Managed policies are free, maintained by AWS and need no policy resources of my own. The trade-off is less control: for example the managed security headers policy has no Content-Security-Policy.
- Mapping 403 to a 404 page gives visitors a proper error page from a private bucket. The trade-off is that a real origin permission failure also looks like a 404.
- Until that change is applied, a missing page on the live site returns 403. My smoke test currently fails on that check and on the HSTS header, as expected.

**Concepts I must understand**

- Edge locations, origins, behaviours, cache keys and TTLs.
- Cache policy versus origin request policy versus response headers policy.
- How `Cache-Control` from the origin interacts with the cache policy's minimum, default and maximum TTL.
- Invalidation: what it does, what it costs, and why versioned file names are the better long-term answer.
- Price classes.
- Why CloudFront changes take minutes to deploy and what "Deployed" status means.

**Interview questions**

Beginner

1. What does CloudFront do for this site that S3 alone cannot?
2. What does `viewer_protocol_policy = "redirect-to-https"` do?

Intermediate

3. Why does a request for a page that does not exist return 403 from this setup, and how do the `custom_error_response` blocks change that?
4. The workflow uploads HTML with `Cache-Control: no-cache` and still runs an invalidation. Why both?

Advanced

5. After a deployment, some visitors saw the new HTML with the old stylesheet and the page looked broken. Explain the cause and the fix I used, and say what a more durable fix would be.
6. The security headers come from `Managed-SecurityHeadersPolicy`. What does it set, what does it not set, and what would I have to change on the site before adding a Content-Security-Policy?

**Troubleshooting scenario**

Symptom: the site shows old content after a successful deployment.

Diagnostic path: run `curl -sI https://<site>/index.html` and read `x-cache`, `age` and `cache-control`. Fetch `https://<site>/build-info.json` and compare the commit with the workflow run. If `build-info.json` is current, CloudFront and S3 are correct and the stale copy is in the browser (test in a private window). If it is old, check that the invalidation step completed (`aws cloudfront list-invalidations --distribution-id <id>`) and that the workflow deployed to the right bucket.

**Common mistakes**

- Saying an invalidation clears visitors' browser caches. It only clears CloudFront edge caches.
- Claiming security headers and the 404 page are live. They are in code and in a plan, not applied.
- Hardcoding managed policy IDs when a data source lookup by name is available.

**A strong answer includes** (question 5)

- The HTML was new, but browsers held the old `style.css` under the same URL from an earlier cache lifetime. CloudFront invalidation cannot reach a browser cache.
- The fix was to change the URL: a `?v=` query string on the stylesheet and script references, so the browser treats them as new resources.
- The deploy order also matters: assets first, pages second, deletions last, so a page never references a file that is not there yet.
- A more durable fix is content-hashed file names generated at build time, which allows long cache lifetimes safely. I have not built that.

**Practice exercise**

Run `curl -sI https://portfolio.brinovax.com/` twice and compare `x-cache` and `age`. Then request a path that does not exist and note the status code. Write down what I expect each value to be after the pending apply, then check [TEST_RESULTS.md](TEST_RESULTS.md).

---

## 9. Origin Access Control

**Relevant files**

- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) (`aws_cloudfront_origin_access_control.site_oac`)
- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf) (`AllowCloudFrontAccess` statement)
- [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf)
- [tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh)

**What I implemented**

- An OAC per distribution with origin type `s3`, `signing_behavior = "always"` and `signing_protocol = "sigv4"`.
- A bucket policy statement allowing `s3:GetObject` to the service principal `cloudfront.amazonaws.com` only when `AWS:SourceArn` equals that environment's distribution ARN.
- Read-only checks that confirm each bucket names its own distribution and not the other environment's, and that anonymous direct requests to the bucket return 403.

**Why it was built this way**

- OAC is the current mechanism and replaces Origin Access Identity. It uses short-lived SigV4 signing and supports SSE-KMS and all regions.
- The `AWS:SourceArn` condition is what ties one bucket to one distribution. Without it, any CloudFront distribution in any AWS account could be pointed at the bucket and read it.
- Granting only `s3:GetObject`, and not `s3:ListBucket`, is the reason missing keys return 403. I accepted that and handled it at the CloudFront layer.

**Concepts I must understand**

- OAC versus OAI, and why OAI is legacy.
- What SigV4 signing by CloudFront proves to S3.
- The confused deputy problem and how `AWS:SourceArn` addresses it.
- Service principals in resource policies.
- Why the origin must be the REST endpoint (`bucket_regional_domain_name`) for OAC to work.

**Interview questions**

Beginner

1. What problem does Origin Access Control solve?
2. Which two resources, in which two modules, together make OAC work?

Intermediate

3. What would happen if I removed the `AWS:SourceArn` condition from the bucket policy?
4. Why is the origin's domain name the regional REST endpoint and not the S3 website endpoint?

Advanced

5. Explain the confused deputy problem using this bucket and CloudFront as the example.
6. The dev distribution is misconfigured to use the prod bucket as its origin. What happens on the first request, and which control produces that result?

**Troubleshooting scenario**

Symptom: every page on a newly created environment returns 403 `AccessDenied` in XML from CloudFront.

Diagnostic path: check the origin has `origin_access_control_id` set (`aws cloudfront get-distribution-config`). Check the bucket policy contains `AllowCloudFrontAccess` with the correct distribution ARN (`aws s3api get-bucket-policy`). In the module, the statement is only added when `customer_cloudfront_distribution` is not null, so confirm the wrapper passed it. Check the object actually exists, because a missing `index.html` also returns 403. Check the distribution status is `Deployed`.

**Common mistakes**

- Saying the OAC "has permission" to the bucket. The OAC only configures signing. Permission comes from the bucket policy.
- Confusing OAC with signed URLs or signed cookies, which control viewers, not the origin.
- Leaving the bucket policy open to the service principal with no condition.

**A strong answer includes** (question 5)

- CloudFront is a service that acts on behalf of many customers, so "the caller is CloudFront" does not say whose distribution is asking.
- If the bucket trusted the service principal alone, someone else could create a distribution in their own account, set my bucket as its origin, and have CloudFront fetch my objects for them.
- `AWS:SourceArn` makes S3 check which distribution the request is for, so only my distribution passes.
- My read-only checks confirm the ARN in each policy is the right environment's, which also gives dev and prod isolation from each other.

**Practice exercise**

Run `aws s3api get-bucket-policy --bucket <dev bucket> --query Policy --output text` and read the JSON. Without looking at the module, explain every field in the `AllowCloudFrontAccess` statement.

---

## 10. Route 53 and DNS

**Relevant files**

- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) (`aws_route53_record.site_alias`, `aws_route53_record.certificate_validation`)
- [modules/static-site-hosting/variables.tf](../modules/static-site-hosting/variables.tf) (`hosted_zone_id`, `domain_name`)
- [customers/brandon_portfolio/prod/main.tf](../customers/brandon_portfolio/prod/main.tf)
- [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md)

**What I implemented**

- Alias `A` and `AAAA` records for each site hostname pointing to the distribution, created with `for_each` over the two record types.
- A CNAME record per certificate for ACM DNS validation, with `allow_overwrite = true`.
- `allow_overwrite` deliberately left off the site alias records, so an apply fails if a record for that hostname already exists.
- The hosted zone itself is not managed here. Its ID is passed in as a variable.

**Why it was built this way**

- Alias records work at any name including a zone apex, cost nothing per query to AWS resources and follow CloudFront's changing IP addresses.
- Refusing to overwrite an existing site record prevents Terraform from silently repointing a live hostname.
- Keeping the hosted zone outside the customer configuration means destroying a customer cannot take the zone with it. The cost is that dev, prod and every future customer share one zone unless a customer brings their own.

**Concepts I must understand**

- Records, zones, name servers, delegation and TTL.
- Alias records versus CNAME records, and why a CNAME cannot sit at a zone apex.
- Why both `A` and `AAAA` exist here (the distribution has IPv6 enabled).
- DNS is in the lookup path only. Once the browser has an address, traffic goes to CloudFront, not Route 53.
- How a customer with DNS hosted elsewhere would point a name at CloudFront.

**Interview questions**

Beginner

1. What is an alias record, and how is it different from a CNAME?
2. Why are there two records (`A` and `AAAA`) for each site?

Intermediate

3. If Route 53 had an outage after a visitor already resolved the name, would the site still load for them? Why?
4. Why is `allow_overwrite` set on the certificate validation record and not on the site alias record?

Advanced

5. A customer keeps their domain at another registrar and DNS provider and wants `www.example.com` and `example.com` on this platform. What changes, and what does the current module not support?
6. `evaluate_target_health` is false on the alias. What would it do if true, and why is it not useful here?

**Troubleshooting scenario**

Symptom: a new hostname does not resolve, or resolves for me and not for others.

Diagnostic path: query the authoritative servers directly: `nslookup -type=NS brinovax.com` then `nslookup <hostname> <one of those name servers>`. If the authoritative answer is correct, the problem is caching or delegation. Compare the name servers at the registrar with the hosted zone's NS record. There are three hosted zones in the account, so confirm the record was created in the zone that is actually delegated. Check negative caching if the name was queried before the record existed.

**Common mistakes**

- Saying traffic "goes through Route 53".
- Forgetting that the certificate must cover every alias on the distribution, or CloudFront rejects the alias.
- Creating records in a hosted zone that is not the delegated one.

**A strong answer includes** (question 5)

- Certificate validation CNAMEs and the site record must be created at their DNS provider by hand, because the module only writes to Route 53.
- The apex cannot be a CNAME, so they need a provider with ALIAS or ANAME flattening, or they move the zone to Route 53.
- The module currently accepts one `domain_name`. Supporting apex plus `www` needs subject alternative names on the certificate and more aliases, which I have not built.
- Terraform's `aws_acm_certificate_validation` would wait until they add the record, so onboarding needs a documented pause or a two-step apply.

**Practice exercise**

Run `nslookup -type=A portfolio.brinovax.com` and `nslookup -type=AAAA portfolio.brinovax.com`. Explain why the answers are CloudFront addresses, why they may differ between runs, and why no CNAME appears in the answer.

---

## 11. ACM and TLS

**Relevant files**

- [modules/cloudfront/main.tf](../modules/cloudfront/main.tf) (`aws_acm_certificate.site_certificate`, `aws_acm_certificate_validation.site_certificate`, `viewer_certificate`)
- [customers/brandon_portfolio/prod/providers.tf](../customers/brandon_portfolio/prod/providers.tf)
- [modules/cloudfront/tests/cloudfront.tftest.hcl](../modules/cloudfront/tests/cloudfront.tftest.hcl)

**What I implemented**

- A public ACM certificate per environment hostname, validated by DNS, created only when `domain_name` is set.
- `create_before_destroy` on the certificate.
- A `viewer_certificate` block that uses SNI and minimum protocol `TLSv1.2_2021` with a custom domain, and falls back to the default CloudFront certificate without one.
- The provider region is `us-east-1`, which CloudFront requires for its certificates.

**Why it was built this way**

- DNS validation lets ACM renew automatically as long as the validation record stays in place. Email validation needs a person each time.
- SNI is free. Dedicated IP TLS costs hundreds of dollars a month and is only for very old clients.
- Everything is in `us-east-1`, so no provider alias was needed. If a customer wanted the bucket in another region, the certificate would need an aliased `us-east-1` provider passed to the module.

**Concepts I must understand**

- What a TLS certificate proves and what it does not.
- DNS validation: the CNAME, who checks it, and its role in renewal.
- Why CloudFront certificates must be in `us-east-1`.
- SNI.
- What a security policy such as `TLSv1.2_2021` controls (protocol versions and ciphers on the viewer side).
- The two TLS connections: viewer to CloudFront, and CloudFront to S3.

**Interview questions**

Beginner

1. Why does the site need a certificate, and who issues it?
2. In which region must a certificate for CloudFront be created?

Intermediate

3. How does ACM renew this certificate, and what would stop renewal from working?
4. What does `minimum_protocol_version = "TLSv1.2_2021"` change for a visitor?

Advanced

5. Why is `create_before_destroy` on the certificate, and what would happen during a hostname change without it?
6. When no custom domain is set, the module uses `minimum_protocol_version = "TLSv1"`. Why can it not be higher in that case, and is that a problem?

**Troubleshooting scenario**

Symptom: `terraform apply` for a new customer sits at `aws_acm_certificate_validation.site_certificate: Still creating...` for many minutes and then times out.

Diagnostic path: ACM has not seen the validation record. Run `aws acm describe-certificate --certificate-arn <arn> --query Certificate.DomainValidationOptions` to get the expected CNAME, then query it with `nslookup -type=CNAME`. If it does not resolve publicly, the record is in a hosted zone that is not delegated, or the domain's DNS is hosted elsewhere. Also check for a CAA record on the domain that forbids Amazon as an issuer.

**Common mistakes**

- Creating the certificate in the bucket's region and wondering why CloudFront cannot see it.
- Deleting the validation CNAME after issuance, which breaks renewal later.
- Saying TLS "encrypts the bucket". TLS protects data in transit only.

**A strong answer includes** (question 5)

- Changing `domain_name` forces a new certificate, because the domain of a certificate cannot be edited.
- Default behaviour is destroy then create. The destroy would fail, or leave a gap, because the distribution still uses the old certificate.
- With `create_before_destroy`, Terraform issues and validates the new certificate, updates the distribution to it, then deletes the old one.
- The validation records are keyed by domain name, so the new certificate gets its own record without colliding with the old one.

**Practice exercise**

Run `aws acm list-certificates --region us-east-1 --query "CertificateSummaryList[].{Domain:DomainName,InUse:InUse,NotAfter:NotAfter,Renewal:RenewalEligibility}" --output table`. Identify which certificates this project uses, which are unused leftovers from earlier work, and what happens when an unused certificate reaches its expiry date.

---

## 12. GitHub Actions

**Relevant files**

- [.github/workflows/terraform-ci.yml](../.github/workflows/terraform-ci.yml)
- [.github/workflows/terraform-plan.yml](../.github/workflows/terraform-plan.yml)
- Site repo: `.github/workflows/deploy.yml`, `.github/workflows/rollback.yml`, `.github/actions/deploy/action.yml`

**What I implemented**

- Workflows with `permissions` set to the minimum (`contents: read`, plus `id-token: write` only on jobs that assume a role).
- Every third-party action pinned to a full commit SHA with the version in a comment.
- `concurrency` groups so two deployments to one environment cannot overlap.
- A composite action in the site repository so deploy and rollback share exactly the same steps.

These workflows are written and reviewed locally. They have not run on GitHub yet in their new form. The previous, simpler deploy workflow is what has deployed the live site so far.

**Why it was built this way**

- SHA pinning protects against a tag being moved to malicious code. The trade-off is that updates are manual unless I add Dependabot.
- Minimum `permissions` limits what a compromised step can do with the workflow token.
- A composite action removes the risk that rollback drifts from deploy. It adds one level of indirection when reading logs.

**Concepts I must understand**

- Triggers: `push`, `pull_request`, `workflow_dispatch`, `schedule`, and path filters.
- Jobs, steps, runners, and that each job starts on a clean machine.
- `GITHUB_TOKEN` permissions versus cloud credentials from OIDC.
- Environments, environment variables (`vars`) and secrets, and how the job's `environment:` changes the OIDC subject.
- Artifacts and passing files between jobs.
- `concurrency` and `cancel-in-progress`.

**Interview questions**

Beginner

1. What triggers the deploy workflow, and which job runs on a push to `main`?
2. What is the difference between a workflow, a job and a step?

Intermediate

3. Why are actions pinned to commit SHAs and not to tags such as `v4`?
4. The deploy jobs read `vars.S3_BUCKET` and `vars.AWS_ROLE_ARN`. Why are those environment variables and not secrets, and is that acceptable?

Advanced

5. The Terraform CI workflow runs on pull requests with no AWS access at all. How does it still run `terraform validate` and `terraform test`, and why is that separation deliberate?
6. Why should a deployment's `concurrency` group not use `cancel-in-progress: true`?

**Troubleshooting scenario**

Symptom: the first dev deployment with the new workflow uploads successfully and then fails at the smoke test.

Diagnostic path: read the smoke test output for the URL it tested. The audit found the dev environment variable `WEBSITE_URL` set to `https://dev.portfolio.com`, which is not my domain. Fix the variable in the repository's dev environment settings, then re-run the job. If the URL is right, check whether `build-info.json` reports the expected commit, which separates a cache problem from a wrong-bucket problem.

**Common mistakes**

- Leaving default workflow token permissions in place.
- Putting `id-token: write` at the workflow level so every job can request cloud credentials.
- Saying a workflow "works" when it has only been read, not run.

**A strong answer includes** (question 5)

- `terraform init -backend=false` installs providers without touching the state bucket, so no credentials are needed.
- The tests use either a mocked provider or the real provider with fake credentials and overridden resources, so nothing calls AWS.
- Pull request code is untrusted input. Giving it cloud credentials, even read-only ones, lets a changed workflow or a malicious provider exfiltrate them.
- Anything needing AWS (the plan and drift workflow) runs only from `main`, through a separate environment and a read-only role.

**Practice exercise**

Open [.github/workflows/terraform-ci.yml](../.github/workflows/terraform-ci.yml). For each job, write one sentence on what failure it would catch that the others would not. Then find one action's pinned SHA and verify on GitHub that it matches the tag in the comment.

---

## 13. CI/CD architecture

**Relevant files**

- Site repo: `.github/workflows/deploy.yml`, `.github/workflows/rollback.yml`, `.github/actions/deploy/action.yml`, `scripts/build.sh`, `scripts/smoke-test.sh`
- [.github/workflows/terraform-ci.yml](../.github/workflows/terraform-ci.yml)
- [.github/workflows/terraform-plan.yml](../.github/workflows/terraform-plan.yml)
- [tests/smoke-test.sh](../tests/smoke-test.sh)
- [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md)

**What I implemented**

- Build once: `scripts/build.sh` copies an allowlist of files into `dist/`, fails on broken local links, and writes `build-info.json` with the commit. The result is uploaded as an artifact.
- Promote the same artifact: `deploy-dev` runs on every push to `main`. `deploy-prod` runs only on a manual dispatch from `main`, after dev, and downloads the same artifact.
- Deploy steps in order: sync assets, sync pages, sync with `--delete`, invalidate and wait, smoke test including a check that `build-info.json` shows the deployed commit.
- A rollback workflow that rebuilds a chosen Git ref and deploys it through the same action.
- For infrastructure: checks on pull requests, and a scheduled read-only plan that fails on drift. `terraform apply` is deliberately not automated.

**Why it was built this way**

- Promoting one artifact means prod receives exactly what was tested in dev. Rebuilding for prod would allow differences.
- Assets before pages before deletions means there is no moment where a live page references a missing file.
- Infrastructure applies stay manual because, on this GitHub plan, I cannot require an approval in the pipeline, and an unattended apply role would be a standing high-privilege credential path.

**Concepts I must understand**

- Continuous integration versus continuous delivery versus continuous deployment, and which one each pipeline here is.
- Artifact promotion and why "build once" matters.
- Smoke tests versus full tests, and what a post-deploy check can and cannot prove.
- Rollback versus roll-forward.
- Drift detection.
- Why a static site deployment to S3 is not atomic.

**Interview questions**

Beginner

1. Describe what happens between a push to `main` and the dev site showing the change.
2. How does a change reach production?

Intermediate

3. Why does the pipeline build once and promote an artifact, when rebuilding a static site is trivial?
4. How does the smoke test know that the new version is live and not a cached old one?

Advanced

5. Walk through a rollback. Which mechanism do I use, what are its limits, and what is the second option if it fails?
6. Why did I not automate `terraform apply`, and what would have to be true before I would?

**Troubleshooting scenario**

Symptom: the build job fails with a broken link error naming `resume.pdf`.

Diagnostic path: this is the build script working as designed. `index.html` and `case-study.html` link to `resume.pdf`, which is not in the repository, and those links return 403 on the live site today. Either add the file or remove the links. Do not weaken the check to get a green build.

**Common mistakes**

- Calling the manual prod trigger an "approval gate". It is a manual step by whoever can run workflows, not an enforced review.
- Saying rollback is tested. The rollback workflow has not been run yet.
- Describing the S3 sync as atomic.

**A strong answer includes** (question 5)

- Primary: run the rollback workflow with the environment and a known-good Git ref. It rebuilds that ref and deploys through the same steps, including invalidation and smoke test.
- Limit: it uses the current build script against old content, and the old commit must still build. It also has not been exercised end to end.
- Second option: restore previous object versions in S3, which works without Git but is manual, per object, and limited by the lifecycle retention window once that rule is applied.
- Infrastructure rollback is a different thing: revert the Terraform commit and apply, after reading the plan.

**Practice exercise**

In the site repository, run `bash scripts/build.sh . dist` locally and read the failure. Then list, from memory, the deploy action's steps in order and the reason for each position. Check against `action.yml`. Delete `dist/` afterwards.

---

## 14. Environment isolation

**Relevant files**

- [customers/brandon_portfolio/dev/providers.tf](../customers/brandon_portfolio/dev/providers.tf) and [prod/providers.tf](../customers/brandon_portfolio/prod/providers.tf)
- [customers/brandon_portfolio/dev/variables.tf](../customers/brandon_portfolio/dev/variables.tf)
- [customers/brandon_portfolio/dev/tests/environment_guard.tftest.hcl](../customers/brandon_portfolio/dev/tests/environment_guard.tftest.hcl)
- [tests/iam-isolation-checks.sh](../tests/iam-isolation-checks.sh)
- [tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh)
- [SECURITY.md](SECURITY.md)

**What I implemented**

- Separate directory, state key, bucket, distribution, certificate, DNS name and deploy role for dev and prod.
- Guards in each root: the `environment` variable only accepts that directory's value, and the OIDC subject must end with the matching `:environment:` suffix.
- Each bucket policy names only its own distribution. Each deploy role names only its own bucket and distribution.
- Evidence: 35 read-only configuration checks and 52 simulator checks passed on their last run.

**Why it was built this way**

- Separation by directory and state is explicit and easy to reason about. Workspaces share one configuration and make it easy to apply to the wrong one.
- The guards turn a copy-and-paste mistake into a plan-time error.
- The isolation is at the resource level, inside one AWS account. That is cheaper and simpler than multiple accounts, and weaker.

**Concepts I must understand**

- Blast radius.
- Resource-level isolation versus account-level isolation.
- Directories versus Terraform workspaces.
- What is still shared here: the AWS account, the state bucket, the hosted zone, the OIDC provider, account-level quotas, and the admin identity that applies Terraform.
- How GitHub environments map to OIDC subjects and to AWS roles.

**Interview questions**

Beginner

1. What separates dev from prod in this project?
2. What happens if I copy the dev `terraform.tfvars` into the prod directory and run a plan?

Intermediate

3. Why did I use separate directories and not Terraform workspaces?
4. The dev deploy role's credentials are stolen. What can the attacker reach?

Advanced

5. List everything dev and prod still share, and for each, describe a failure or attack that crosses the boundary.
6. What would moving to one AWS account per environment change, and what would it cost me in complexity?

**Troubleshooting scenario**

Symptom: a change intended for dev appears on the production site.

Diagnostic path: find out which path it took. Check the workflow run list for a `deploy-prod` or rollback run and who triggered it. Check the prod GitHub environment variables (`S3_BUCKET`, `CLOUDFRONT_DISTRIBUTION_ID`, `AWS_ROLE_ARN`) against prod's Terraform outputs. Check CloudTrail for `AssumeRoleWithWebIdentity` on the prod role and the subject that was presented. A dev role cannot write to the prod bucket, so the route must be the prod role or an admin identity.

**Common mistakes**

- Saying the environments are "fully isolated". They share an account and more.
- Forgetting the GitHub side: weak environment protection undermines strong IAM separation.
- Assuming the guards protect against someone editing the guards.

**A strong answer includes** (question 5)

- AWS account: an account-level compromise, a quota limit, or a mistaken admin action affects both.
- State bucket: any identity with read access sees both environments' state. The planned CI plan role reads the whole bucket.
- Hosted zone: a bad DNS change can affect both hostnames.
- GitHub repository and OIDC provider: a workflow on any branch can currently name the prod environment.
- The human operator: one admin user applies both.

**Practice exercise**

In `customers/brandon_portfolio/dev`, run `terraform test` and then `terraform plan -var="environment=prod"`. Read the validation errors. Explain which guard fired first and why there are two.

---

## 15. Security engineering

**Relevant files**

- [SECURITY.md](SECURITY.md)
- [REPOSITORY_AUDIT.md](REPOSITORY_AUDIT.md)
- [.trivyignore](../.trivyignore)
- [.tflint.hcl](../.tflint.hcl)
- [.gitignore](../.gitignore)
- [tests/iam-isolation-checks.sh](../tests/iam-isolation-checks.sh)

**What I implemented**

- Layered controls: private bucket, OAC with a source condition, TLS-only bucket policy, HTTPS redirect and modern TLS policy at the edge, least-privilege deploy roles, short-lived OIDC credentials.
- Static analysis in CI: TFLint and a Trivy configuration scan. Three Trivy findings are suppressed in `.trivyignore`, each with a written reason (no access logging, no WAF, no customer managed KMS key).
- Negative tests that do not change anything: anonymous requests to the buckets, and policy simulation for cross-environment actions.
- A written audit of what is still weak.

**Why it was built this way**

- Defence in depth: each layer assumes another layer may fail.
- Accepted risks are written down with a reason, not hidden by turning a scanner off. The trade-off is that I must be able to defend each one.
- Tests that do not mutate anything can run at any time without approval. The cost is that they are weaker evidence than a live attempt.

**Concepts I must understand**

- Least privilege, defence in depth, blast radius.
- Threat modelling: who the attackers are for a static site, and what they could want.
- Supply chain risk in CI (actions, providers, scanners).
- The difference between a vulnerability, a misconfiguration and an accepted risk.
- Detection versus prevention, and that this project is stronger on prevention.
- What should never be in Git: credentials, state, saved plans.

**Interview questions**

Beginner

1. Name three controls that stop someone reading the S3 bucket directly.
2. Why is Terraform state treated as sensitive?

Intermediate

3. Trivy reports a HIGH finding for no WAF on the distributions and I suppressed it. Justify that.
4. The `terraform.tfvars` files are committed and contain the account ID and hosted zone ID. Is that a problem?

Advanced

5. Give a short threat model for this platform: the three most likely ways it gets compromised, and what currently stands in the way of each.
6. There is no CloudFront or S3 access logging and CloudTrail data events are not enabled. If the site were defaced tonight, what could I establish and what could I not?

**Troubleshooting scenario**

Symptom: Trivy in CI starts failing on a pull request that did not touch any security setting.

Diagnostic path: read which check ID fired and on which file. Check whether the Trivy version or its bundled checks changed (the setup action is pinned, the check bundle may not be). Decide on the merits: fix the configuration if the finding is right, or add a justified entry to `.trivyignore` and to the accepted risks list. Do not add a blanket ignore or lower the severity threshold.

**Common mistakes**

- Presenting scanner output as a security assessment.
- Calling an identifier such as an account ID a secret, or calling it harmless. It is neither. It is not a credential, but publishing it helps an attacker target me, so I keep it out of public pages.
- Listing controls without saying which are applied and which are only in code.

**A strong answer includes** (question 5)

- Compromise of my own credentials: static admin keys, no MFA. Currently the weakest point, with fixes on my checklist.
- Compromise through GitHub: my account, or a workflow that requests the prod environment. Mitigated by OIDC and scoped roles, limited by the lack of environment protection.
- Supply chain: a malicious action or provider. Mitigated by SHA pinning, lock files and no credentials on pull requests.
- In each case the damage a pipeline credential can do is limited to site content in one environment. An admin credential has no such limit.

**Practice exercise**

Open [.trivyignore](../.trivyignore). For each suppressed check, write two sentences: the risk in plain language, and the condition under which I would stop accepting it. Compare with the accepted risks section of [SECURITY.md](SECURITY.md).

---

## 16. Monitoring and incident response

**Relevant files**

- [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md)
- [tests/smoke-test.sh](../tests/smoke-test.sh)
- [tests/aws-readonly-checks.sh](../tests/aws-readonly-checks.sh)
- [.github/workflows/terraform-plan.yml](../.github/workflows/terraform-plan.yml)
- Site repo: `scripts/smoke-test.sh`, `.github/actions/deploy/action.yml`

**What I implemented**

- A smoke test that runs after every deployment and can be run by hand against either environment.
- A scheduled plan workflow that fails when live infrastructure differs from code. It is written but not enabled: its role has not been applied, and its weekly schedule was removed until it is.
- AWS Budgets alerts exist in the account. They were created outside this repository.
- A runbook with diagnostic steps for the common failures.

This is the thinnest area of the project. There is no uptime monitoring, no CloudWatch alarm managed by this code, no access logging and no alert that would tell me the site is down between deployments.

**Why it was built this way**

- For a low-traffic static site, post-deploy checks catch the most likely cause of an outage, which is my own change.
- Logging and synthetic monitoring cost money and add resources. I documented them as options with costs and did not deploy them without approval.
- The trade-off is clear: I would learn about an outage from a visitor.

**Concepts I must understand**

- Metrics, logs, traces, alarms, and which of these CloudFront provides for free.
- CloudFront default metrics (requests, error rates) in `us-east-1`, and what the additional metrics cost.
- Standard logging versus real-time logs for CloudFront.
- Synthetic monitoring (CloudWatch Synthetics, Route 53 health checks).
- CloudTrail management events versus data events.
- Incident response steps: detect, triage, mitigate, find the cause, write it up.

**Interview questions**

Beginner

1. How would I find out that the production site is down?
2. What does the post-deploy smoke test check?

Intermediate

3. Which CloudFront metrics would I alarm on first, and with what thresholds for a site with very little traffic?
4. What is drift, and how does the scheduled plan workflow detect it?

Advanced

5. Tell me about an incident on this platform: what happened, how I diagnosed it, and what I changed afterwards.
6. Design the cheapest monitoring that would tell me within 10 minutes that the site is down. State the cost and what it would miss.

**Troubleshooting scenario**

Symptom: a visitor reports the production site returns an error page.

Diagnostic path: reproduce with `curl -sI https://portfolio.brinovax.com/` and note the status, `x-cache` and `server` headers. Run `bash tests/smoke-test.sh https://portfolio.brinovax.com`. If DNS fails, go to the Route 53 section. If CloudFront returns 403 for `/`, check the bucket has `index.html` and the bucket policy is intact. If it returns a certificate error, check ACM status. Check the workflow history for a recent deployment and CloudTrail for recent changes. If a deployment caused it, roll back first and investigate second.

**Common mistakes**

- Claiming monitoring exists because Budgets alerts exist. That is cost monitoring.
- Alarming on error rate percentage for a site with a handful of requests, which produces noise.
- Describing the drift workflow as running. It is not enabled yet.

**A strong answer includes** (question 5)

- The stale stylesheet incident: after a redesign was deployed, the live site looked broken for returning visitors.
- Diagnosis: the HTML was new and the CSS was the old file. The origin and CloudFront were serving correct content, so the stale copy was in browser caches.
- Fix: version query strings on the asset URLs, then later a deploy order and cache headers that make the mismatch less likely, plus `build-info.json` so I can tell which commit is live.
- What it taught me: an invalidation does not reach browsers, and I need a check that looks at the site the way a returning visitor does.

**Practice exercise**

Run `aws cloudwatch get-metric-statistics --namespace AWS/CloudFront --metric-name Requests --dimensions Name=DistributionId,Value=<prod id> Name=Region,Value=Global --start-time <24h ago> --end-time <now> --period 3600 --statistics Sum --region us-east-1` (read-only). Read the result and decide whether an error-rate alarm would be meaningful at this volume.

---

## 17. Disaster recovery

**Relevant files**

- [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md)
- [bootstrap/main.tf](../bootstrap/main.tf)
- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf)
- Site repo: `.github/workflows/rollback.yml`

**What I implemented**

- Three recovery sources: Git (site content and all infrastructure code), S3 versioning on site buckets, and S3 versioning on the state bucket.
- A rollback workflow for site content by Git ref.
- `prevent_destroy` on the site buckets and the state bucket.
- A written recovery procedure per scenario. None of the scenarios has been rehearsed.

**Why it was built this way**

- For a static site, the real backup is the Git repository. The whole site can be rebuilt from code with one Terraform apply and one deployment.
- Everything is in one region. Cross-region replication would roughly double storage and add complexity for a site whose content is fully reproducible. CloudFront keeps serving cached pages for a while if the origin region has trouble, but only what is cached.
- The trade-off is recovery time: rebuilding from nothing means a new bucket, a new distribution and certificate validation, which is tens of minutes at best.

**Concepts I must understand**

- RTO and RPO, and honest values for this platform.
- Backup versus high availability versus disaster recovery.
- What versioning protects against (overwrite, delete) and what it does not (bucket deletion, account compromise, lifecycle expiry).
- Losing state versus losing infrastructure, and `terraform import`.
- Which pieces exist outside Terraform: the domain registration, the hosted zone, the OIDC provider, GitHub settings and variables.

**Interview questions**

Beginner

1. If someone deletes `index.html` from the prod bucket, how do I get it back?
2. What is the difference between RTO and RPO?

Intermediate

3. The state file for prod is deleted but the AWS resources are fine. What do I do?
4. Why did I not configure cross-region replication for the site buckets?

Advanced

5. The prod bucket and distribution are deleted by mistake with admin credentials. Walk through recovery and estimate the time.
6. My account credentials are compromised. What do the DR controls in this project not protect against, and what would?

**Troubleshooting scenario**

Symptom: after a bad deployment, the rollback workflow fails at the build step for the old ref.

Diagnostic path: the workflow builds old content with the current build script. Read the error: an older commit may have a broken link the new checker rejects. Options, in order: pick a newer known-good ref, or restore the previous object versions in S3 directly (`aws s3api list-object-versions`, then copy the wanted `VersionId` over the current object) and invalidate. Then fix forward in Git so the repository and the bucket agree again.

**Common mistakes**

- Quoting an RTO I have never measured.
- Thinking `prevent_destroy` stops a console deletion.
- Forgetting that restoring state from an old version can make Terraform try to recreate things that already exist.

**A strong answer includes** (question 5)

- State still records the deleted resources. A plan will show them as missing and propose to create them. The bucket name contains a random suffix kept in state, so the same name is reused if still free.
- Apply, wait for the distribution, confirm the bucket policy and aliases. The certificate and DNS records may be intact, which saves validation time.
- Deploy the site from Git with the deploy workflow. Update the GitHub environment variables if the distribution ID changed.
- I have not rehearsed it, so I do not have a measured recovery time. Most of the wait would be the distribution update and the redeploy. S3 versions are gone with the bucket, so content recovery depends entirely on Git.

**Practice exercise**

Pick one object in the dev bucket and run `aws s3api list-object-versions --bucket <dev bucket> --prefix index.html`. Write out, without running them, the exact commands to restore the second-newest version and invalidate the cache. Compare with [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md).

---

## 18. Cost optimization

**Relevant files**

- [COST_MANAGEMENT.md](COST_MANAGEMENT.md)
- [modules/cloudfront/variables.tf](../modules/cloudfront/variables.tf) (`price_class`)
- [modules/s3-static-site/main.tf](../modules/s3-static-site/main.tf) (lifecycle rule)
- [bootstrap/main.tf](../bootstrap/main.tf) (state lifecycle rule)
- [DECISIONS.md](DECISIONS.md)

**What I implemented**

- A serverless, pay-per-use design: no servers, no NAT gateways, no load balancers.
- `price_class` as a validated variable.
- Lifecycle rules (planned) so old object versions do not accumulate.
- S3 native state locking, which avoids a DynamoDB table.
- Decisions not to deploy WAF, access logging or customer managed KMS keys, each recorded with its cost.

**Why it was built this way**

- At this traffic level almost every per-request charge rounds to cents. The costs that do not scale down are fixed monthly fees, so the design avoids them.
- The main fixed cost is the Route 53 hosted zone at about $0.50 per zone per month. A WAF web ACL would add about $5 per month per ACL plus rules and requests, which would be the largest line item.
- I have not measured per-customer cost. The account's month-to-date total was about $4 at the time of the audit, and that includes unrelated legacy resources. I will not quote a per-site figure as fact.

**Concepts I must understand**

- The cost drivers: CloudFront data transfer out and requests, S3 storage and requests, Route 53 zones and queries, invalidation paths beyond the free 1,000 per month, ACM public certificates being free.
- Free tier effects and why a new account's bill understates steady-state cost.
- Fixed versus variable cost.
- Cost allocation tags and why the `Customer` and `Environment` tags matter.
- AWS Budgets: actual versus forecast alerts, and that a budget does not stop spending.

**Interview questions**

Beginner

1. What does this platform cost to run, and what is that number based on?
2. What is the single largest fixed monthly cost in the design?

Intermediate

3. How does the lifecycle rule affect cost, and what does it trade away?
4. The workflow invalidates `/*` on every deployment. What does that cost, and when would it start to matter?

Advanced

5. A customer's site suddenly receives a large traffic spike or a deliberate flood. What happens to the bill, what limits it, and what would I add?
6. How would I report cost per customer if I had ten customers in this account?

**Troubleshooting scenario**

Symptom: a Budgets alert email says the forecast will exceed the monthly budget.

Diagnostic path: open Cost Explorer, group by service, then by usage type, for the last 14 days. Look for the step change and its date. If it is CloudFront data transfer, check the distribution's request metrics and popular objects report. If it is not a service this platform uses, it is one of the legacy resources in the account. Group by the `Customer` tag to confirm (tags must be activated as cost allocation tags first).

**Common mistakes**

- Inventing a cost figure or a savings percentage.
- Saying "it is in the free tier" as if that were a design property.
- Believing a budget caps spend. It only notifies.

**A strong answer includes** (question 5)

- CloudFront charges per GB out and per request with no built-in ceiling, so a flood is billed.
- What limits it now: nothing automatic. Caching reduces origin cost, not edge cost. Budgets alerts tell me after the fact.
- What I would add, with costs: a WAF rate-based rule (the web ACL fee makes it the largest fixed item), or geographic restriction if the audience is regional. CloudFront flat-rate plans are another route I would need to read up on before recommending.
- State the accepted risk plainly: for a personal portfolio I chose alerting over prevention.

**Practice exercise**

Run `aws ce get-cost-and-usage --time-period Start=<first of month>,End=<today> --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE` (read-only; note that Cost Explorer API calls cost $0.01 each). Rank the services and identify which belong to this platform and which are legacy.

---

## 19. Architectural trade-offs

**Relevant files**

- [DECISIONS.md](DECISIONS.md)
- [ARCHITECTURE.md](ARCHITECTURE.md)
- [.trivyignore](../.trivyignore)
- [modules/static-site-hosting/main.tf](../modules/static-site-hosting/main.tf)

**What I implemented**

- A written decision record for each significant choice, with the alternative that was rejected.
- A deliberately narrow platform: static sites only, one region, one account, one hostname per environment.
- A split between two repositories: infrastructure in one, site content and its deployment in another.

**Why it was built this way**

- S3 plus CloudFront was chosen over Amplify Hosting or a container because the goal was to build and understand each layer. A managed service would be less work and teach less.
- Two repositories mean the site pipeline needs no Terraform access and the infrastructure repository holds no content. The cost is coordination: the workflow depends on Terraform outputs that I copy into GitHub variables by hand.
- Manual `terraform apply` trades speed and consistency for control, given that I cannot enforce pipeline approvals on this plan.

**Concepts I must understand**

- Every choice here, its alternative, and the condition under which the alternative becomes the better answer.
- Build versus buy.
- Single account versus multi-account.
- Reversible versus hard-to-reverse decisions.
- The limits of the design: no server-side logic, no per-path behaviours, no multi-domain support, no automated apply.

**Interview questions**

Beginner

1. Why S3 and CloudFront and not a single EC2 instance running a web server?
2. Why are there two Git repositories?

Intermediate

3. Why not use AWS Amplify Hosting, which does all of this with a few clicks?
4. The Terraform outputs are copied by hand into GitHub environment variables. What could go wrong, and how would I remove that step?

Advanced

5. If this platform had to host 50 customer sites, what breaks first, and what would I redesign?
6. Which decision in this project would I make differently if I started again, and why?

**Troubleshooting scenario**

Symptom: a new requirement arrives: a customer needs a contact form that sends email.

Diagnostic path: this is a design question, not a fault. The platform has no compute. My own portfolio's contact form calls an API Gateway, Lambda and SES backend that was built separately and is not in this repository. Options are to add an optional API module, to point customers at a third-party form service, or to say it is out of scope. Identify what each adds: a new IAM surface, CORS, abuse control, cost, and a second thing to monitor.

**Common mistakes**

- Defending every decision as correct. Some were right only for a learning project.
- Describing the platform as "multi-tenant" or "production-grade" without qualifying it. It hosts one customer, and that customer is me.
- Not knowing the alternative that was rejected.

**A strong answer includes** (question 5)

- Operations first: 100 root directories applied by hand does not scale. I would need automated plan and apply with real approvals, or a different layout such as one root driven by a customer map (with a larger blast radius).
- Account limits and isolation: CloudFront distributions and certificates per account have quotas, and one account is one blast radius. Customers of any size want their own account.
- Shared pieces: one state bucket, one hosted zone, one OIDC provider.
- Cost and reporting: per-customer cost allocation and monitoring would have to exist before the tenth customer, not the fiftieth.

**Practice exercise**

Choose three entries in [DECISIONS.md](DECISIONS.md). For each, argue the opposite decision aloud for one minute as if I believed it. Note where my real reasoning was weak.

---

## 20. Customer infrastructure provisioning

**Relevant files**

- [scripts/New-CustomerConfig.ps1](../scripts/New-CustomerConfig.ps1)
- [templates/customer-environment/main.tf.tpl](../templates/customer-environment/main.tf.tpl)
- [templates/customer-environment/providers.tf.tpl](../templates/customer-environment/providers.tf.tpl)
- [templates/customer-environment/variables.tf.tpl](../templates/customer-environment/variables.tf.tpl)
- [templates/customer-environment/tests/environment_guard.tftest.hcl.tpl](../templates/customer-environment/tests/environment_guard.tftest.hcl.tpl)
- [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md)
- [modules/static-site-hosting/variables.tf](../modules/static-site-hosting/variables.tf)

**What I implemented**

- A PowerShell generator that creates `customers/<name>/dev` and `customers/<name>/prod` from templates. It writes local files only, validates the name, and refuses to overwrite an existing customer directory.
- Templates with placeholders for customer name, environment, state bucket and domain, including the environment guard tests.
- An onboarding guide covering DNS, connecting a site repository, deploy roles and GitHub environments, and offboarding.
- Verified so far: the generator's success, duplicate and invalid-name cases, and that generated configuration passes `fmt`, `validate` and its tests. No second customer has been provisioned in AWS.

**Why it was built this way**

- Generated directories keep each customer as plain, readable Terraform with its own state. The trade-off is that a template change does not reach existing customers automatically.
- The script does not run Terraform or touch AWS or GitHub. A person reviews and applies. That is slower and safer.
- Offboarding is documented as a manual, ordered procedure because `prevent_destroy` and versioned buckets intentionally block a casual `terraform destroy`.

**Concepts I must understand**

- Templating versus a single data-driven configuration (`for_each` over a customer map), and the blast-radius difference.
- Naming rules and why `customer_name` is validated (S3 bucket naming, length limits, uniqueness).
- The manual steps Terraform does not cover: GitHub environments and variables, the site repository's OIDC subject, DNS for external domains.
- What must be unique per customer and what is shared.
- Offboarding order: disable, empty, remove protection, destroy, clean up state.

**Interview questions**

Beginner

1. What do I run to add a new customer, and what does it create?
2. Why does the generator refuse to run if the customer directory already exists?

Intermediate

3. After the generator runs, what steps remain before the customer's site is live?
4. A module gains a new required variable. How do existing customers pick that up, and what is the risk?

Advanced

5. Compare the generated-directory approach with a single root that uses `for_each` over a map of customers. When would I switch?
6. Walk through offboarding a customer completely. What blocks a simple `terraform destroy`, and why is that deliberate?

**Troubleshooting scenario**

Symptom: the first `terraform plan` for a generated customer fails validation on `github_oidc_subject`.

Diagnostic path: the guard requires the subject to end with `:environment:dev` or `:environment:prod` to match the directory. Check the value in `terraform.tfvars`. Then confirm the real subject the customer's repository will present: the format depends on whether the repository uses the default claim or the immutable-ID format, and the repository and owner IDs differ for every repository. Get the IDs with `gh api repos/<owner>/<repo> --jq '.id, .owner.id'` and build the string from those.

**Common mistakes**

- Calling the generator "self-service provisioning". It scaffolds files. A person does the rest.
- Forgetting the new directories must be added to the CI workflow matrices.
- Saying the platform has onboarded customers. It has one tenant.

**A strong answer includes** (question 5)

- Generated directories: one state and one plan per customer environment, small blast radius, easy to read, but changes must be rolled out customer by customer and drift between customers is possible.
- Single root with `for_each`: one change reaches everyone, less code, but one state, one lock, slower plans, and one mistake can touch every customer.
- A middle route is tooling that iterates over directories (or a tool such as Terragrunt), keeping separate state while removing the manual loop.
- I would switch when the per-customer rollout work exceeds the risk I am avoiding, and not before I have automated plans with real approval controls.

**Practice exercise**

Run `powershell -File scripts\New-CustomerConfig.ps1 -CustomerName practice-co`, then `terraform init -backend=false`, `terraform validate` and `terraform test` in the generated dev directory. Read every generated file. Then delete `customers\practice-co` and confirm `git status` shows nothing left behind.

---

## Likely opening questions

These are the questions an interviewer is most likely to ask in the first ten minutes after reading the README. I should be able to answer each in under two minutes, without notes, and then go deeper on request.

1. Walk me through the architecture from a visitor typing the URL to the page loading.
2. How does a code change get from your laptop to production, and what could stop it on the way?
3. How does GitHub Actions authenticate to AWS, and why did you not use access keys?
4. The S3 bucket is private. How does CloudFront read it, and what stops another distribution from doing the same?
5. How are dev and prod separated, and what do they still share?
6. Where is your Terraform state, how is it locked, and how would you recover it?
7. What did you test, how, and what have you not tested?
8. What is the weakest part of this project from a security point of view?
9. Tell me about something that went wrong and how you fixed it.
10. What would you change to run this for real customers?

For each one, the answer should contain a specific file, resource or command from this repository, one trade-off, and one honest limit.
