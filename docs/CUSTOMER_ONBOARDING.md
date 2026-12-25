# Customer Onboarding and Offboarding

How to add a second website to the platform, and how to remove one.

**Honest status:** the generator in step 1 has been tested (it produces configurations that validate and pass their tests). Steps 3 onward were done by hand for the portfolio site, and repeated end to end for two sites that were moved here from older hosting, on 2026-12-24 and 2026-12-25. Those runs are recorded in [TEST_RESULTS.md](TEST_RESULTS.md), and their lessons are in the short tick-list, [SITE_ONBOARDING_CHECKLIST.md](SITE_ONBOARDING_CHECKLIST.md). Use the two documents together, and correct them after each onboarding.

Steps marked **(approval)** create or change live resources. They are for the operator to run, never for automation.

## What a customer gets

Per environment (dev and prod): one private bucket, one CloudFront distribution, one certificate, DNS records, and one deployment role. Names follow `brinovax-<customer>-<environment>-...`. State lives at `customers/<customer_dir>/<environment>/terraform.tfstate`.

Before starting, you need:

- a customer name: lowercase letters, numbers and single hyphens, 40 characters or fewer;
- the hostname for production (dev becomes `dev.<hostname>`);
- a decision on DNS (step 3);
- a GitHub repository for the customer's website.

## Onboarding

### Step 1. Generate the configuration

```powershell
.\scripts\New-CustomerConfig.ps1 -CustomerName acme-bakery -Domain www.acmebakery.com
```

This writes `customers\acme_bakery\dev` and `customers\acme_bakery\prod` from [templates/customer-environment](../templates/customer-environment). It only writes local files. It refuses to overwrite an existing customer and rejects invalid names.

### Step 2. Fill in the variables and register the folders

1. In each new folder, copy `terraform.tfvars.example` to `terraform.tfvars`. Leave `github_oidc_subject` for step 5.
2. `*.tfvars` files are ignored by Git except those listed in [.gitignore](../.gitignore). Decide whether this customer's files are tracked. They hold identifiers, not secrets. If you track them, add two allow lines to `.gitignore`.
3. Add both folders to the `directory` matrix in [terraform-ci.yml](../.github/workflows/terraform-ci.yml) and [terraform-plan.yml](../.github/workflows/terraform-plan.yml).
4. Check the result offline:

```powershell
& "C:\Program Files\Git\bin\bash.exe" tests/run-offline.sh
```

### Step 3. Decide how DNS will work

The CloudFront module creates the certificate validation record and the alias records in a **Route 53 hosted zone in this AWS account**. That gives three cases:

| Case | What to do | Cost |
|---|---|---|
| The hostname is under a zone you already host (for example `acme.brinovax.com`) | Use that zone's ID as `zone_id` | None extra |
| The customer owns the domain and will delegate it | Create a hosted zone for the domain **(approval)**, give the customer its four name servers, and wait for them to change the name servers at their registrar. Then use the new zone's ID. | $0.50 a month per zone |
| The customer keeps DNS at another provider | **Not supported by the module today.** It would need a variant that requests the certificate and outputs the validation record for the customer to create by hand, then waits. Also, a bare domain (`example.com`) cannot be a CNAME at many providers. | n/a |

Do not start step 6 until the zone is authoritative. Certificate validation waits on DNS, and `terraform apply` will sit there until it times out.

```powershell
# Confirms the public name servers match the hosted zone
nslookup -type=NS acmebakery.com
```

### Step 4. Prepare the website repository

1. Create the repository (private or public is the customer's choice).
2. Copy the deployment tooling from the portfolio site repository: `.github/workflows/deploy.yml`, `.github/workflows/rollback.yml`, `.github/actions/deploy/`, `scripts/build.sh`, `scripts/smoke-test.sh`, `.gitattributes`. Change the workflow name and the concurrency group name.
3. The site must contain `index.html` and `error.html` at its root.
4. Create two GitHub environments named `dev` and `prod` (repository Settings, Environments). On a public repository or a paid plan, add required reviewers and restrict `prod` to the `main` branch. On a free private repository those options do not exist; see "Open risks" in [SECURITY.md](SECURITY.md).

### Step 5. Find the exact OIDC subject

The deploy role trusts one exact `sub` claim. Do not guess it. GitHub's format depends on repository settings; this account's repositories use a form with numeric IDs.

The default form is `repo:<owner>/<repo>:environment:<name>`. To see what GitHub really sends, run this once as a temporary manual workflow in the customer repository, then delete it. The `sub` value is an identifier, not a secret.

```yaml
name: Show OIDC subject
on: workflow_dispatch
permissions:
  id-token: write
jobs:
  show:
    runs-on: ubuntu-latest
    environment: dev
    steps:
      - run: |
          curl -sS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
            "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=sts.amazonaws.com" \
            | jq -r '.value | split(".")[1] | gsub("-";"+") | gsub("_";"/") | @base64d | fromjson | .sub'
```

This snippet was not run as part of this work. If it fails on padding, print the token's middle section and decode it locally.

Put the value in `dev/terraform.tfvars`, and the same value ending in `:environment:prod` in `prod/terraform.tfvars`. Terraform rejects a subject that does not end with the folder's own environment.

### Step 6. Create the dev environment (approval)

```powershell
cd customers\acme_bakery\dev
terraform init
terraform plan
```

Read the plan. For a new environment it should only add resources: no change, no destroy. Then, with approval:

```powershell
terraform apply
```

Expect several minutes: certificate validation, then the distribution deploying to the edge.

### Step 7. Connect the repository to the environment

The four outputs map to four GitHub environment variables. They are variables, not secrets.

```powershell
$repo = "<owner>/<customer-site-repo>"
gh variable set S3_BUCKET                  --env dev --repo $repo --body (terraform output -raw bucket_name)
gh variable set CLOUDFRONT_DISTRIBUTION_ID --env dev --repo $repo --body (terraform output -raw distribution_id)
gh variable set WEBSITE_URL                --env dev --repo $repo --body (terraform output -raw site_url)
gh variable set AWS_ROLE_ARN               --env dev --repo $repo --body (terraform output -raw role_arn)
```

A wrong `WEBSITE_URL` makes the smoke test fail after an otherwise good deployment. Check it.

### Step 8. Deploy to dev and verify

Push to `main` in the customer repository. The workflow builds, deploys to dev and smoke tests. Then, from this repository:

```powershell
& "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://dev.www.acmebakery.com
```

### Step 9. Repeat for production (approval)

Run steps 6 and 7 in `customers\acme_bakery\prod` with `--env prod`. Then start the deploy workflow by hand from `main` ("Run workflow"). It deploys dev again, then promotes the same build to prod.

### Step 10. Prove the environment is isolated

```powershell
& "C:\Program Files\Git\bin\bash.exe" tests/aws-readonly-checks.sh customers/acme_bakery
& "C:\Program Files\Git\bin\bash.exe" tests/iam-isolation-checks.sh customers/acme_bakery
```

Both must report zero failures. The isolation script checks dev against prod for one customer. It does not yet check one customer against another; the policies make that true by construction (each role names only its own ARNs), but there is no automated cross-customer check.

### Step 11. Record it

Add the customer to the cost log in [COST_MANAGEMENT.md](COST_MANAGEMENT.md), and commit the configuration.

## What is not automated

- Creating the hosted zone, the repository, the GitHub environments and their variables.
- Any DNS at an external provider.
- Running `terraform apply`. This is deliberate (ADR-018).

## Offboarding

**This procedure has never been performed.** It destroys data and is entirely **(approval)**. Read it through before starting.

1. **Confirm in writing** with the customer, including the date and whether they want their files.
2. **Export the site** if they want it:

   ```powershell
   aws s3 sync "s3://$(terraform -chdir=customers/acme_bakery/prod output -raw bucket_name)" .\acme-export
   ```

3. **Stop deployments.** Delete the `dev` and `prod` environments in the customer's repository, or archive the repository.
4. **Move DNS first** if the customer is going to another host. Once the distribution is gone, the hostname stops answering.
5. **Destroy dev, then prod.** The bucket has `prevent_destroy`, on purpose, so `terraform destroy` will refuse. The lifecycle setting cannot be switched off per customer because it lives in the shared module. The route that leaves the module untouched is:
   1. Empty the bucket, including every old version and delete marker (S3 console, "Empty", is the simplest way).
   2. Remove the bucket from state so Terraform stops managing it: `terraform state rm module.site.module.website_storage.aws_s3_bucket.customer_bucket`. This edits state and needs explicit approval.
   3. `terraform destroy` for everything else. Read the plan: it must list only this customer's resources.
   4. Delete the now-empty bucket: `aws s3api delete-bucket --bucket <name>`.
6. **Delete the hosted zone** if it was created for this customer, after its records are gone. It is billed monthly until deleted.
7. **Remove the configuration**: delete `customers/<customer_dir>`, remove the folders from both workflow matrices and from `.gitignore`.
8. **Leave the state objects** in the state bucket. They expire with the bucket's lifecycle rule and are a record of what existed.
9. **Verify**: the hostname no longer resolves to CloudFront, the role is gone (`aws iam get-role` returns `NoSuchEntity`), and no bucket with the customer's prefix remains.
