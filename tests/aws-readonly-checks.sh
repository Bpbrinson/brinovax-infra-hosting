#!/usr/bin/env bash
# Read-only checks against the live AWS resources of one customer.
# Every AWS call is a Get, List or Describe. Nothing is created or changed.
#
#   tests/aws-readonly-checks.sh customers/brandon_portfolio
#
# Needs: aws CLI with credentials, terraform (initialised in dev/ and prod/),
# curl. Resource names are read from `terraform output`, so nothing is
# hardcoded here.

set -u
. "$(dirname "$0")/lib.sh"
export AWS_PAGER=""

CUSTOMER_DIR="${1:?usage: aws-readonly-checks.sh <customers/customer_dir>}"
CURL=(curl -sS --max-time 20 -o /dev/null -w '%{http_code}')

STATE_BUCKET=$(grep -E '^\s*bucket\s*=' "$CUSTOMER_DIR/dev/providers.tf" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

for ENV in dev prod; do
  echo
  echo "== $ENV =="
  BUCKET=$(terraform -chdir="$CUSTOMER_DIR/$ENV" output -raw bucket_name)
  DIST=$(terraform -chdir="$CUSTOMER_DIR/$ENV" output -raw distribution_id)
  DIST_ARN="arn:aws:cloudfront::$ACCOUNT_ID:distribution/$DIST"

  bpa=$(aws s3api get-public-access-block --bucket "$BUCKET" --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' --output text | tr '\t' ' ')
  check "$ENV bucket: all four Block Public Access settings on" "True True True True" "$bpa"

  check "$ENV bucket: versioning enabled" "Enabled" \
    "$(aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text)"

  check "$ENV bucket: default encryption is AES256" "AES256" \
    "$(aws s3api get-bucket-encryption --bucket "$BUCKET" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text)"

  check "$ENV bucket: policy is not public" "False" \
    "$(aws s3api get-bucket-policy-status --bucket "$BUCKET" --query PolicyStatus.IsPublic --output text)"

  policy=$(aws s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text)
  check_contains "$ENV bucket: policy denies non-HTTPS requests" '"aws:SecureTransport":"false"' "$policy"
  check_contains "$ENV bucket: policy names this environment's distribution" "$DIST_ARN" "$policy"

  OTHER=$([ "$ENV" = dev ] && echo prod || echo dev)
  OTHER_DIST=$(terraform -chdir="$CUSTOMER_DIR/$OTHER" output -raw distribution_id)
  case "$policy" in
    *"distribution/$OTHER_DIST"*) fail "$ENV bucket: policy does not name the $OTHER distribution" "found $OTHER_DIST" ;;
    *) pass "$ENV bucket: policy does not name the $OTHER distribution" ;;
  esac

  check "$ENV bucket: anonymous HTTPS request to S3 is refused" "403" \
    "$("${CURL[@]}" "https://$BUCKET.s3.us-east-1.amazonaws.com/index.html")"
  check "$ENV bucket: anonymous HTTP request to S3 is refused" "403" \
    "$("${CURL[@]}" "http://$BUCKET.s3.us-east-1.amazonaws.com/index.html")"

  check "$ENV distribution: HTTP is redirected to HTTPS" "redirect-to-https" \
    "$(aws cloudfront get-distribution-config --id "$DIST" --query 'DistributionConfig.DefaultCacheBehavior.ViewerProtocolPolicy' --output text)"
  check "$ENV distribution: minimum TLS is TLSv1.2_2021" "TLSv1.2_2021" \
    "$(aws cloudfront get-distribution-config --id "$DIST" --query 'DistributionConfig.ViewerCertificate.MinimumProtocolVersion' --output text)"

  oac=$(aws cloudfront get-distribution-config --id "$DIST" --query 'DistributionConfig.Origins.Items[0].OriginAccessControlId' --output text)
  check "$ENV distribution: origin requests are always SigV4-signed (OAC)" "always sigv4 s3" \
    "$(aws cloudfront get-origin-access-control --id "$oac" --query 'OriginAccessControl.OriginAccessControlConfig.[SigningBehavior,SigningProtocol,OriginAccessControlOriginType]' --output text | tr '\t' ' ')"
  check_contains "$ENV distribution: origin is this environment's bucket" "$BUCKET" \
    "$(aws cloudfront get-distribution-config --id "$DIST" --query 'DistributionConfig.Origins.Items[0].DomainName' --output text)"

  check "$ENV state: state object exists under its own key" "1" \
    "$(aws s3api list-objects-v2 --bucket "$STATE_BUCKET" --prefix "$CUSTOMER_DIR/$ENV/terraform.tfstate" --query 'length(Contents[?ends_with(Key, `terraform.tfstate`)])' --output text)"
done

echo
echo "== state bucket =="
bpa=$(aws s3api get-public-access-block --bucket "$STATE_BUCKET" --query 'PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]' --output text | tr '\t' ' ')
check "state bucket: all four Block Public Access settings on" "True True True True" "$bpa"
check "state bucket: versioning enabled" "Enabled" \
  "$(aws s3api get-bucket-versioning --bucket "$STATE_BUCKET" --query Status --output text)"
check "state bucket: default encryption is AES256" "AES256" \
  "$(aws s3api get-bucket-encryption --bucket "$STATE_BUCKET" --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text)"
check_contains "state bucket: policy denies non-HTTPS requests" '"aws:SecureTransport":"false"' \
  "$(aws s3api get-bucket-policy --bucket "$STATE_BUCKET" --query Policy --output text)"
check "state bucket: anonymous request is refused" "403" \
  "$("${CURL[@]}" "https://$STATE_BUCKET.s3.us-east-1.amazonaws.com/$CUSTOMER_DIR/prod/terraform.tfstate")"
for ENV in dev prod; do
  check_contains "state: $ENV backend uses the S3 native lock file" "use_lockfile = true" "$(cat "$CUSTOMER_DIR/$ENV/providers.tf")"
done

summary
