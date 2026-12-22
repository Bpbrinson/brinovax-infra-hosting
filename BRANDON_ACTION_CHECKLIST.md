# Brandon's Action Checklist

Created 2026-12-06. Every task here needs you: an approval, a credential, a decision, or a setting only the account owner can change. Anything that could be done without you is already done and is not listed. Anything already verified is not listed.

## Where things stand

Updated 2026-12-22.

**Done and verified:** Terraform applied to bootstrap, dev and prod; both repositories merged; site promoted to production; `moved` blocks removed; rollback tested on dev; live isolation test passed; ADR-013 corrected; budget alerts pointed at your current mailbox. Evidence is in section 6 of [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md).

## What is left

1. **P1-5 (remainder)** Confirm a budget alert email actually arrives.
2. **P0-1 (remainder)** MFA on your IAM user; retire the older access key. Deferred by you; the largest remaining risk.
3. **P2-2** License (leaving none is a valid choice).
4. **P1-6** Plan role and drift detection (optional). The weekly schedule was removed on 2026-12-22; restoring it is one extra step if you set the role up.
5. **P2-4** Update the portfolio page, résumé and LinkedIn.
6. **P2-5** Interview study.
7. **P3** when you have time.

Deferred by decision: **P1-1** production gate (accepted risk).

For help with the portfolio page, an Upwork profile or interview practice from another AI assistant, give it [docs/AI_ASSISTANT_BRIEF.md](docs/AI_ASSISTANT_BRIEF.md). It states what is verified and what wording to avoid.

Conventions: commands are PowerShell, run from `C:\Users\brand\OneDrive\Documents\new-brinovax` unless a task says otherwise. Bash scripts run through `& "C:\Program Files\Git\bin\bash.exe" <script>`. If any step's result differs from "Expected", stop and investigate before continuing.

---

# P0 — Critical security or functional blockers

## P0-1 Secure the root user and your IAM user

- [x] Root: MFA on, no access keys (verified read-only 2026-12-06)
- [ ] IAM user: MFA device assigned
- [ ] IAM user: older access key deactivated, later deleted

**Why you:** only the account owner can change root credentials and MFA devices.

**What was found (2026-12-06):** root had no MFA and had access keys. A re-check later the same day shows root MFA on and no root keys, so steps 1 and 2 are done. Still open: your administrator IAM user has two active access keys and no MFA device. One leaked key is full control of the account.

**Location:** AWS Console. Root: sign in as root, then account menu, "Security credentials". User: IAM, Users, Brandon, "Security credentials".

**Steps**

1. Sign in as **root**. Under "Multi-factor authentication", assign an MFA device.
2. Still as root, under "Access keys": if any exist, check nothing uses them, then delete them. Root should have no access keys.
3. Sign in as your IAM user. Assign an MFA device to it.
4. Find out which of your two access keys is in use:

   ```powershell
   aws iam list-access-keys --user-name Brandon --query "AccessKeyMetadata[].[AccessKeyId,Status,CreateDate]" --output table
   aws iam get-access-key-last-used --access-key-id <each key id>
   ```

5. Deactivate the key you do not use (reversible). After a week with no problems, delete it.

   ```powershell
   aws iam update-access-key --user-name Brandon --access-key-id <old key id> --status Inactive
   # one week later
   aws iam delete-access-key --user-name Brandon --access-key-id <old key id>
   ```

**Expected output / verification**

```powershell
aws iam get-account-summary --query "SummaryMap.{RootMFA:AccountMFAEnabled,RootKeys:AccountAccessKeysPresent}"
aws iam list-mfa-devices --user-name Brandon --query "MFADevices[].SerialNumber"
```

`RootMFA` is `1`, `RootKeys` is `0`, and one MFA serial number is listed.

**Effort:** 20 to 30 minutes. **AWS cost:** none.

**Risks:** deleting a key that an older project or another computer still uses breaks that thing. Deactivate first, delete later. Losing an MFA device locks you out; store the recovery method.

**Dependencies:** none.

**Acceptance criteria:** root has MFA and no access keys; your user has MFA and exactly one active access key.

**Know the limit:** MFA on the user protects console sign-in. Your CLI access key still works without MFA. Closing that properly is P3-5.

---

## P0-2 Fix the dev `WEBSITE_URL` variable in GitHub

- [x] Done by you 2026-12-06; verified with `gh variable list` (dev is `https://dev.portfolio.brinovax.com`)

**Why you:** changing GitHub settings needs your approval.

**What was found:** in the site repository's `dev` environment, `WEBSITE_URL` is `https://dev.portfolio.com`. That is not your site. The old workflow never read it. The new one smoke tests that URL, so every dev deployment would fail.

**Location:** GitHub, `Bpbrinson/brinovax-portfolio-site`, Settings, Environments, `dev`, Environment variables.

**Command**

```powershell
gh variable set WEBSITE_URL --env dev --repo Bpbrinson/brinovax-portfolio-site --body "https://dev.portfolio.brinovax.com"
```

**Verification**

```powershell
gh variable list --env dev  --repo Bpbrinson/brinovax-portfolio-site
gh variable list --env prod --repo Bpbrinson/brinovax-portfolio-site
```

Expected: dev shows `https://dev.portfolio.brinovax.com`; prod shows `https://portfolio.brinovax.com`. Each environment has four variables: `AWS_ROLE_ARN`, `CLOUDFRONT_DISTRIBUTION_ID`, `S3_BUCKET`, `WEBSITE_URL`.

**Effort:** 2 minutes. **Cost:** none. **Risks:** none; nothing live reads the value today.

**Dependencies:** none. **Acceptance criteria:** the dev value is the real dev URL, with no trailing slash.

---

## P0-3 Add `resume.pdf` to the site, or remove the links

- [x] Done 2026-12-06: the résumé you supplied is committed as `resume.pdf` on the site branch and the build passes its link check. It goes live with P0-6. Note that the PDF shows your phone number and email address; replace the file before P0-6 if you do not want those on a public site.

**Why you:** it is your résumé, and your decision whether to publish it.

**What was found:** `index.html` (three places) and `case-study.html` (one place) link to `resume.pdf`. The file is not in the site repository, so the live link is broken. The new build step refuses to deploy a site with a broken local link.

**Location:** `customers\brandon_portfolio\site\`

**Steps (choose one)**

- **Add it:** save your résumé as `customers\brandon_portfolio\site\resume.pdf`. Before publishing, remove anything you do not want public (home address, phone number).
- **Remove it:** delete the four links from the two HTML files.

**Verification**

```powershell
cd customers\brandon_portfolio\site
& "C:\Program Files\Git\bin\bash.exe" scripts/build.sh . "$env:TEMP\site-build-check"
```

Expected: the last lines list the built files, with no `::error` line, and the command exits 0.

**Effort:** 5 minutes. **Cost:** none. **Risks:** publishing personal details in the PDF.

**Dependencies:** none. Blocks P0-6. **Acceptance criteria:** the build script succeeds.

---

## P0-4 Review and apply the Terraform changes

- [x] bootstrap applied by you; verified read-only 2026-12-07 (lifecycle rule enabled, ownership `BucketOwnerEnforced`)
- [x] dev applied by you; verified 2026-12-08 (smoke test 9 of 9)
- [x] prod applied by you; verified 2026-12-08 (smoke test 9 of 9, read-only checks 35 of 35, isolation simulation 52 of 52)

**Why you:** `terraform apply` changes live AWS resources. Rule 1: never without your explicit approval. The prod step changes the production distribution.

**What will change**

| Root | Plan summary to expect | What it is |
|---|---|---|
| `bootstrap` | `2 to add, 0 to change, 0 to destroy` | Lifecycle rule and ownership controls on the state bucket |
| `customers/brandon_portfolio/dev` | `2 to add, 1 to change, 0 to destroy`, and 14 lines saying "has moved to" | Lifecycle rule, ownership controls; distribution updated in place (HTTP/3, security headers, error page) |
| `customers/brandon_portfolio/prod` | The same | The same |

**Read this before you start**

- **"has moved to"** means Terraform is renaming addresses in state because the code now uses the wrapper module. Nothing in AWS is touched by a move.
- **The lifecycle rules permanently delete old object versions.** Site buckets: versions replaced more than 30 days ago. State bucket: versions older than 90 days, always keeping the 10 newest. On 2026-12-06 the oldest state version was from 2026-11-10, so nothing in the state bucket is old enough yet. Old site versions older than 30 days will go. The site itself is in Git, so nothing unrecoverable is lost. If you want a longer window, change `noncurrent_version_retention_days` before applying.
- **HSTS.** After the apply, browsers that visit are told to use HTTPS only for these hostnames for a year. That is what you want, and it is hard to undo.

**Steps**

1. Look at what changed and commit it locally (no push yet), so what you apply is what is recorded:

   ```powershell
   git status
   git diff
   git add -A
   git status
   git commit -m "Harden platform: wrapper module, lifecycle rules, security headers, tests, CI, docs"
   ```

   Check the second `git status` before committing: no `terraform.tfstate`, no `*.tfplan`, no `.env`.

2. **bootstrap**

   ```powershell
   terraform -chdir=bootstrap init
   terraform -chdir=bootstrap plan
   ```

   Safe to proceed when: the summary is exactly `Plan: 2 to add, 0 to change, 0 to destroy.` and the two resources are `aws_s3_bucket_lifecycle_configuration.state_bucket_lifecycle` and `aws_s3_bucket_ownership_controls.state_bucket_ownership`. Then:

   ```powershell
   terraform -chdir=bootstrap apply
   ```

3. **dev**

   ```powershell
   terraform -chdir=customers/brandon_portfolio/dev init
   terraform -chdir=customers/brandon_portfolio/dev plan
   ```

   Safe to proceed when all of these are true:
   - the summary is exactly `Plan: 2 to add, 1 to change, 0 to destroy.`;
   - there are 14 "has moved to" lines;
   - the only "will be created" resources end in `customer_bucket_lifecycle` and `customer_bucket_ownership`;
   - the only "will be updated in-place" resource is `module.site.module.website_cdn.aws_cloudfront_distribution.site_distribution`;
   - the words "destroyed" and "must be replaced" do not appear anywhere.

   **Stop if any line says destroy or replace.** Do not apply. Bring the plan output back.

4. **Do the lock test now (this is P1-4).** Run `terraform -chdir=customers/brandon_portfolio/dev apply` and leave it waiting at the `Enter a value:` prompt. In a **second** PowerShell window:

   ```powershell
   cd C:\Users\brand\OneDrive\Documents\new-brinovax
   terraform -chdir=customers/brandon_portfolio/dev plan
   ```

   Expected in the second window: `Error: Error acquiring the state lock`, with a lock ID and your user name. That is the lock working. Go back to the first window and type `yes`.

5. Wait for the apply to finish (the distribution update takes several minutes). Then verify dev:

   ```powershell
   & "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://dev.portfolio.brinovax.com
   terraform -chdir=customers/brandon_portfolio/dev plan
   ```

   Expected: `9 passed, 0 failed` (before the apply it was 7 and 2), and the plan says `No changes.` Open the dev site in a browser and check it looks right. Visit a page that does not exist; you should get your error page.

6. **prod**, only after dev is verified. Same commands with `prod` in the path, same conditions on the plan, then:

   ```powershell
   & "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://portfolio.brinovax.com
   terraform -chdir=customers/brandon_portfolio/prod plan
   ```

7. Run the read-only checks over everything:

   ```powershell
   & "C:\Program Files\Git\bin\bash.exe" tests/aws-readonly-checks.sh customers/brandon_portfolio
   & "C:\Program Files\Git\bin\bash.exe" tests/iam-isolation-checks.sh customers/brandon_portfolio
   ```

   Expected: `35 passed, 0 failed` and `52 passed, 0 failed`.

**Effort:** 45 to 60 minutes, mostly waiting for CloudFront.

**AWS cost:** none added. Storage falls slightly as old versions expire.

**Risks:** a distribution update applies to live traffic; it is an in-place change with no downtime expected, but verify straight away. If the smoke test fails after dev, do not continue to prod. To back out, `git revert` the commit and plan again: the result should offer to remove the two new resources and revert the distribution, and you can decide then.

**Dependencies:** none (P0-1 first is wise, not required).

**Acceptance criteria:** all three roots plan `No changes`; both smoke tests report 9 of 9; both check scripts report zero failures.

**Afterwards:** update the numbers in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md) (smoke test 9 of 9, date applied), or ask for that to be done.

---

## P0-5 Push the infrastructure branch and run CI for the first time

- [x] Committed, pushed, pull request opened (2026-12-06)
- [x] Checks green: first run of Terraform CI on pull request #1, 12 of 12 jobs passed (2026-12-06)
- [x] Merged by you (2026-12-08)

**Why you:** pushing to a remote needs your approval (rule 8). The CI workflows have never run on GitHub, so the first run is itself a test.

**Location:** this repository; GitHub `Bpbrinson/brinovax-infra-hosting`, Actions tab.

**Steps**

```powershell
git push -u origin feat/platform-hardening
gh pr create --fill --base main
gh pr checks --watch
```

**Expected:** the "Terraform CI" workflow runs four job groups: Format, Validate and test (nine directories), TFLint, Security scan (Trivy). All green. The "Terraform plan and drift check" workflow does not run on pull requests, and skips itself anyway until P1-6.

If a job fails, read its log. Locally all of these pass, so a failure is most likely an environment difference (a tool download, a path). Bring the log back if it is not obvious.

When green, merge:

```powershell
gh pr merge --merge
git checkout main
git pull
```

**Effort:** 15 minutes. **AWS cost:** none (this workflow has no AWS access). GitHub Actions: roughly 12 short jobs from your included minutes.

**Risks:** low. The repository is public, so the branch, the pull request and the CI logs are public too. The CI workflow has no AWS access and no secrets. No workflow here can change AWS.

**Dependencies:** P0-4 step 1 (the commit). **Acceptance criteria:** the pull request's checks are green and the branch is merged.

---

## P0-6 Ship the new site pipeline: deploy dev, then production

- [x] Pushed and merged; dev deployed and smoke tested (2026-12-08)
- [x] Promoted to prod and verified (2026-12-08)

**Why you:** pushing to `main` in the site repository deploys to dev automatically, and promoting to prod is a production deployment (rule 3).

**Location:** `customers\brandon_portfolio\site`; GitHub `Bpbrinson/brinovax-portfolio-site`, Actions tab.

**What is new there:** `scripts/build.sh`, `scripts/smoke-test.sh`, `.github/actions/deploy/`, a rewritten `deploy.yml`, `rollback.yml`, `isolation-test.yml`, `.gitattributes`.

**Steps**

1. Review and commit:

   ```powershell
   cd customers\brandon_portfolio\site
   git status
   git diff
   git add -A
   git commit -m "Build once, smoke test, promote; add rollback and isolation test workflows"
   git push -u origin feat/deploy-hardening
   gh pr create --fill --base main
   ```

2. Merge. **This deploys to dev.**

   ```powershell
   gh pr merge --merge
   gh run watch
   ```

   Expected: jobs "Build and validate" and "Deploy to dev" succeed; "Promote to prod" is skipped. The run summary says "Deployed to dev ... Smoke test: passed".

3. Check dev:

   ```powershell
   curl.exe -s https://dev.portfolio.brinovax.com/build-info.json
   git rev-parse origin/main
   ```

   Expected: the `commit` in the JSON equals the SHA printed by Git.

4. When you are happy with dev, promote to production. **This changes the live site.**

   ```powershell
   gh workflow run deploy.yml --ref main
   gh run watch
   curl.exe -s https://portfolio.brinovax.com/build-info.json
   ```

   Expected: all three jobs succeed, and prod reports the same commit.

**Effort:** 20 minutes. **AWS cost:** none (one invalidation per deployment, inside the free allowance).

**Risks:** this workflow has never run on GitHub. If "Build and validate" fails, nothing is uploaded and the live sites are unchanged. If "Deploy to dev" fails part-way, dev may be half-updated; fix and re-run, prod is not affected. If prod looks wrong afterwards, use the rollback workflow (P1-3 describes it), with the previous commit.

**Dependencies:** P0-2, P0-3. P0-4 is not required first, but do it first so one thing changes at a time.

**Acceptance criteria:** both sites serve `build-info.json` with the merged commit, and both runs show a passed smoke test.

---

# P1 — Required for project completion

## P1-1 Decide how to enforce the production gate

- [x] Decision made 2026-12-07: the site repository stays private and no enforced gate is added for now. Accepted risk for a single-maintainer project; may be revisited later. The options below are kept for that day.
- [ ] Implemented and tested (deferred)

**Why you:** it is a choice about repository visibility, money, or a GitHub OIDC setting. All three are yours.

**The problem:** the prod deploy role trusts any job in the site repository that declares `environment: prod`. GitHub is supposed to restrict who can use that environment, but on a free private repository the controls do not exist: no required reviewers, no deployment branch rules, no branch protection. So a workflow on any branch could deploy to production. With one person holding write access the practical risk is small, but ADR-009 and MVP criterion 4 are not met, and an interviewer may ask.

**Options**

| Option | What you do | Cost | Notes |
|---|---|---|---|
| A. Make the site repository public (recommended if you are comfortable) | Change visibility, then configure the environment | Free | The site's content is already public. Workflow logs become public and show the bucket name and role ARN (identifiers, not secrets). |
| B. GitHub Pro | Upgrade, then configure the environment | About $4 a month | Repository stays private. |
| C. Put the branch in the OIDC subject | Customise the repository's OIDC subject claim to include `ref`, change the trust policy to match | Free | Enforced by AWS, which is stronger. But it changes the subject for both roles, needs a Terraform change (the modules currently require the subject to end with `:environment:<env>`), and how it combines with your repository's ID-based subject format must be tested. Ask for this to be prepared if you choose it. |

**For A or B, the configuration**

Location: `Bpbrinson/brinovax-portfolio-site`, Settings, Environments, `prod`.

1. "Deployment branches and tags": choose "Selected branches and tags", add `main`.
2. "Required reviewers": add yourself. Leave "Prevent self-review" off, or you cannot approve your own deployments.
3. Settings, Rules, Rulesets (or Branches): protect `main` — require a pull request before merging, block force pushes.
4. Do the same branch rule for `dev` if you want only `main` to deploy there.

**Verification (the negative test)**

Do this only after the configuration above is in place.

1. Create a branch in the site repository. In `.github/workflows/deploy.yml` on that branch, delete the `if:` line of the `deploy-prod` job, so the workflow itself no longer refuses. Change nothing else, and push the branch.
2. Start the workflow from that branch: `gh workflow run deploy.yml --ref <branch>`.
3. Expected: dev deploys, then the prod job **fails before it starts**, with a message that the branch is not allowed to deploy to the `prod` environment. That refusal comes from GitHub, not from the workflow file, which is the point.
4. Delete the branch. Then start the workflow from `main`: expected, the prod job waits for your approval.

If step 3 does not refuse, the rule is not working and the branch's copy of the site is deployed to production. The branch is identical to `main` apart from the workflow line, so the site content would be the same; fix the rule and repeat.

**Effort:** 30 minutes for A or B. **AWS cost:** none.

**Risks:** A makes the repository's history public; check it first (it contains the site's files and workflow history only). Changing visibility is not easily undone in practice, since anything public may be copied.

**Dependencies:** P0-6. **Acceptance criteria:** a run from a non-main branch cannot reach production, and a run from `main` requires an approval.

---

## P1-2 Run the live isolation test

- [x] Done 2026-12-22: both attempts refused with `AccessDenied`; nothing written to the prod bucket

**Why you:** it runs a workflow that attempts a write against production (expected to be refused). That needs your approval.

**What it does:** signs in as the **dev** role, confirms the credentials work, then tries to copy a small file to the **prod** bucket and to invalidate the **prod** distribution. It passes only if AWS answers `AccessDenied` to both.

**Location:** site repository, Actions, "Isolation test (dev role must not reach prod)".

**Commands** (from this repository's root)

```powershell
$bucket = terraform -chdir=customers/brandon_portfolio/prod output -raw bucket_name
$dist   = terraform -chdir=customers/brandon_portfolio/prod output -raw distribution_id
gh workflow run isolation-test.yml --repo Bpbrinson/brinovax-portfolio-site --ref main -f prod_bucket=$bucket -f prod_distribution_id=$dist
gh run watch --repo Bpbrinson/brinovax-portfolio-site
```

**Expected:** the run is green. The log shows "PASS: write to prod refused with AccessDenied" and "PASS: invalidation of prod refused with AccessDenied".

**Verification that nothing was written**

```powershell
aws s3 ls "s3://$bucket/isolation-test.txt"
```

Expected: no output.

**Effort:** 10 minutes. **AWS cost:** none.

**Risks:** if isolation is broken, one text file lands in the prod bucket (visible at `/isolation-test.txt`) and the run fails. Delete the file and treat it as a real finding.

**Dependencies:** P0-6 (the workflow must be on `main`).

**Acceptance criteria:** green run; no file in the prod bucket. Record the run URL and date in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md). This closes MVP criterion 3.

---

## P1-3 Test the rollback workflow on dev

- [x] Done 2026-12-22: dev rolled back and forward, 49 seconds each

**Why you:** it is a deployment, and it needs two real releases to exist.

**Location:** site repository, Actions, "Roll back the site".

**Steps**

1. You need a previous commit to roll back to. After P0-6, make one small visible change to the site (for example a word in the footer), merge it, and let dev deploy. Note both SHAs:

   ```powershell
   cd customers\brandon_portfolio\site
   git log --oneline -3 origin/main
   ```

2. Roll dev back to the earlier one:

   ```powershell
   gh workflow run rollback.yml --ref main -f environment=dev -f ref=<previous sha>
   gh run watch
   curl.exe -s https://dev.portfolio.brinovax.com/build-info.json
   ```

   Expected: the JSON shows the previous commit, and the visible change is gone.

3. Put dev back on the latest version **with the rollback workflow, not the deploy workflow**. Starting the deploy workflow by hand would also promote to prod.

   ```powershell
   gh workflow run rollback.yml --ref main -f environment=dev -f ref=$(git rev-parse origin/main)
   gh run watch
   ```

**Effort:** 20 minutes. **AWS cost:** none.

**Risks:** dev only. A rollback to a commit from before `resume.pdf` existed will warn about the broken link and continue; that is intended.

**Dependencies:** P0-6. **Acceptance criteria:** dev served the old commit, then the new one, each confirmed by `build-info.json`. Record the time it took in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md). This closes MVP criterion 7.

---

## P1-4 Confirm state locking blocks a second run

- [x] Done. Run by the maintainer on 2026-12-22 on dev: `apply` held at its prompt, a second `plan` was refused. Result reported by the maintainer; the terminal output was not captured.

**Why you:** it needs an `apply` held at its confirmation prompt, which only happens with your approval. Open since PROGRESS step 1.7.

**Steps:** this is step 4 of P0-4. Do it there.

If P0-4 is already finished: a plan with no changes does not stop at a prompt, so wait for the next real infrastructure change and do the test then.

**Expected:** the second terminal prints `Error: Error acquiring the state lock`, including a lock ID and "Who:" with your user and machine.

**Effort:** 5 minutes, inside P0-4. **Cost:** none. **Risks:** none; the second command only fails. Never add `-lock=false`.

**Dependencies:** P0-4. **Acceptance criteria:** the lock error was seen. Record it in [docs/PROGRESS.md](docs/PROGRESS.md) step 1.7. This closes MVP criterion 5.

---

## P1-5 Reconcile the budgets and confirm alerts arrive

- [x] Decision made 2026-12-21: budgets stay as they are; ADR-013 and the cost document were corrected to match
- [ ] Alert email confirmed (all five alerts were re-pointed to the maintainer's current mailbox on 2026-12-21; receipt of a real alert is still unproven)

**Why you:** it is your money and your mailbox.

**What was found:** ADR-013 says a $25 budget with alerts at $5, $10, $20 actual and $25 forecast. The account has "My Monthly Cost Budget" at $20 (85% and 100% actual, 100% forecast) and "brinovax-brinovax-budget-dev" at $15 (100% actual, 80% forecast). Nobody has confirmed the emails arrive.

**Location:** AWS Console, Billing and Cost Management, Budgets.

**Steps**

1. Decide which is right. Either edit the budgets to match ADR-013, or edit ADR-013 in [docs/DECISIONS.md](docs/DECISIONS.md) and section 2 of [docs/COST_MANAGEMENT.md](docs/COST_MANAGEMENT.md) to match the account. Month-to-date spend on 2026-12-06 was $4.05 for the whole account, so either is workable.
2. Prove an alert fires: edit one budget, add an alert at an amount below current spend (for example $1 actual) to your email. Budgets evaluates a few times a day; the email should arrive within a day. Remove the test alert afterwards.
3. Optional and free: Billing, "Cost allocation tags", activate `Customer`, `Environment` and `Project`. After a day, Cost Explorer can show this platform's share of the bill.

**Verification**

```powershell
$acct = aws sts get-caller-identity --query Account --output text
aws budgets describe-budgets --account-id $acct --query "Budgets[].[BudgetName,BudgetLimit.Amount]" --output table
```

**Effort:** 15 minutes plus waiting for the email. **AWS cost:** none (two budgets are free).

**Risks:** none. **Dependencies:** none.

**Acceptance criteria:** the documents and the account agree, and you have one alert email in your inbox. This closes MVP criterion 8.

---

## P1-6 Create the read-only plan role and switch on drift detection

- [ ] Role applied
- [ ] Workflow run successfully

**Why you:** it creates an IAM role (rule 4), a new state file, and GitHub settings.

**What it is:** `platform/ci-roles` creates the role `brinovax-terraform-plan`. It can read state and resource settings and hold the state lock. It cannot change anything. With it, the "Terraform plan and drift check" workflow runs by hand and every Monday, and fails if live infrastructure differs from the code.

**Honest warning:** the role's permission list has never been used for a real plan. Expect the first run to fail with `AccessDenied` on one or two read actions. Add each missing action to [modules/github-terraform-plan-role/main.tf](modules/github-terraform-plan-role/main.tf), apply, and re-run. Add read actions only.

**Steps**

1. Create the GitHub environment. Location: `Bpbrinson/brinovax-infra-hosting`, Settings, Environments, New environment, name `terraform-plan`.

2. Work out the OIDC subject. Your site repository's subject uses numeric IDs, so this one very likely does too:

   ```powershell
   $ownerId = gh api repos/Bpbrinson/brinovax-infra-hosting --jq .owner.id
   $repoId  = gh api repos/Bpbrinson/brinovax-infra-hosting --jq .id
   "repo:Bpbrinson@$ownerId/brinovax-infra-hosting@${repoId}:environment:terraform-plan"
   ```

   Compare its shape with `github_oidc_subject` in `customers\brandon_portfolio\dev\terraform.tfvars`. They should differ only in repository name, repository ID and environment.

3. Create the variable file (it is ignored by Git):

   ```powershell
   cd platform\ci-roles
   Copy-Item terraform.tfvars.example terraform.tfvars
   notepad terraform.tfvars
   ```

   Set `github_oidc_provider_arn` (same value as in the dev variable file), `github_oidc_subject` (from step 2) and `state_bucket_name` (the `bucket` value in `customers\brandon_portfolio\dev\providers.tf`).

4. Plan and apply:

   ```powershell
   terraform init
   terraform plan
   ```

   Safe to proceed when: `Plan: 2 to add, 0 to change, 0 to destroy.` (an IAM role and its inline policy). Then `terraform apply`.

5. Store the role ARN as a **repository** variable (not an environment variable; the workflow reads it before it selects the environment):

   ```powershell
   gh variable set AWS_PLAN_ROLE_ARN --repo Bpbrinson/brinovax-infra-hosting --body (terraform output -raw terraform_plan_role_arn)
   ```

6. Run it:

   ```powershell
   gh workflow run terraform-plan.yml --repo Bpbrinson/brinovax-infra-hosting --ref main
   gh run watch --repo Bpbrinson/brinovax-infra-hosting
   ```

**Expected:** three jobs (bootstrap, dev, prod), each summary reading "No changes. Live infrastructure matches the configuration."

- If the role cannot be assumed: the subject is wrong. The error is `Not authorized to perform sts:AssumeRoleWithWebIdentity`. Fix the variable file and apply again.
- If a plan fails with `AccessDenied`: see the warning above.

**Effort:** 30 to 60 minutes including one or two permission fixes. **AWS cost:** none (IAM is free).

**Risks:** the role can read all Terraform state. Keep its subject exact. It cannot modify resources.

**Dependencies:** P0-4, P0-5. **Acceptance criteria:** a manual run shows three green jobs with no changes.

---

## P1-7 Remove the `moved` blocks

- [x] Done 2026-12-21: blocks removed from dev and prod; both plans report `No changes.`; offline checks 17 of 17

**Why you:** it can only happen after you have applied both environments, and it ends with a plan against live state.

**Steps:** in `customers\brandon_portfolio\dev\main.tf` and `customers\brandon_portfolio\prod\main.tf`, delete the three `moved { ... }` blocks and the comment above them. Then:

```powershell
terraform -chdir=customers/brandon_portfolio/dev plan
terraform -chdir=customers/brandon_portfolio/prod plan
& "C:\Program Files\Git\bin\bash.exe" tests/run-offline.sh
```

**Expected:** both plans say `No changes.`; offline checks pass. Commit through a pull request.

**Effort:** 10 minutes. **Cost:** none.

**Risks:** if you remove them **before** an environment is applied, the plan for that environment will propose destroying and recreating everything. If a plan shows anything other than "No changes", put the blocks back.

**Dependencies:** P0-4 complete for both dev and prod. **Acceptance criteria:** no `moved` blocks remain and both plans are empty.

---

# P2 — Required for portfolio publication

## P2-1 Decide what to do about identifiers in tracked files and history

- [x] Settled 2026-12-06: you made the repository public with its history, which is option A below. The history was scanned for access keys and private keys before the branch was pushed; none found. The rest of this section is kept as the record of what was considered.

**Why you:** the only complete fix is rewriting Git history or starting a fresh repository. Neither is done without you (rule 8).

**What was found:** `bootstrap/terraform.tfvars` and the dev and prod `terraform.tfvars` are tracked on purpose. They contain the AWS account ID, the hosted zone ID and GitHub repository IDs. The state bucket name is in each `providers.tf`. These are identifiers, not credentials. No secret was found in the history of either repository.

See for yourself:

```powershell
$acct = aws sts get-caller-identity --query Account --output text
git log --all --oneline -S $acct
git grep -n $acct
```

**Options**

| Option | Effect | Cost in effort |
|---|---|---|
| A. Accept it | Publish as is. AWS does not treat account IDs as secret, though many teams prefer not to publish them. | None |
| B. New public repository from the current tree (recommended if publishing) | Keep this repository private as the working copy. Create a second, public repository containing one clean commit with the `.example` files only and placeholder values in `providers.tf` backend blocks. | 30 minutes; you maintain two remotes or publish snapshots |
| C. Rewrite history here | Remove the values from every commit with `git filter-repo`, then force-push | Risky; breaks existing clones; old commits may persist on GitHub |

**Effort:** a decision, then up to 30 minutes. **Cost:** none.

**Risks:** once public, assume it is copied forever.

**Dependencies:** none. Blocks P2-3. **Acceptance criteria:** the choice is recorded in ADR-021 in [docs/DECISIONS.md](docs/DECISIONS.md).

---

## P2-2 Choose a license

- [ ] Done

**Why you:** a license is a legal decision about your work. None has been chosen on your behalf.

**Options:** MIT (short, permissive, most common for portfolio projects); Apache-2.0 (permissive, with a patent grant); no license (others may read the code but have no right to use it).

**Steps:** add a `LICENSE` file at the repository root (GitHub: Add file, Create new file, name it `LICENSE`, and pick a template), and update the "License" section at the end of [README.md](README.md).

**Effort:** 5 minutes. **Cost:** none. **Dependencies:** none. The repository is now public with no license, which means visitors may read the code but have no right to reuse it. That is a legitimate choice; make it deliberately.

**Acceptance criteria:** a `LICENSE` file exists, or the README states that no license is granted, by your choice.

---

## P2-3 Decide repository visibility and fix the GitHub links on the portfolio

- [x] Done 2026-12-06: you made the repository public. A signed-out request to the repository URL returns 200, so the six links on the portfolio now work. The text below describes the situation before that.

**Why you:** rule 8, and the instruction not to expose the repository without your authorisation.

**What was found:** the portfolio site has six links to `https://github.com/Bpbrinson/brinovax-infra-hosting` (four in `index.html`, two in `case-study.html`). The repository is private, so visitors get a "not found" page. A recruiter clicking "View on GitHub" sees a dead link.

**Options**

1. Publish the code (after P2-1 and P2-2) and point the links at the public repository.
2. Keep it private and change the link text to something true, for example "Code available on request", linking to your contact section.

**Location:** to change visibility: repository Settings, General, Danger Zone. To change links: `customers\brandon_portfolio\site\index.html` and `case-study.html`.

**Verification:** open each link in a private browser window (not signed in to GitHub).

**Effort:** 15 minutes. **Cost:** none. **Risks:** see P2-1.

**Dependencies:** P2-1, P2-2. **Acceptance criteria:** no link on the portfolio leads to a "not found" page for a signed-out visitor.

---

## P2-4 Update the portfolio site, résumé and LinkedIn

- [ ] Done

**Why you:** it is your public description of your own work.

**Source text:** [docs/PORTFOLIO_CASE_STUDY.md](docs/PORTFOLIO_CASE_STUDY.md) has a long form, a LinkedIn form and résumé bullets. Read its "Accuracy notes" first: several statements only become true after P0-4, P0-5 and P0-6.

**Steps**

1. Update `case-study.html` with what is now live (security headers, error page, the pipeline, the tests).
2. When you change `style.css` or `main.js`, change the `?v=` value on their links in both HTML files.
3. Deploy to dev, check, promote to prod.
4. Update your résumé and LinkedIn from the bullets. Use only bullets you can explain in detail.

**Effort:** 1 to 2 hours. **Cost:** none.

**Risks:** claiming something that is not yet true. The case study lists wording to avoid.

**Dependencies:** P0-4, P0-5, P0-6; ideally P1-2 and P1-3 so you can say they were tested.

**Acceptance criteria:** every claim on the public page matches a row marked "Verified complete" in [docs/COMPLETION_REPORT.md](docs/COMPLETION_REPORT.md).

---

## P2-5 Study the implementation until you can explain it unaided

- [ ] Done

**Why you:** nobody else can do this part, and the definition of done includes it.

**Material:** [docs/INTERVIEW_PREPARATION.md](docs/INTERVIEW_PREPARATION.md): 20 topics, each with the files involved, questions at three levels, a troubleshooting scenario and an exercise.

**How:** one topic per session. Answer the questions aloud before reading the "strong answer" notes. Do the exercise. Then ask for a review session: single-part questions, one at a time, and you answer without looking.

Start with the areas an interviewer will probe first: GitHub OIDC and STS, Origin Access Control, Terraform state management, environment isolation.

**Effort:** about 10 to 15 hours across the 20 topics. **Cost:** none.

**Acceptance criteria:** you can answer the "Likely opening questions" at the end of the guide without notes, and results are logged in the Interview Review Log in [docs/PROGRESS.md](docs/PROGRESS.md). This closes MVP criterion 9.

---

# P3 — Optional future enhancements

## P3-1 Rehearse a recovery on dev

- [ ] Done

**Why you:** a restore changes live data. **Steps:** the two rehearsals in section 3 of [docs/DISASTER_RECOVERY.md](docs/DISASTER_RECOVERY.md) (restore a deleted file from its S3 version; roll back a release). **Effort:** 1 hour. **Cost:** none. **Risks:** dev only. **Dependencies:** P0-4. **Acceptance criteria:** both done, with the time each took recorded in [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md).

## P3-2 Choose and add uptime alerting

- [ ] Done

**Why you:** every option either costs money or uses your Actions minutes (rule 13). **Options and prices:** the table in section 2 of [docs/OPERATIONS_RUNBOOK.md](docs/OPERATIONS_RUNBOOK.md). The cheapest useful choice is a scheduled smoke test in GitHub Actions (no AWS cost); the next is one CloudWatch alarm on the production distribution's 5xx rate with an SNS email (about $0.10 a month). Also look at the four existing CloudWatch alarms in the account, which were not created here: CloudWatch, Alarms, All alarms. **Effort:** 1 hour. **Dependencies:** P0-6. **Acceptance criteria:** a deliberate failure (for example a wrong URL in a test run) produces a notification you receive.

## P3-3 Clean up resources this repository does not manage

- [ ] Done

**Why you:** only you know what the older resources are for; deleting is irreversible. **What was found:** the account holds buckets, CloudFront distributions, IAM roles, three hosted zones and unused certificates from earlier work. Each hosted zone costs $0.50 a month. **Steps:** list them, decide, delete what is dead.

```powershell
aws s3 ls
aws cloudfront list-distributions --query "DistributionList.Items[].[Id,Comment,Enabled,Aliases.Items[0]]" --output table
aws route53 list-hosted-zones --query "HostedZones[].[Name,Id,ResourceRecordSetCount]" --output table
aws acm list-certificates --region us-east-1 --query "CertificateSummaryList[].[DomainName,InUse]" --output table
```

Do not touch anything named `brinovax-brandon-portfolio-*`, the state bucket, or the zone for `brinovax.com`. **Effort:** 1 to 2 hours. **Cost:** saves a little. **Risks:** deleting something still in use, such as the contact form backend. **Acceptance criteria:** every remaining resource has a known purpose.

## P3-4 Review the contact form's API endpoint

- [ ] Done

**Why you:** it is outside this repository and was not audited. **What to check:** API Gateway throttling limits, input validation, where messages go, and whether a bot could run up cost or send spam through it. **Location:** AWS Console, API Gateway, the API behind the URL in the site's `main.js`. **Effort:** 1 hour. **Acceptance criteria:** throttling is set and you know what a flood of requests would cost.

## P3-5 Replace the long-lived admin key with temporary credentials

- [ ] Done

**Why you:** it changes how you sign in to AWS. **What:** set up IAM Identity Center (free) with a user and an administrator permission set, sign in with `aws configure sso`, then delete the IAM user's access keys. Alternatively keep the IAM user with no direct permissions and an MFA-required role to assume. **Effort:** 1 to 2 hours. **Cost:** none. **Risks:** lock-out if done carelessly; keep root MFA working first (P0-1). **Dependencies:** P0-1. **Acceptance criteria:** no long-lived AWS access keys exist in the account, and `terraform plan` works with the temporary credentials.

## P3-6 Protect the Terraform state further

- [ ] Done

**Why you:** it changes the state bucket (rules 2 and 4). **Options:** a bucket policy statement denying `s3:DeleteBucket` and `s3:DeleteObjectVersion` to everyone except a break-glass role; replication of the state bucket to a second region. Details and cost (cents) in section 4 of [docs/DISASTER_RECOVERY.md](docs/DISASTER_RECOVERY.md). Ask for the Terraform to be prepared. **Effort:** 1 hour. **Acceptance criteria:** a second copy of state exists, or deletion of state history is denied by policy.

---

## What is not on this list, and why

- Anything verified on 2026-12-06: private buckets, OAC, HTTPS, state encryption and versioning, role scoping in policy simulation. See [docs/TEST_RESULTS.md](docs/TEST_RESULTS.md).
- Writing code, tests, workflows or documentation. That is done. If a task above uncovers a defect, bring the output back.
