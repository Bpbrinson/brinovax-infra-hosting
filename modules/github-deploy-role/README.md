# github-deploy-role

An IAM role that one GitHub Actions context can assume through OIDC to deploy one website environment. No access keys are involved.

Most callers should use [static-site-hosting](../static-site-hosting/README.md).

## What it creates

| Resource | Purpose |
|---|---|
| `aws_iam_role.deploy` | The role, with a trust policy that answers "who may assume this" |
| `aws_iam_role_policy.deploy` | An inline policy that answers "what may it do once assumed" |

### Trust policy

One statement. `sts:AssumeRoleWithWebIdentity` is allowed for the GitHub OIDC provider only when both of these match exactly (`StringEquals`):

- `token.actions.githubusercontent.com:aud` = `sts.amazonaws.com`
- `token.actions.githubusercontent.com:sub` = `var.github_subject`

### Permissions policy

| Statement | Actions | Resource |
|---|---|---|
| `ListOnlyDeploymentBucket` | `s3:ListBucket` | the bucket |
| `ReadAndUploadWebsiteObjects` | `s3:GetObject`, `s3:PutObject` | objects in the bucket |
| `OptionalDeleteWebsiteObjects` | `s3:DeleteObject` | objects in the bucket, only when `allow_delete_objects` is true |
| `InvalidateOnlyDeploymentDistribution` | `cloudfront:CreateInvalidation`, `cloudfront:GetInvalidation` | the distribution |

There is no wildcard resource anywhere in the policy.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `role_name` | string | required | Unique role name for this customer and environment |
| `oidc_provider_arn` | string | required | ARN of the GitHub OIDC provider that already exists in the account |
| `github_subject` | string | required | The exact `sub` claim of the authorised job. No wildcards |
| `bucket_arn` | string | required | ARN of the website bucket |
| `cloudfront_distribution_arn` | string | required | ARN of the environment's distribution |
| `allow_delete_objects` | bool | `false` | Needed for `aws s3 sync --delete` |
| `tags` | map(string) | `{}` | Tags for the role |

## Outputs

| Name | Description |
|---|---|
| `role_arn` | Value for `role-to-assume` in `aws-actions/configure-aws-credentials` |
| `role_name` | Name of the role |

## Things to know

- **The subject is the security boundary.** GitHub builds the `sub` claim from the repository and, when the job declares an environment, the environment name. Print the real value from a workflow run before writing it into a variable file. This account uses the immutable form, which includes numeric IDs: `repo:<owner>@<owner-id>/<repo>@<repo-id>:environment:<name>`.
- **An environment-based subject carries no branch.** Any branch's workflow that declares the environment gets this subject. Restricting which branches may use an environment is a GitHub setting (deployment branch policy), which needs a public repository or a paid plan. See "Open risks" in [docs/SECURITY.md](../../docs/SECURITY.md).
- **The OIDC provider is not created here.** There is one per AWS account. It was created outside this repository.
- **`GetInvalidation` is there for a reason.** The deployment waits for the invalidation to finish before running its smoke test, and waiting polls that API.

## Tests

```powershell
terraform -chdir=modules/github-deploy-role init -backend=false
terraform -chdir=modules/github-deploy-role test
```

Seven runs, no AWS access needed. They read the rendered policy JSON and check the trust conditions, the exact resources, the absence of wildcards and the optional delete statement.

The live roles are also checked with the IAM policy simulator by [tests/iam-isolation-checks.sh](../../tests/iam-isolation-checks.sh).
