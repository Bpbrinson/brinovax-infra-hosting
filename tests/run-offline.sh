#!/usr/bin/env bash
# Runs every check that needs no AWS access: formatting, validation and the
# Terraform tests for each module and root. The same checks run in CI.
#
#   tests/run-offline.sh

set -u
cd "$(dirname "$0")/.."
. tests/lib.sh

DIRS="bootstrap platform/ci-roles customers/*/dev customers/*/prod modules/*"

# Only this repository's own folders. A website repository cloned inside
# customers/<site>/ is a separate repository and is not checked here.
FMT_DIRS="bootstrap platform modules $(ls -d customers/*/dev customers/*/prod 2>/dev/null | tr '\n' ' ')"
# shellcheck disable=SC2086
if terraform fmt -check -recursive $FMT_DIRS >/dev/null; then pass "terraform fmt -check -recursive"; else fail "terraform fmt -check -recursive" "run: terraform fmt -recursive $FMT_DIRS"; fi

for dir in $DIRS; do
  [ -d "$dir" ] || continue
  if ! out=$(terraform -chdir="$dir" init -backend=false -input=false 2>&1); then
    fail "$dir: terraform init -backend=false" "$(printf '%s' "$out" | tail -3)"
    continue
  fi
  if out=$(terraform -chdir="$dir" validate -no-color 2>&1); then pass "$dir: terraform validate"; else fail "$dir: terraform validate" "$(printf '%s' "$out" | tail -5)"; fi
  if ls "$dir"/tests/*.tftest.hcl >/dev/null 2>&1; then
    out=$(terraform -chdir="$dir" test -no-color 2>&1)
    result=$(printf '%s' "$out" | tail -1)
    case "$result" in
      Success*) pass "$dir: terraform test ($result)" ;;
      *) fail "$dir: terraform test" "$result" ;;
    esac
  fi
done

summary
