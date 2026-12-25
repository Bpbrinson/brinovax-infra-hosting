# Site Onboarding Checklist

A tick-list for adding a website to this platform, for a new site or for one moving from other hosting. It is the short form. The commands and the reasons are in [CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md).

Steps marked **(live)** create or change real resources. Read the plan before each one.

**Status:** written 2026-12-24. Corrected after each of its two uses, both migrations: 2026-12-24 and 2026-12-25. Correct it after each use.

## 0. Is this platform the right fit?

- [ ] The site is static: HTML, CSS, JavaScript, images. No database, no server-side code, no CMS.
- [ ] Any form or other dynamic feature is a separate service, and someone owns it.
- [ ] You know every hostname the site must answer on. One is `domain_name`; any others, such as `www.example.com` next to `example.com`, go in `additional_domain_names`. All of them must be in the same hosted zone. Every hostname serves the same content; a redirect from one to the other is **not supported today**.
- [ ] The domain's DNS is, or can be, in a Route 53 hosted zone in this AWS account.
- [ ] The site has, or can have, `index.html` and `error.html` at its root. A single-page app has no `error.html`: set `error_document_path = "/index.html"` and `error_response_code = 200` in both `main.tf` files, and accept that a mistyped address then returns 200.
- [ ] If the site needs a build step (for example `npm run build`), you know the command, the output folder, and that the lock file is committed.
- [ ] You know every file the pages need at run time, and where they live. Read `index.html` to the end: a page may load a script the browser compiles (for example a `.jsx` file), and it is blank without it.

If any box cannot be ticked, stop and decide before building anything.

## 1. Agree the basics with the owner

- [ ] Site name for resources: lowercase letters, numbers, single hyphens, 40 characters or fewer.
- [ ] Production hostname. Development will be `dev.<hostname>`.
- [ ] Who owns the domain, and where it is registered.
- [ ] Who may approve a production release.
- [ ] What the owner pays for: the hosted zone, the domain renewal, and your time. No uptime or performance promise is made.
- [ ] Where the site's source lives, and who can push to it.
- [ ] Email on the domain. If the domain receives email, list its MX, SPF, DKIM, and DMARC records. They must survive every DNS change.

## 2. If the site is moving from other hosting

Skip this section for a brand-new site.

- [ ] List what serves the site today: bucket or server, CDN, certificate, DNS records, and the pipeline that deploys it.
- [ ] Find out what manages those resources. If another Terraform configuration or pipeline owns them, **stop it from running** before changing anything, so it cannot undo the migration or apply by itself.
- [ ] Compare the live site with the source repository, file by file. If they differ, find out which one is right before building from the repository.
- [ ] List everything else the old setup created that the site still depends on, such as a contact form's API. It must keep running after the site moves, and it must not be removed with the old hosting.
- [ ] Record every DNS record in the zone before touching it.
- [ ] Agree a cutover time and how much downtime is acceptable.
- [ ] Know the two conflicts a migration always hits:
  - A hostname can be an alias on only one CloudFront distribution. The old distribution must give the hostname up before the new one can take it.
  - The module will not overwrite an existing A or AAAA record. The old records must be deleted first.
- [ ] Decide the way back: what you would restore, and how, if the new site does not work. Write down the old distribution's ID, its certificate, and the old record's target.

## 3. Generate and review the configuration (no AWS access)

- [ ] Run `scripts/New-CustomerConfig.ps1` with the site name and hostname. It refuses to run if `customers/<site>` already exists, so run it before cloning the website repository into that folder.
- [ ] Pick a site name that cannot be confused with the old hosting's resource names. You will be reading both side by side during the cleanup.
- [ ] Copy `terraform.tfvars.example` to `terraform.tfvars` in `dev` and `prod`. Fill in everything except the OIDC subject. Then read both files again: `terraform validate` does not read them, so a placeholder left in one is only caught at plan time.
- [ ] Extra hostnames and single-page app settings from section 0 are in `main.tf`, in `dev` and in `prod`.
- [ ] Decide whether the two variable files are tracked. If so, add them to `.gitignore`'s allow list.
- [ ] Add both folders to the matrix in `terraform-ci.yml` and `terraform-plan.yml`.
- [ ] If the website repository will be cloned inside this repository's folder, add that folder to `.gitignore` first. A private site must never be committed here.
- [ ] `tests/run-offline.sh` passes.
- [ ] Open a pull request. Terraform CI passes. Merge.

## 4. DNS is ready

- [ ] The hosted zone exists in this account, and its ID is in both variable files.
- [ ] `nslookup -type=NS <domain>` returns the zone's own name servers.
- [ ] No existing record uses the development hostname.

## 5. Website repository

- [ ] The repository exists, with the site's files.
- [ ] Deployment tooling copied from the reference site repository, on a branch: the deploy, rollback, and isolation-test workflows, the deploy action, `scripts/build.sh`, `scripts/smoke-test.sh`, `.gitattributes`.
- [ ] Workflow name and concurrency group changed to this site's, in both the deploy and the rollback workflow.
- [ ] The build command points at the folder that holds the site, in both the deploy and the rollback workflow.
- [ ] `scripts/build.sh` copies exactly the files that belong on the site: check its list of file types and folders against section 0. Its link check passes locally.
- [ ] `scripts/smoke-test.sh` checks pages and files this site really has. For a single-page app it checks that a route opened directly returns 200, and has no 404 check.
- [ ] If the site has a build step, `scripts/build.sh` runs it and the workflows install the runtime it needs. The build passes locally.
- [ ] `error.html` exists and does not depend on any other file of the site.
- [ ] *(migration)* The old pipeline is replaced in the same pull request, never left beside the new one. Check what the old workflow's triggers would do when the pull request is opened and merged.
- [ ] GitHub environments exist and are named exactly `dev` and `prod`. The name is part of the OIDC subject.
- [ ] The OIDC subject format is confirmed with `gh api repos/<owner>/<repo>/actions/oidc/customization/sub`. If the answer has a `sub_claim_prefix`, the subject is that prefix followed by `:environment:dev`; it contains numeric ids. Otherwise it is `repo:<owner>/<repo>:environment:dev`, with the owner and repository spelled exactly as GitHub shows them, capitals included. Repositories in the same account can differ.
- [ ] Both subjects are in the variable files, through a pull request.
- [ ] **Do not merge the tooling branch yet.** The merge starts a deployment to dev, which needs section 6's apply and variables first.

## 6. Development environment

- [ ] `terraform plan` in `dev`: only additions. No change, no destroy. Read the plan itself, not only the count: a missing setting inside a resource, such as the error page mapping, does not change the count.
- [ ] *(migration)* The development hostname goes through the same cutover as production in section 7: the old pipeline stopped, the hostname released, the old records deleted.
- [ ] **(live)** `terraform apply` in `dev`.
- [ ] The four outputs are set as `dev` environment variables in the website repository.
- [ ] Merge the tooling branch from section 5. Build, deploy to dev, and smoke test pass.
- [ ] The development site is checked in a browser at desktop and phone widths, with any form's API blocked or left unsubmitted. For a migration, compare it with the live site.
- [ ] `tests/smoke-test.sh https://dev.<hostname>` passes from your own machine.
- [ ] The owner has looked at the development site and approved it.

## 7. Production environment

For a migration, do the cutover steps first, inside the agreed window.

- [ ] `terraform plan -out` in `prod`, before the window opens: only additions. Each extra hostname adds three resources. A saved plan stays valid through the cutover steps, because they do not touch this environment's state.
- [ ] *(migration)* The old pipeline can no longer run (section 5).
- [ ] *(migration)* **(live)** Every hostname and the certificate are removed from the old distribution. Wait until the distribution shows as deployed. The site is down from here, so do not start this step until the plan above is saved and reviewed.
- [ ] *(migration)* **(live)** The old A and AAAA records are deleted, for every hostname. Email and other records are untouched.
- [ ] **(live)** `terraform apply` of the saved plan in `prod`. Certificate validation and the distribution take several minutes. An error naming `CNAMEAlreadyExists` means the old distribution has not finished letting go: wait, plan, and apply again.
- [ ] The four outputs are set as `prod` environment variables.
- [ ] Run the deploy workflow by hand from `main`, once. Dev, then prod, then both smoke tests pass. The site is back from here.

## 8. Prove it

- [ ] `tests/smoke-test.sh https://<hostname>` passes. For a single-page app, run it with `SPA=1`. Check every extra hostname as well.
- [ ] The three test scripts are run from Git Bash. Another `bash` on Windows may not have `aws` and `terraform`, and every check then fails with an empty result.
- [ ] `tests/aws-readonly-checks.sh customers/<site>` reports zero failures.
- [ ] `tests/iam-isolation-checks.sh customers/<site>` reports zero failures.
- [ ] The isolation-test workflow in the website repository passes: the dev role is refused on the prod bucket and the prod distribution.
- [ ] The production site is checked in a browser, as in section 6.
- [ ] A request straight to each bucket's S3 address returns 403.
- [ ] Follow-up `terraform plan` in `dev` and `prod` reports no changes.
- [ ] *(migration)* Every DNS record recorded in section 2 that was meant to stay is still there. Send and receive a test email if the domain has mail.
- [ ] Rollback run once on development.

## 9. Close out

- [ ] Site added to the cost log in [COST_MANAGEMENT.md](COST_MANAGEMENT.md).
- [ ] Results recorded in [TEST_RESULTS.md](TEST_RESULTS.md).
- [ ] The owner knows how a change is published and who to contact.
- [ ] *(migration)* Anything from section 2 that the site still depends on has an owner and a home before the old hosting is removed.
- [ ] *(migration)* Old hosting removed only after the new site has run for an agreed period: old distribution, bucket, certificate, pipeline credentials, and state. Removing it is its own reviewed change.
- [ ] *(migration)* Any access keys the old pipeline used are deleted in IAM, not only removed from GitHub.
- [ ] This checklist and the onboarding document corrected with whatever turned out to be wrong.
