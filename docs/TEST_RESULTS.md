# Test Results

Run date: 2026-12-06, on the `feat/platform-hardening` branch, Terraform 1.15.4, Windows 11 with Git Bash.

**First GitHub run (2026-12-06):** the branch was pushed and pull request #1 opened. The "Terraform CI" workflow ran for the first time and all 12 jobs passed: Format, TFLint, Security scan (Trivy), and Validate and test for nine directories. No other workflow in either repository has run yet.

Nothing here is claimed without output to back it. Anything not run is listed in section 5 as not run.

## Summary

| Group | Checks | Passed | Failed | Notes |
|---|---|---|---|---|
| Offline (no AWS) | 17 steps containing 36 Terraform test runs | 17 | 0 | |
| Static analysis | TFLint, Trivy | 2 | 0 | Trivy passes with three accepted findings |
| Terraform plan (read-only) | bootstrap, dev, prod | 3 | 0 | No resource destroyed or replaced |
| Live read-only AWS checks | 35 | 35 | 0 | |
| IAM isolation (policy simulation) | 52 | 52 | 0 | Simulation, not a live attempt |
| Smoke test, prod | 9 | 7 | 2 | Both failures are expected until `terraform apply` |
| Smoke test, dev | 9 | 7 | 2 | Same two |
| Customer generator | 5 | 5 | 0 | |
| Site build script | 4 | 4 | 0 | |
| GitHub Actions workflows | 5 workflows, 1 composite action | n/a | n/a | Parsed as YAML only. **Never run.** |

## How to run the tests

The scripts are Bash. On Windows, run them through Git Bash from PowerShell, from the repository root:

```powershell
# Everything that needs no AWS access (about one minute)
& "C:\Program Files\Git\bin\bash.exe" tests/run-offline.sh

# Smoke test a deployed site (needs only curl)
& "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://portfolio.brinovax.com
& "C:\Program Files\Git\bin\bash.exe" tests/smoke-test.sh https://dev.portfolio.brinovax.com

# Read-only checks of the live resources (needs AWS credentials and `terraform init` in dev and prod)
& "C:\Program Files\Git\bin\bash.exe" tests/aws-readonly-checks.sh customers/brandon_portfolio
& "C:\Program Files\Git\bin\bash.exe" tests/iam-isolation-checks.sh customers/brandon_portfolio
```

Every script prints `PASS` or `FAIL` per check, a total, and exits non-zero if anything failed. The two AWS scripts make only `Get`, `List`, `Describe` and `Simulate` calls.

Linting and scanning, if the tools are installed:

```powershell
tflint --init
tflint --recursive --config "$PWD\.tflint.hcl"
trivy config --exit-code 1 --severity MEDIUM,HIGH,CRITICAL .
```

## 1. Offline tests

`tests/run-offline.sh`: 17 passed, 0 failed.

| Test | Expected | Actual | Status |
|---|---|---|---|
| `terraform fmt -check -recursive` | No files need formatting | None | Pass |
| `terraform validate` in bootstrap, platform/ci-roles, dev, prod and 5 modules | Valid | Valid in all 9 | Pass |
| `terraform test`, [modules/s3-static-site](../modules/s3-static-site/tests/s3_static_site.tftest.hcl) | 7 runs pass | 7 passed | Pass |
| `terraform test`, [modules/cloudfront](../modules/cloudfront/tests/cloudfront.tftest.hcl) | 10 runs pass | 10 passed | Pass |
| `terraform test`, [modules/github-deploy-role](../modules/github-deploy-role/tests/github_deploy_role.tftest.hcl) | 7 runs pass | 7 passed | Pass |
| `terraform test`, [modules/github-terraform-plan-role](../modules/github-terraform-plan-role/tests/plan_role.tftest.hcl) | 2 runs pass | 2 passed | Pass |
| `terraform test`, [modules/static-site-hosting](../modules/static-site-hosting/tests/static_site_hosting.tftest.hcl) | 4 runs pass | 4 passed | Pass |
| `terraform test`, [dev](../customers/brandon_portfolio/dev/tests/environment_guard.tftest.hcl) and [prod](../customers/brandon_portfolio/prod/tests/environment_guard.tftest.hcl) roots | 3 runs each pass | 3 + 3 passed | Pass |

What the Terraform tests assert:

- **Bucket module:** all four public access settings are true; versioning, encryption and ownership controls are set; the policy always contains the HTTPS-only deny; the CloudFront allow statement appears only when a distribution ARN is given and is conditioned on that ARN; invalid names and ARNs are rejected.
- **CloudFront module:** HTTPS redirect; `GET` and `HEAD` only; origin requests are always signed; 403 and 404 map to the error page with status 404, and that mapping can be turned off; a custom domain produces a certificate, validation records and alias records, and no custom domain produces none; invalid price class and domain are rejected.
- **Deploy role module:** the trust policy has one statement with `StringEquals` on audience and subject; the permissions name only the given bucket and distribution; no statement has a wildcard resource; delete permission appears only when enabled.
- **Plan role module:** the policy contains no write action except put and delete on `*.tflock`; a wildcard subject is rejected.
- **Wrapper and roots:** names and outputs follow the platform convention; a branch-based subject is rejected; a dev environment rejects `environment = "prod"` and a prod OIDC subject, and the reverse.

These tests check the configuration Terraform would send. They use an offline or mocked provider and do not prove how AWS behaves.

## 2. Static analysis

| Tool | Expected | Actual | Status |
|---|---|---|---|
| TFLint 0.66.0 with AWS ruleset 0.50.0, recursive | No findings | Exit 0, no findings | Pass |
| Trivy 0.77.0 `config`, severity MEDIUM and above | No findings beyond accepted ones | Without the ignore file: AWS-0010 (2), AWS-0011 (2), AWS-0132 (3). With [.trivyignore](../.trivyignore): exit 0 | Pass, with accepted findings documented in [SECURITY.md](SECURITY.md) |

## 3. Terraform plans (read-only)

Run with `terraform plan`, state locking on, nothing saved to a plan file. No apply was run.

| Root | Before the changes | After the changes | Destroy / replace |
|---|---|---|---|
| `bootstrap` | No changes | 2 to add, 0 to change, 0 to destroy | None |
| `customers/brandon_portfolio/dev` | No changes | 2 to add, 1 to change, 0 to destroy; 14 resources "has moved" | None |
| `customers/brandon_portfolio/prod` | No changes | 2 to add, 1 to change, 0 to destroy; 14 resources "has moved" | None |

What the pending changes are:

- **Add (each site):** bucket lifecycle configuration; bucket ownership controls.
- **Change (each site):** the CloudFront distribution, in place: HTTP/3 enabled, security headers policy attached, two custom error responses.
- **Add (bootstrap):** state bucket lifecycle configuration; ownership controls.
- **Moved:** every existing resource changes address from `module.website_storage`, `module.website_cdn`, `module.github_deploy` to `module.site.module.*`. A move changes state only. Nothing in AWS is touched.

Outstanding: these plans are from 2026-12-06. Plan again immediately before applying and confirm the numbers match.

## 4. Live checks

### Read-only AWS checks: 35 passed, 0 failed

`tests/aws-readonly-checks.sh customers/brandon_portfolio`. For dev and prod (14 checks each) and the state bucket (7 checks):

| Area | Expected | Actual |
|---|---|---|
| Bucket | Four public access settings on; versioning on; AES256; policy not public; HTTPS-only deny present | As expected |
| Bucket policy scope | Names its own distribution and not the other environment's | As expected |
| Direct S3 access | Anonymous HTTPS and HTTP requests refused | 403 for both |
| Distribution | HTTP redirected; minimum TLS `TLSv1.2_2021`; OAC signing always, SigV4; origin is its own bucket | As expected |
| State | Each environment's state object exists under its own key; state bucket private, versioned, encrypted, HTTPS-only | As expected |

### IAM isolation: 52 passed, 0 failed

`tests/iam-isolation-checks.sh customers/brandon_portfolio`. Detail and limits are in [SECURITY.md](SECURITY.md) section 4.

| Check | Expected | Actual |
|---|---|---|
| Each role, its own bucket and distribution | `allowed` for its six actions | allowed |
| Each role, the other environment's bucket and distribution | `implicitDeny` | implicitDeny |
| Each role, the Terraform state bucket | `implicitDeny` for read, write and list | implicitDeny |
| Each role, `s3:PutBucketPolicy`, `iam:CreateRole`, `route53:ChangeResourceRecordSets` | `implicitDeny` | implicitDeny |
| Each trust policy | One subject, own environment, `StringEquals`, audience pinned | As expected |

### Smoke tests: 7 passed, 2 failed (each environment)

`tests/smoke-test.sh` against `https://portfolio.brinovax.com` and `https://dev.portfolio.brinovax.com`.

| Check | Expected | Actual | Status |
|---|---|---|---|
| Home page | 200 over HTTPS with a valid certificate | 200 | Pass |
| Home page content | Contains the expected text | Yes | Pass |
| Content type | HTML | Yes | Pass |
| Plain HTTP | Redirects to HTTPS | Redirects | Pass |
| Delivery | Response comes through CloudFront | Yes | Pass |
| Missing page | 404 | **403** | **Fail, expected.** The custom error responses are in code but not applied. |
| HSTS header | Present | **Absent** | **Fail, expected.** The response headers policy is in code but not applied. |
| `style.css`, `main.js` | Load | 200 | Pass |

Outstanding: rerun both after `terraform apply`. Both should then report 9 passed.

## 5. Other tests

| Test | Expected | Actual | Status |
|---|---|---|---|
| Generator creates a new customer (`zz-generator-test`) | Two environment folders that validate and pass their tests | Created; validate passed; 3/3 tests passed in each | Pass. Test customer deleted afterwards. |
| Generator refuses a duplicate customer | Error, nothing changed | Error | Pass |
| Generator refuses invalid names | Error | Error | Pass |
| Site `scripts/build.sh` with a broken link | Fails and names the file | Failed on the missing `resume.pdf` | Pass. This was a real defect in the site. `resume.pdf` was added later on 2026-12-06 and the build now exits 0. |
| Site `scripts/build.sh` with the link satisfied | Builds, writes `build-info.json` | Built | Pass (placeholder file used only in a scratch copy) |
| Site `scripts/build.sh` with `LINK_CHECK=warn` (rollback mode) and a broken link | Warns and still builds | Warned, exit 0 | Pass |
| Site `scripts/smoke-test.sh` against prod | Passes | Passed | Pass |

## 6. Results after deployment (2026-12-08 to 2026-12-22)

The sections above record the state before anything was applied. These were run afterwards. The site repository is private, so its run links open only for the maintainer.

| Test | Date | Result |
|---|---|---|
| Terraform apply, bootstrap, dev, prod (by the maintainer) | 2026-12-06 to 2026-12-08 | Applied. Follow-up plans for dev and prod report `No changes.` |
| `tests/smoke-test.sh`, dev and prod | 2026-12-08, repeated 2026-12-22 | 9 passed, 0 failed on each (the 404 page and HSTS header checks now pass) |
| `tests/aws-readonly-checks.sh` | 2026-12-08 | 35 passed, 0 failed |
| `tests/iam-isolation-checks.sh` | 2026-12-08 | 52 passed, 0 failed |
| New deploy pipeline, push to `main` (dev only) | 2026-12-08 and 2026-12-22 | Build, deploy to dev and smoke test (7 checks) succeeded; promote job skipped as designed |
| New deploy pipeline, manual run (dev, then promote to prod) | 2026-12-08 | All three jobs succeeded; prod served the promoted commit |
| Rollback workflow, first attempt with a short SHA | 2026-12-08 | **Failed** at checkout: `actions/checkout` accepts only a full SHA, branch or tag. Fixed in the workflow (it now resolves short SHAs and tags itself). |
| Rollback workflow, dev back to the previous release | 2026-12-22 | Passed in 49 seconds, start to finish. Smoke test confirmed dev served the older commit. [Run](https://github.com/Bpbrinson/brinovax-portfolio-site/actions/runs/50951550342) |
| Rollback workflow, dev forward to the current release | 2026-12-22 | Passed in 49 seconds. [Run](https://github.com/Bpbrinson/brinovax-portfolio-site/actions/runs/50952248493) |
| Live isolation test (dev role, real credentials, against prod) | 2026-12-22 | Passed: `PASS: write to prod refused with AccessDenied` and `PASS: invalidation of prod refused with AccessDenied`. No `isolation-test.txt` in the prod bucket afterwards. [Run](https://github.com/Bpbrinson/brinovax-portfolio-site/actions/runs/50952350707) |
| State-lock contention, dev | 2026-12-22 | Passed, as reported by the maintainer: with `terraform apply` held at its prompt, a second `terraform plan` was refused with a state lock error. Output not captured. A temporary tag used to create a pending change was applied and then removed; follow-up plan reports `No changes.` |
| `moved` blocks removed | 2026-12-21 | Dev and prod plans report `No changes.`; offline suite 17 of 17 |
| Terraform CI on GitHub | 2026-12-06 onward | Passed on pull requests #1 and #3 and on `main` |

### Second site onboarded by migration (2026-12-24)

A second site, `kyzzlekickz.com`, was moved onto the platform from older hosting in the same AWS account. It belongs to another owner and is managed by the maintainer. The move followed [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md) and [SITE_ONBOARDING_CHECKLIST.md](SITE_ONBOARDING_CHECKLIST.md). The site was briefly unavailable during the cutover, as planned. Its repository is private, so the run links open only for the maintainer.

| Test | Result |
|---|---|
| Generator output, offline suite | 21 passed, 0 failed |
| Terraform CI with the two new folders | Passed (14 jobs) |
| Terraform apply, dev and prod (by the maintainer) | 17 resources added in each, none changed or destroyed. Follow-up plans report `No changes.` |
| Deploy pipeline, push to `main` (dev only) | Build, deploy and smoke test succeeded; promote job skipped as designed. [Run](https://github.com/Bpbrinson/Kyzzle-Kickz-Site/actions/runs/51597161821) |
| Deploy pipeline, manual run (dev, then promote to prod) | All three jobs succeeded; dev and prod served the same commit. [Run](https://github.com/Bpbrinson/Kyzzle-Kickz-Site/actions/runs/51602455337) |
| Deployed files compared with the repository | `index.html`, `index.jsx` and `error.html` byte-identical on prod |
| `tests/smoke-test.sh`, prod | 7 passed, 0 failed |
| `tests/aws-readonly-checks.sh` | 35 passed, 0 failed |
| `tests/iam-isolation-checks.sh` | 52 passed, 0 failed |
| Live isolation test (dev role against prod) | Passed; no `isolation-test.txt` on prod afterwards. [Run](https://github.com/Bpbrinson/Kyzzle-Kickz-Site/actions/runs/51603496230) |
| Browser check at four widths, dev and prod | No script errors and no sideways scroll; same layout as before the move |
| Rollback workflow, dev back to the previous commit, then forward again | Both runs passed in about 45 seconds each. Each run's smoke test confirmed dev served the requested commit, and dev ended on the current one. Prod was not touched. [Back](https://github.com/Bpbrinson/Kyzzle-Kickz-Site/actions/runs/51647004742), [forward](https://github.com/Bpbrinson/Kyzzle-Kickz-Site/actions/runs/51648162952) |

What this run changed in the tooling: the site's build script also copies a `.jsx` file and an `images/` folder, and its link check now handles file names that contain spaces. These changes live in that site's repository only.

Not tested for this site: a rollback of prod, and delivery of its contact form, which is a separate service that was not moved. The older hosting has not been removed yet.

### Third site onboarded by migration (2026-12-25)

A third site, `brinovax.com`, was moved onto the platform from older hosting in the same AWS account. It is the maintainer's own business site. Unlike the first two, it is a single-page app built with Vite, and it is served on two hostnames, `brinovax.com` and `www.brinovax.com`. The site was unavailable during the cutover, as planned; the downtime was longer than it needed to be because the old hostnames were released before the new configuration was ready.

| Test | Result |
|---|---|
| Module change for extra hostnames and a configurable error status | `modules/cloudfront` tests went from 10 to 16 runs, all passing. `terraform plan` in the four existing site folders reported `No changes.` before the change was merged |
| Offline suite, `tests/run-offline.sh` | 25 of 25 steps, 54 Terraform test runs |
| Terraform apply, dev and prod (by the maintainer) | 17 resources added in dev and 20 in prod, none changed or destroyed. Prod has three more because of the second hostname: one certificate validation record and two alias records. Follow-up plans report `No changes.` |
| Deploy pipeline, push to `main` (dev only) | Build (lint, type check, 14 unit tests, Vite build), deploy and smoke test succeeded; promote job skipped as designed. [Run](https://github.com/Bpbrinson/brinovax-public-website/actions/runs/51815892099) |
| Deploy pipeline, manual run (dev, then promote to prod) | All three jobs succeeded; dev and prod served the same commit. [Run](https://github.com/Bpbrinson/brinovax-public-website/actions/runs/51820671819) |
| Deployed files compared with a local build of `main` | Script, stylesheet and image byte-identical on prod |
| Both hostnames and dev, six routes each opened directly | 200 on all; HTTP redirects to HTTPS; HSTS present |
| `tests/smoke-test.sh`, prod | 8 passed, 1 failed. The failure is the missing-page check, which expects 404; a single-page app answers 200 by design. The script now has an `SPA=1` option for this |
| `tests/aws-readonly-checks.sh` | 35 passed, 0 failed |
| `tests/iam-isolation-checks.sh` | 52 passed, 0 failed |
| Live isolation test (dev role against prod) | Passed; no `isolation-test.txt` in the prod bucket afterwards. [Run](https://github.com/Bpbrinson/brinovax-public-website/actions/runs/51827273420) |
| Browser check at desktop and phone widths, both hostnames and dev | No script errors, no failed requests and no sideways scroll. `/pricing` opened directly shows the pricing page |
| Mail and other DNS records in the shared zone | All still present after the cutover |
| Rollback workflow, dev back to the previous commit, then forward again | Both runs passed in about one minute each, and dev ended on the current commit. Prod was not touched. [Back](https://github.com/Bpbrinson/brinovax-public-website/actions/runs/51829595659), [forward](https://github.com/Bpbrinson/brinovax-public-website/actions/runs/51829806899) |

What this run changed in the tooling: the CloudFront and wrapper modules gained `additional_domain_names` and `error_response_code`; the site's build script runs `npm ci`, lint, the type check, the unit tests and the Vite build; its smoke test checks that routes opened directly return 200 and has no 404 check.

Not tested for this site: a rollback of prod, sending or receiving a test email after the cutover, and delivery of its contact form, which is a separate service that was not moved. The older hosting has not been removed yet. With a 200 answer for every path, a mistyped address is not reported as missing to search engines or monitors; that is the trade-off of this setting.

Still not tested after this: a rollback of **prod** (only dev was rolled back), any restore from the disaster recovery document, receipt of a budget alert email, and the plan role and drift workflow (the role has not been created).

## 7. Not tested before deployment

This table is the record as of 2026-12-06, before deployment. Section 6 lists what has been run since, and what is still untested. The task numbers in the last column refer to a working checklist that is no longer kept in this repository.

| Item | Why it was not run | Where it is tracked |
|---|---|---|
| All five GitHub Actions workflows (Terraform CI, plan and drift, deploy, rollback, isolation test) | Running them needs a push to GitHub, which needs your approval. They were only parsed as YAML. `actionlint` and `shellcheck` were not available locally. | Checklist P0-5, P0-6 |
| The changes in section 3, applied | `terraform apply` needs your approval | P0-4 |
| Live negative isolation test (dev role attempting a prod write) | Needs a workflow run and an attempted production write. The workflow is written. | P1-2 |
| Rollback workflow | Needs a workflow run | P1-3 |
| Read-only plan role and the plan / drift workflow | The role does not exist yet. Its permissions have never been used for a real plan and may need additions. | P1-6 |
| State lock with two concurrent runs | Needs an apply held at its prompt | P1-4 |
| Restoring an object or state file from an S3 version | A restore changes live data | [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md) |
| Budget alert delivery | Needs your mailbox | P1-5 |
| A second real customer end to end | Would create paid resources and DNS records. Two more sites were onboarded on 2026-12-24 and 2026-12-25; see section 6. | [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md) |
