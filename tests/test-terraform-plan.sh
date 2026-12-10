#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

SUMMARY_SCRIPT="scripts/terraform-plan-summary.jq"

assert_contains() {
  if [[ "$1" != *"$2"* ]]; then
    echo "FAIL: Expected output not found: $2" >&2
    exit 1
  fi
}

assert_absent() {
  if [[ "$1" == *"$2"* ]]; then
    echo "FAIL: Unexpected value in output" >&2
    exit 1
  fi
}

# Test standard resource changes.
output=$(jq -r -f "$SUMMARY_SCRIPT" \
  tests/fixtures/terraform-plan.json)

assert_contains "$output" "Plan: 2 to add, 1 to change, 2 to destroy."
assert_contains "$output" "Replacements: 1"
assert_absent "$output" "aws_vpc.main"
echo "PASS: Standard resource changes"

# Test empty plans.
output=$(echo '{"resource_changes":[]}' |
  jq -r -f "$SUMMARY_SCRIPT")

assert_contains "$output" "No resource changes."
echo "PASS: Empty plan"

# Test sensitive attributes and nested instance keys.
output=$(jq -r -f "$SUMMARY_SCRIPT" <<'JSON'
{
  "resource_changes": [
    {
      "address": "module.app[\"private-team\"].aws_db_instance.main[\"private-user\"]",
      "change": {
        "actions": ["create"],
        "after": {
          "password": "fake-test-password"
        }
      }
    }
  ]
}
JSON
)

assert_contains "$output" "module.app.aws_db_instance.main: create"
assert_absent "$output" "private-team"
assert_absent "$output" "private-user"
assert_absent "$output" "fake-test-password"
echo "PASS: Sensitive data filtering"

# Test create-before-destroy replacement.
output=$(echo '{"resource_changes":[
  {"address":"aws_instance.main",
   "change":{"actions":["create","delete"]}}
]}' | jq -r -f "$SUMMARY_SCRIPT")

assert_contains "$output" "Plan: 1 to add, 0 to change, 1 to destroy."
assert_contains "$output" "Replacements: 1"
echo "PASS: Create-before-destroy replacement"

# Test data source reads.
output=$(echo '{"resource_changes":[
  {"address":"data.aws_caller_identity.current",
   "change":{"actions":["read"]}}
]}' | jq -r -f "$SUMMARY_SCRIPT")

assert_contains "$output" "Data reads: 1"
echo "PASS: Data source reads"

# Reject malformed plans.
if echo '{}' | jq -r -f "$SUMMARY_SCRIPT" >/dev/null 2>&1; then
  echo "FAIL: Malformed plan accepted"
  exit 1
fi
echo "PASS: Malformed plan rejected"

# Reject unsupported actions.
if echo '{"resource_changes":[
  {"address":"aws_instance.main",
   "change":{"actions":["unknown"]}}
]}' | jq -r -f "$SUMMARY_SCRIPT" >/dev/null 2>&1; then
  echo "FAIL: Unsupported action accepted"
  exit 1
fi
echo "PASS: Unsupported action rejected"

# Test sticky comment publishing.
export PATH="$PWD/tests/mocks:$PATH"
export GITHUB_REPOSITORY=test-owner/test-repo
export PR_NUMBER=42
export PLAN_SCOPE=dev
export PLAN_SUMMARY="Test Terraform plan"

output=$(MOCK_SCENARIO=existing \
  bash scripts/publish-terraform-plan.sh)

assert_contains "$output" "MOCK PATCH: repos/test-owner/test-repo/issues/comments/101"
assert_absent "$output" "MOCK POST"
echo "PASS: Update existing comment"

output=$(MOCK_SCENARIO=empty \
  bash scripts/publish-terraform-plan.sh)

assert_contains "$output" "MOCK POST: repos/test-owner/test-repo/issues/42/comments"
assert_absent "$output" "MOCK PATCH"
echo "PASS: Create new comment"

if output=$(MOCK_SCENARIO=failure \
  bash scripts/publish-terraform-plan.sh 2>&1); then
  echo "FAIL: API failure was ignored"
  exit 1
fi

assert_absent "$output" "MOCK POST"
assert_absent "$output" "MOCK PATCH"
echo "PASS: API failure handled"

echo "All Terraform plan tests passed."
