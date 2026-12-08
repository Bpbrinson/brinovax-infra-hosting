# github-terraform-plan-role

A read-only IAM role that lets a GitHub Actions workflow run `terraform plan` against the live environments. It cannot change any resource. Applying stays a manual step.

**Status: written and unit-tested, never applied.** The permission list was built from what the configurations manage, not from a real plan run. Expect to add a missing read action or two the first time it is used.

It is instantiated by [platform/ci-roles](../../platform/ci-roles/main.tf) and used by [terraform-plan.yml](../../.github/workflows/terraform-plan.yml).

## What it creates

| Resource | Purpose |
|---|---|
| `aws_iam_role.plan` | Trusts one exact GitHub OIDC subject and the audience `sts.amazonaws.com` |
| `aws_iam_role_policy.plan` | Read-only inline policy, below |

### Permissions

| Statement | Actions | Resource |
|---|---|---|
| `ListStateBucket` | `s3:ListBucket` | the state bucket |
| `ReadState` | `s3:GetObject` | objects in the state bucket |
| `HoldStateLock` | `s3:PutObject`, `s3:DeleteObject` | `*.tflock` objects in the state bucket only |
| `ReadBucketConfiguration` | `s3:GetBucket*` and related configuration reads, `s3:ListBucket` | buckets whose name starts with `managed_bucket_prefix` |
| `ReadCloudFrontAcmRoute53` | `cloudfront:Get*`, `cloudfront:List*`, certificate and DNS record reads | `*` |
| `ReadManagedIamRoles` | `iam:GetRole`, `iam:GetRolePolicy`, list role policies | roles whose name starts with `managed_role_prefix` |

The role cannot read website objects, cannot write state, and has no write action on any resource.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `role_name` | string | required | Name of the role |
| `oidc_provider_arn` | string | required | ARN of the existing GitHub OIDC provider |
| `github_subject` | string | required | Exact `sub` claim of the one context allowed to plan. No wildcards |
| `state_bucket_arn` | string | required | ARN of the Terraform state bucket |
| `managed_bucket_prefix` | string | `"brinovax-"` | Name prefix of the buckets Terraform manages |
| `managed_role_prefix` | string | `"brinovax-"` | Name prefix of the roles Terraform manages |
| `tags` | map(string) | `{}` | Tags for the role |

## Outputs

| Name | Description |
|---|---|
| `role_arn` | Value for `role-to-assume` |
| `role_name` | Name of the role |

## Things to know

- **A plan must take the state lock**, and with S3 native locking the lock is an object next to the state file. That is why a read-only role has put and delete on `*.tflock`.
- **Reading state is sensitive.** State holds ARNs and the account ID for every environment. Anyone who can assume this role can read all of it. Keep the trust subject exact.
- **The workflow never prints the plan.** It publishes resource addresses only.
- **Read-only is not harmless.** The role can see the configuration of every `brinovax-*` bucket and role.

## Tests

```powershell
terraform -chdir=modules/github-terraform-plan-role init -backend=false
terraform -chdir=modules/github-terraform-plan-role test
```

Two runs. They check that the only write actions are put and delete on lock files, and that a wildcard subject is rejected.
