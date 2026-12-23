# Operations Runbook

Day-to-day procedures and what to do when something breaks. Written for the operator working from PowerShell on Windows.

Commands that only read are unmarked. Steps marked **(changes live)** alter AWS or a deployed site.

Resource names are read from Terraform so nothing here goes stale:

```powershell
terraform -chdir=customers/brandon_portfolio/prod output
```

## 1. Routine tasks

### Deploy the website

| Goal | How |
|---|---|
| Deploy to dev | Push or merge to `main` in the site repository. The workflow builds, deploys to dev and smoke tests. |
| Deploy to prod **(changes live)** | Site repository, Actions, "Deploy portfolio site", "Run workflow", branch `main`. It deploys dev again and, if the smoke test passes, promotes the same build to prod. |
| See what is deployed | Open `https://<site>/build-info.json`. It shows the commit and build time. |

When CSS or JavaScript changes, bump the `?v=` value on the asset links in the HTML so browsers fetch the new file.

### Roll back the website (changes live)

Site repository, Actions, "Roll back the site", "Run workflow". Choose the environment and enter the last good commit SHA or tag. It rebuilds that commit, deploys it and smoke tests. This workflow has not been run yet; test it on dev first (checklist P1-3).

If GitHub Actions is unavailable, restore from S3 versions instead: see [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md).

### Change infrastructure

1. Branch, edit, then run the offline checks:

   ```powershell
   & "C:\Program Files\Git\bin\bash.exe" tests/run-offline.sh
   ```

2. Open a pull request. `Terraform CI` must pass.
3. Plan dev and read every line:

   ```powershell
   terraform -chdir=customers/brandon_portfolio/dev plan
   ```

4. **Stop if the plan destroys or replaces anything you did not intend.** `-/+` or "must be replaced" on a bucket, distribution or certificate means downtime or data loss. Find out why before going further.
5. Apply dev **(changes live)**, check the site, then repeat for prod.

   ```powershell
   terraform -chdir=customers/brandon_portfolio/dev apply
   & "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://dev.portfolio.brinovax.com
   ```

Dev always goes first. Never apply prod with a change dev has not run.

### Check for drift

```powershell
terraform -chdir=bootstrap plan
terraform -chdir=customers/brandon_portfolio/dev plan
terraform -chdir=customers/brandon_portfolio/prod plan
```

"No changes" means AWS matches the code. Anything else is either an unapplied change or something edited outside Terraform. Once the plan role exists and the schedule is restored in the workflow, the weekly "Terraform plan and drift check" workflow does this automatically and fails when a plan is not empty.

### Verify security posture

```powershell
& "C:\Program Files\Git\bin\bash.exe" tests/aws-readonly-checks.sh customers/brandon_portfolio
& "C:\Program Files\Git\bin\bash.exe" tests/iam-isolation-checks.sh customers/brandon_portfolio
```

Run both after any change to a bucket policy, a distribution or a role.

### Things that need no action

- **Certificates** renew automatically while their DNS validation record exists. Do not delete the `_...acm-validations.aws` CNAME records.
- **Old object versions** expire through the bucket lifecycle rule once it is applied.

## 2. Monitoring

### What exists today

- **Deployment smoke test.** Every deployment checks the live site and fails the run if it is wrong. GitHub emails the failure.
- **AWS Budgets.** Two budgets with email alerts, set up by hand in the console and not managed by Terraform; see [COST_MANAGEMENT.md](COST_MANAGEMENT.md).
- **CloudFront default metrics** (requests, bytes, 4xx and 5xx rates) in the CloudFront console under Monitoring, at no charge.
- The account also has four CloudWatch alarms that were not created by this repository and were not inspected.

Nothing alerts you when the site is down between deployments. That is a gap.

### Options to close the gap

None of these is deployed. Each one is a cost or account-level decision (checklist P3-2). Prices are AWS list prices as understood in December 2026; confirm them before choosing.

| Option | What it catches | Approximate cost | Notes |
|---|---|---|---|
| Scheduled smoke test in GitHub Actions | Site down, wrong content, missing headers | No AWS cost. Uses Actions minutes: every 6 hours is roughly 120 minutes a month on a private repository | Simplest. Reuses `scripts/smoke-test.sh`. Detection delay equals the schedule. |
| CloudWatch alarm on CloudFront `5xxErrorRate`, with an SNS email | Origin failures, misconfiguration | About $0.10 per alarm per month; email through SNS is free at this volume | Metrics are in `us-east-1`. An alarm on a low-traffic site can be noisy. |
| Route 53 health check with an alarm | Site unreachable from outside | About $0.50 to $2.75 per month per check depending on options | Checks from several regions every 30 seconds. |
| CloudFront standard access logs to S3 | Evidence for investigations, traffic analysis | Storage only; small at this traffic | Needs a log bucket and a lifecycle rule. Currently an accepted gap (SECURITY.md). |
| AWS Cost Anomaly Detection | Unexpected spend | Free | Complements the budgets. |

## 3. Incident response

Start every incident the same way: find out what is actually being returned.

```powershell
curl.exe -sSI https://portfolio.brinovax.com/
```

Read three things: the status line, the `x-cache` header (hit, miss or error from CloudFront), and `server`.

### Site returns 403

| Likely cause | Check | Fix |
|---|---|---|
| The object is missing (before the error-page change is applied, a missing key returns 403) | `aws s3 ls s3://<bucket>/` | Redeploy or roll back |
| The bucket policy no longer names this distribution | `aws s3api get-bucket-policy --bucket <bucket>` and compare the ARN with `terraform output distribution_id` | `terraform plan` will show the drift; apply it |
| `index.html` missing from the bucket root | `aws s3 ls s3://<bucket>/index.html` | Redeploy |

### Site returns 5xx

`502`/`503`/`504` with `x-cache: Error from cloudfront` means CloudFront cannot get a good answer from S3. Check the [AWS Health Dashboard](https://health.aws.amazon.com/health/status) for S3 in `us-east-1` and CloudFront. Check that the distribution's origin still points at the bucket. Do not change infrastructure during an AWS-side outage.

### Site shows old content after a deployment

1. Check `https://<site>/build-info.json`. If it shows the new commit, the deployment worked and the browser has an old copy: hard refresh, and check the `?v=` value was bumped.
2. If it shows the old commit, look at the workflow run. The invalidation step waits for completion, so a finished run means the edge cache was cleared.
3. A manual invalidation **(changes live)**, harmless but rarely needed:

   ```powershell
   aws cloudfront create-invalidation --distribution-id <id> --paths "/*"
   ```

### Deployment fails at "Assume the ... deploy role"

`Not authorized to perform sts:AssumeRoleWithWebIdentity` means the token's `sub` does not equal the subject in the role's trust policy. Common causes: the job does not declare `environment:`, the environment name differs, or the repository was renamed or transferred (the immutable subject includes numeric IDs, which survive a rename but not a new repository). Compare:

```powershell
aws iam get-role --role-name brinovax-brandon-portfolio-dev-deploy --query "Role.AssumeRolePolicyDocument"
```

Fix the variable file and apply. Never loosen the condition to a wildcard to make it pass.

### Deployment fails with AccessDenied during upload or invalidation

The role is working but the bucket or distribution in the GitHub environment variables is not the one the role is scoped to. Check the four variables against `terraform output` for that environment.

### Deployment fails at the smoke test

The files were uploaded. Read which check failed. A failed "deployed commit" check usually means `WEBSITE_URL` points at the wrong site. If the site is genuinely broken in prod, roll back.

### Terraform says the state is locked

```text
Error: Error acquiring the state lock
```

Someone, or a workflow, is running Terraform against that state, or a run crashed. First rule out a live run: check your other terminals and the Actions tab. Only if you are certain nothing is running, and with a deliberate decision, release the lock using the ID from the error **(changes state lock)**:

```powershell
terraform -chdir=<directory> force-unlock <LOCK_ID>
```

Never use `-lock=false` to get past a lock.

### The plan wants to destroy or replace something

Stop. Do not apply. Typical causes: a resource was renamed in code without a `moved` block; a module call was renamed; an input that forces replacement changed (for example a bucket name, which comes from `customer_name`). Fix the code until the plan shows only what you intended.

### Certificate problem

`aws acm describe-certificate --certificate-arn <arn> --query "Certificate.[Status,NotAfter,RenewalSummary.RenewalStatus]"`. A renewal stuck in `PENDING_VALIDATION` means the validation CNAME is missing from DNS; `terraform plan` will offer to recreate it.

### Suspected credential exposure

1. In IAM, deactivate the exposed access key immediately, then delete it **(changes live)**.
2. There are no stored AWS credentials in GitHub to rotate. Review recent workflow runs and recent IAM activity (CloudTrail event history) for anything you did not start.
3. Run both read-only check scripts and all three plans to look for changes.

## 4. After an incident

Write down, in the pull request that fixes it: what happened, how it was noticed, what fixed it, and what would have caught it sooner. If a check could have caught it, add the check to a test script.
