#!/usr/bin/env bash
# Shared pass/fail helpers for the test scripts. Source this file.

PASS=0
FAIL=0

pass() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; }

# check "<name>" "<expected>" "<actual>"
check() {
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2 | actual: $3"; fi
}

# check_contains "<name>" "<needle>" "<haystack>"
check_contains() {
  case "$3" in
    *"$2"*) pass "$1" ;;
    *) fail "$1" "expected to contain: $2 | actual: $(printf '%s' "$3" | head -c 200)" ;;
  esac
}

summary() {
  printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}
