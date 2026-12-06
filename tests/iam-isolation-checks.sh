#!/usr/bin/env bash
# Proves, without touching any resource, what each deployment role can and
# cannot do. Uses the IAM policy simulator (iam:SimulatePrincipalPolicy) and
# reads each role's trust policy. Nothing is written, uploaded or invalidated.
#
#   tests/iam-isolation-checks.sh customers/brandon_portfolio
#
# Limit: the simulator evaluates the role's identity policies. It is strong
# evidence, not a live attempt. The live negative test is described in
# docs/SECURITY.md and needs separate approval.

set -u
. "$(dirname "$0")/lib.sh"
export AWS_PAGER=""

CUSTOMER_DIR="${1:?usage: iam-isolation-checks.sh <customers/customer_dir>}"
STATE_BUCKET=$(grep -E '^\s*bucket\s*=' "$CUSTOMER_DIR/dev/providers.tf" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

for ENV in dev prod; do
  declare "ROLE_$ENV=$(terraform -chdir="$CUSTOMER_DIR/$ENV" output -raw role_arn)"
  declare "BUCKET_$ENV=$(terraform -chdir="$CUSTOMER_DIR/$ENV" output -raw bucket_name)"
  declare "DIST_$ENV=arn:aws:cloudfront::$ACCOUNT_ID:distribution/$(terraform -chdir="$CUSTOMER_DIR/$ENV" output -raw distribution_id)"
done

# simulate <role-arn> <action> <resource-arn>  ->  allowed | implicitDeny | explicitDeny
simulate() {
  aws iam simulate-principal-policy --policy-source-arn "$1" --action-names "$2" \
    --resource-arns "$3" --query 'EvaluationResults[0].EvalDecision' --output text
}

for ENV in dev prod; do
  OTHER=$([ "$ENV" = dev ] && echo prod || echo dev)
  role_var="ROLE_$ENV"; bucket_var="BUCKET_$ENV"; dist_var="DIST_$ENV"
  other_bucket_var="BUCKET_$OTHER"; other_dist_var="DIST_$OTHER"
  ROLE="${!role_var}"; BUCKET="${!bucket_var}"; DIST="${!dist_var}"
  OTHER_BUCKET="${!other_bucket_var}"; OTHER_DIST="${!other_dist_var}"

  echo
  echo "== $ENV deploy role: ${ROLE##*/} =="

  # What it must be able to do, in its own environment
  check "$ENV role can list its own bucket" "allowed" "$(simulate "$ROLE" s3:ListBucket "arn:aws:s3:::$BUCKET")"
  check "$ENV role can upload to its own bucket" "allowed" "$(simulate "$ROLE" s3:PutObject "arn:aws:s3:::$BUCKET/index.html")"
  check "$ENV role can delete from its own bucket" "allowed" "$(simulate "$ROLE" s3:DeleteObject "arn:aws:s3:::$BUCKET/index.html")"
  check "$ENV role can invalidate its own distribution" "allowed" "$(simulate "$ROLE" cloudfront:CreateInvalidation "$DIST")"

  # What it must not be able to do in the other environment
  check "$ENV role cannot list the $OTHER bucket" "implicitDeny" "$(simulate "$ROLE" s3:ListBucket "arn:aws:s3:::$OTHER_BUCKET")"
  check "$ENV role cannot read from the $OTHER bucket" "implicitDeny" "$(simulate "$ROLE" s3:GetObject "arn:aws:s3:::$OTHER_BUCKET/index.html")"
  check "$ENV role cannot upload to the $OTHER bucket" "implicitDeny" "$(simulate "$ROLE" s3:PutObject "arn:aws:s3:::$OTHER_BUCKET/index.html")"
  check "$ENV role cannot delete from the $OTHER bucket" "implicitDeny" "$(simulate "$ROLE" s3:DeleteObject "arn:aws:s3:::$OTHER_BUCKET/index.html")"
  check "$ENV role cannot invalidate the $OTHER distribution" "implicitDeny" "$(simulate "$ROLE" cloudfront:CreateInvalidation "$OTHER_DIST")"

  # Terraform state
  check "$ENV role cannot read Terraform state" "implicitDeny" "$(simulate "$ROLE" s3:GetObject "arn:aws:s3:::$STATE_BUCKET/$CUSTOMER_DIR/$ENV/terraform.tfstate")"
  check "$ENV role cannot write Terraform state" "implicitDeny" "$(simulate "$ROLE" s3:PutObject "arn:aws:s3:::$STATE_BUCKET/$CUSTOMER_DIR/$ENV/terraform.tfstate")"
  check "$ENV role cannot list the state bucket" "implicitDeny" "$(simulate "$ROLE" s3:ListBucket "arn:aws:s3:::$STATE_BUCKET")"

  # Infrastructure and IAM
  check "$ENV role cannot change its own bucket policy" "implicitDeny" "$(simulate "$ROLE" s3:PutBucketPolicy "arn:aws:s3:::$BUCKET")"
  check "$ENV role cannot delete its own bucket" "implicitDeny" "$(simulate "$ROLE" s3:DeleteBucket "arn:aws:s3:::$BUCKET")"
  check "$ENV role cannot change its distribution" "implicitDeny" "$(simulate "$ROLE" cloudfront:UpdateDistribution "$DIST")"
  check "$ENV role cannot change its own permissions" "implicitDeny" "$(simulate "$ROLE" iam:PutRolePolicy "$ROLE")"
  check "$ENV role cannot attach policies to itself" "implicitDeny" "$(simulate "$ROLE" iam:AttachRolePolicy "$ROLE")"
  check "$ENV role cannot change DNS" "implicitDeny" "$(simulate "$ROLE" route53:ChangeResourceRecordSets "arn:aws:route53:::hostedzone/*")"

  # Trust policy: who may assume the role
  NAME="${ROLE##*/}"
  trust=$(aws iam get-role --role-name "$NAME" --query 'Role.AssumeRolePolicyDocument' --output json | tr -d ' \n')
  check_contains "$ENV trust: subject ends with :environment:$ENV" ":environment:$ENV\"" "$trust"
  case "$trust" in
    *":environment:$OTHER\""*) fail "$ENV trust: does not trust the $OTHER environment" "found :environment:$OTHER" ;;
    *) pass "$ENV trust: does not trust the $OTHER environment" ;;
  esac
  check_contains "$ENV trust: subject matched with StringEquals" '"StringEquals":{' "$trust"
  case "$trust" in
    *StringLike*|*'*'*) fail "$ENV trust: no wildcard or StringLike" "trust policy contains a pattern match" ;;
    *) pass "$ENV trust: no wildcard or StringLike" ;;
  esac
  check_contains "$ENV trust: audience pinned to sts.amazonaws.com" '"token.actions.githubusercontent.com:aud":"sts.amazonaws.com"' "$trust"
  check_contains "$ENV trust: only web identity federation" '"Action":"sts:AssumeRoleWithWebIdentity"' "$trust"
  check "$ENV role: no managed policies attached" "0" \
    "$(aws iam list-attached-role-policies --role-name "$NAME" --query 'length(AttachedPolicies)' --output text)"
  check "$ENV role: exactly one inline policy" "1" \
    "$(aws iam list-role-policies --role-name "$NAME" --query 'length(PolicyNames)' --output text)"
done

summary
