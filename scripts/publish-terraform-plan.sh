#!/usr/bin/env bash
set -euo pipefail

: "${GITHUB_REPOSITORY:?Repository is required}"
: "${PR_NUMBER:?Pull request number is required}"
: "${PLAN_SCOPE:?Plan scope is required}"
: "${PLAN_SUMMARY:?Plan summary is required}"

MARKER="<!-- terraform-plan:${PLAN_SCOPE} -->"

# Markdown backticks must remain literal.
# shellcheck disable=SC2016
BODY=$(printf '%s\n\n## Terraform Plan Summary\n\n```text\n%s\n```' \
  "$MARKER" "$PLAN_SUMMARY")

# Retrieve existing pull request comments.
COMMENTS=$(gh api \
  --paginate \
  --slurp \
  "repos/${GITHUB_REPOSITORY}/issues/${PR_NUMBER}/comments")

# Identify the latest matching bot comment.
COMMENT_ID=$(printf '%s\n' "$COMMENTS" | jq -r \
  --arg marker "$MARKER" '
    [
      .[][]
      | select(.user.login == "github-actions[bot]")
      | select(.body | startswith($marker))
    ]
    | last
    | .id // empty
  ')

# Update an existing comment or create a new one.
if [[ -n "$COMMENT_ID" ]]; then
  gh api --method PATCH \
    "repos/${GITHUB_REPOSITORY}/issues/comments/${COMMENT_ID}" \
    --raw-field body="$BODY" \
    --silent

  echo "Updated Terraform plan comment."
else
  gh api --method POST \
    "repos/${GITHUB_REPOSITORY}/issues/${PR_NUMBER}/comments" \
    --raw-field body="$BODY" \
    --silent

  echo "Created Terraform plan comment."
fi
