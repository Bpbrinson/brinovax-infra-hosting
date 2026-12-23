# Disaster Recovery

What can be lost, what protects it, and how to get it back.

**Honest status:** none of these procedures has been rehearsed. The protections (versioning, state backend, code in Git) have been verified to exist. The restores themselves have not been performed, because a restore changes live data. No recovery time or recovery point figures are claimed, since none has been measured. Rehearsing the two most likely cases on dev is worth an hour.

Every restore below changes live data or state. Each is the operator's decision.

## 1. What exists and what protects it

| Asset | Where it lives | Protection | Recovery window |
|---|---|---|---|
| Website source | Site repository on GitHub, plus local clones | Git history | Unlimited |
| Deployed website files | Site bucket per environment | S3 versioning; `prevent_destroy` in Terraform | 30 days of old versions once the lifecycle rule is applied. Until then, every version is kept. |
| Infrastructure definition | This repository | Git history | Unlimited |
| Terraform state | State bucket, one object per root | S3 versioning; HTTPS-only policy; `prevent_destroy` | 90 days, and always the 10 newest versions, once the lifecycle rule is applied |
| DNS records, certificates, distributions, roles | AWS | Defined in Terraform, so they can be recreated | Recreated from code |
| GitHub environment variables | GitHub | Reproducible from `terraform output` | Minutes |

What is **not** protected:

- **Everything is in one AWS account and the buckets are in one region (`us-east-1`).** There is no cross-region or cross-account copy of the site files or the state.
- **An administrator identity can delete anything**, including buckets with all their versions. Versioning does not protect against deleting the bucket's versions deliberately. The operator's IAM user has MFA enabled but still holds long-lived administrator access keys; see [SECURITY.md](SECURITY.md).
- **The contact form backend and other legacy resources** are outside this repository.

Because the website is fully reproducible from Git, the site buckets are a deployment target more than a source of truth. The state bucket is the asset that would hurt most to lose.

## 2. Scenarios

### A bad release is live

Use the rollback workflow in the site repository (see [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md)). It redeploys an earlier commit. This is the normal path and does not involve S3 versions.

### A file was overwritten or deleted in a site bucket

Preferred: redeploy from Git, which rewrites every file.

If Git is not an option, restore the earlier version in S3. Deleting a file in a versioned bucket only adds a delete marker; removing the marker brings the file back.

```powershell
$bucket = terraform -chdir=customers/brandon_portfolio/prod output -raw bucket_name

# See the history of one file
aws s3api list-object-versions --bucket $bucket --prefix index.html `
  --query "{Versions:Versions[].[VersionId,LastModified,IsLatest],DeleteMarkers:DeleteMarkers[].[VersionId,LastModified,IsLatest]}"

# Deleted file: remove the delete marker (changes live)
aws s3api delete-object --bucket $bucket --key index.html --version-id <delete-marker-version-id>

# Overwritten file: copy an older version on top (changes live)
aws s3api copy-object --bucket $bucket --key index.html `
  --copy-source "$bucket/index.html?versionId=<good-version-id>" `
  --cache-control "no-cache" --content-type "text/html" --metadata-directive REPLACE
```

Then invalidate the distribution so the edge stops serving the bad copy. Note that the deploy role cannot do this: it has no permission to read or delete specific versions. It needs operator credentials.

### A site bucket was emptied or deleted

Emptied: redeploy from Git. Deleted entirely: `terraform plan` will propose a new bucket. Because the name contains a random suffix held in state, Terraform recreates the same name if the `random_id` is still in state. Apply, update nothing in GitHub if the name is unchanged, and redeploy.

### A Terraform state file is corrupted or wrong

Symptoms: `terraform plan` suddenly wants to create resources that already exist, or fails to parse state.

1. Stop. Do not apply, and do not run anything else against that state.
2. List the versions of that state object:

   ```powershell
   aws s3api list-object-versions --bucket <state-bucket> `
     --prefix customers/brandon_portfolio/prod/terraform.tfstate `
     --query "Versions[].[VersionId,LastModified,Size,IsLatest]" --output table
   ```

3. Download the candidate version and inspect it locally. Do not commit it.

   ```powershell
   aws s3api get-object --bucket <state-bucket> --key customers/brandon_portfolio/prod/terraform.tfstate `
     --version-id <version-id> "$env:TEMP\candidate.tfstate"
   ```

4. Restore by copying the good version on top of the current one **(modifies state; explicit decision required)**:

   ```powershell
   aws s3api copy-object --bucket <state-bucket> `
     --key customers/brandon_portfolio/prod/terraform.tfstate `
     --copy-source "<state-bucket>/customers/brandon_portfolio/prod/terraform.tfstate?versionId=<version-id>"
   ```

5. Run `terraform plan`. It must show no changes, or only changes you understand. Delete the local copy.

A state file is only ever as new as its last apply. Restoring an old version after resources changed leaves state behind reality, and the plan will show the difference. Resolve it with `terraform import` or by re-applying, not by editing state by hand.

### The state bucket is lost

This is the worst case that does not involve the whole account. AWS resources keep running; Terraform no longer knows about them.

1. Recreate the bucket from [bootstrap/](../bootstrap) with local state, as it was first built (ADR-004, ADR-014). The bucket name comes from `bootstrap/terraform.tfvars`.
2. For each root, write `import` blocks (or run `terraform import`) for every resource, using the addresses in the code and the IDs from AWS. For one site environment that is about 16 resources.
3. Plan until each root shows no changes.

Expect this to take hours, and expect mistakes. It is the reason the state bucket has versioning, `prevent_destroy` and, once applied, a lifecycle rule that never drops below 10 versions. A second copy of the state in another region or account would remove this risk; it is not built.

### A distribution, certificate, role or DNS record was deleted

Run `terraform plan` in the affected root. It will propose recreating what is missing. Apply.

- A recreated distribution has a new ID and a new `*.cloudfront.net` name. The alias records update in the same apply. Update `CLOUDFRONT_DISTRIBUTION_ID` in the GitHub environment afterwards. Expect several minutes before it serves traffic.
- A recreated certificate must validate again through DNS before the distribution can use it.
- A recreated role keeps its name, so `AWS_ROLE_ARN` does not change.

### The hosted zone was deleted

Outside this repository: the zone is referenced by ID, not created here. Recreate the zone, update the name servers at the registrar to the new zone's set, put the new zone ID in the variable files, and apply. DNS changes take time to spread.

### S3 or CloudFront is unavailable in AWS

There is no second region to fail over to. CloudFront may continue to serve copies it already holds while the origin is unreachable, but that behaviour has not been tested here and should not be relied on. Wait for AWS to recover and do not change infrastructure in the meantime.

### GitHub is unavailable or a repository is lost

Local clones hold the full history. Deployments cannot run while GitHub is down; in an emergency the operator can run the same `aws s3 sync` and invalidation commands from [the deploy action](OPERATIONS_RUNBOOK.md) with their own credentials. If a repository is recreated, its numeric ID changes, so the OIDC subject in the variable files must be updated and applied before deployments work again.

### The AWS account is compromised

Follow AWS's guidance for a compromised account: secure root (password, MFA), delete unknown access keys and users, review CloudTrail, and contact AWS Support. Then verify every resource with the read-only check scripts and all three plans. Assume state may have been read.

## 3. Recommended rehearsals

Both on dev, both low risk:

1. **Restore a deleted file.** Delete `error.html` from the dev bucket with the CLI, confirm the site's missing-page response breaks, remove the delete marker, confirm it recovers.
2. **Roll back a release.** Run the rollback workflow against dev with the previous commit, and confirm `build-info.json` shows that commit.

Record the time each one took in [TEST_RESULTS.md](TEST_RESULTS.md). That turns this document from a plan into evidence.

## 4. Improvements not built

| Improvement | What it would protect against | Rough cost |
|---|---|---|
| Replicate the state bucket to a second region or account | Loss of the state bucket | Storage and request charges for a few megabytes: cents |
| MFA delete on the state bucket, or a bucket policy denying `s3:DeleteBucket` and `s3:DeleteObjectVersion` | An administrator mistake or a stolen key deleting state history | None; MFA delete needs root credentials to enable |
| Separate AWS accounts for prod and dev | One identity reaching everything | None for the accounts; operational overhead |
