#!/usr/bin/env bash
# Smoke test for a deployed site. Needs only curl. Reads nothing from AWS.
#
#   tests/smoke-test.sh https://dev.portfolio.brinovax.com
#   tests/smoke-test.sh https://portfolio.brinovax.com "<title>Brandon Brinson"
#
# Arguments:
#   1  Site URL (required)
#   2  Text the home page must contain (optional, default "<title>")
#
# Environment:
#   SPA=1  The site is a single-page app: its distribution answers every path
#          that is not a file with the index page and a 200 status. The
#          missing-page check then expects 200 instead of 404.
#            SPA=1 tests/smoke-test.sh https://brinovax.com
#
# Exit code 0 when every check passes.

set -u
. "$(dirname "$0")/lib.sh"

URL="${1:?usage: smoke-test.sh <https-url> [expected-text]}"
URL="${URL%/}"
EXPECT="${2:-<title>}"
HOST="${URL#https://}"
CURL=(curl -sS --max-time 20 --retry 2 --retry-delay 3)

echo "Smoke test: $URL"

status=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$URL/")
check "home page returns 200 over HTTPS (certificate valid)" "200" "$status"

body=$("${CURL[@]}" "$URL/")
check_contains "home page contains expected text" "$EXPECT" "$body"

ctype=$("${CURL[@]}" -o /dev/null -w '%{content_type}' "$URL/")
check_contains "home page is served as HTML" "text/html" "$ctype"

redirect=$("${CURL[@]}" -o /dev/null -w '%{http_code} %{redirect_url}' "http://$HOST/")
check "plain HTTP redirects to HTTPS" "301 https://$HOST/" "$redirect"

headers=$("${CURL[@]}" -o /dev/null -D - "$URL/" | tr -d '\r' | tr 'A-Z' 'a-z')
check_contains "response is delivered through CloudFront" "cloudfront" "$headers"

missing=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$URL/this-page-should-not-exist-$RANDOM.html")
if [ "${SPA:-0}" = "1" ]; then
  check "missing path returns the app with 200 (single-page app)" "200" "$missing"
else
  case "$missing" in
    404) pass "missing page returns 404" ;;
    403) fail "missing page returns 404" "got 403: CloudFront custom error responses are not applied yet" ;;
    *) fail "missing page returns 404" "got $missing" ;;
  esac
fi

if printf '%s' "$headers" | grep -q '^strict-transport-security:'; then
  pass "HSTS header is present"
else
  fail "HSTS header is present" "no strict-transport-security header: the response headers policy is not applied yet"
fi

# Every stylesheet and script the home page references must load
assets=$(printf '%s' "$body" | grep -oE '(href|src)="[^"#]+\.(css|js)(\?[^"]*)?"' | sed -E 's/^(href|src)="//; s/"$//' | grep -vE '^(https?:)?//' | sort -u)
for asset in $assets; do
  code=$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$URL/${asset#/}")
  check "asset loads: $asset" "200" "$code"
done

summary
