# Terraform Plan Reporting

## Overview

CI-03 extends the reusable Terraform validation workflow to publish readable, sanitised Terraform plan summaries on pull requests.

## Workflow

1. Validate the Terraform configuration.
2. Authenticate with AWS using GitHub OIDC.
3. Generate a Terraform plan.
4. Extract a sanitised summary using jq.
5. Upload the summary as a GitHub Actions artifact.
6. Download the artifact in a separate publishing job.
7. Check that the pull request head commit has not changed.
8. Create or update the Terraform plan comment.

## Security

- Raw Terraform plans and resource attribute values are not uploaded.
- Resource instance keys are removed from published addresses.
- Only recognised Terraform action combinations are accepted.
- Temporary plan files are removed after execution.
- Summary artifacts have a one-day retention period.
- AWS authentication and PR publishing permissions are separated between jobs.
- Fork pull requests are excluded from AWS-backed planning.
- Third-party GitHub Actions are pinned to commit SHAs.

## Sticky PR Comments

Each plan comment contains a hidden marker identifying its configuration scope.

The publishing script searches existing comments by marker and GitHub Actions bot ownership. It updates a matching comment instead of creating another one.

Separate scopes allow development and production plans to maintain independent comments.

## Reusable Workflow Inputs

| Input | Required | Default |
|---|---|---|
| working-directory | Yes | None |
| terraform-version | No | 1.14.5 |
| plan-scope | No | default |

Callers running multiple Terraform configurations must provide distinct plan scopes.

The calling workflow must grant contents read, id-token write and pull-requests write permissions.

## Local Testing

Run the automated regression tests:

```bash
bash tests/test-terraform-plan.sh
```

Validate the workflow and Bash scripts:

```bash
actionlint .github/workflows/terraform-validation.yml

shellcheck scripts/publish-terraform-plan.sh \
  tests/test-terraform-plan.sh \
  tests/mocks/gh
```

The regression tests cover resource changes, replacements, empty plans, sensitive data filtering, data reads, malformed input, unsupported actions, comment creation, comment updates and API failures.

The summary generator has also been tested against a real Terraform-generated plan using the built-in terraform_data resource.

## Known Limitations

- Live AWS-backed GitHub Actions integration remains to be verified.
- The caller workflow and Terraform root configuration must be available.
- Import, move and forget operations require additional handling.
- Valid plans omitting resource_changes require further compatibility testing.
- Sanitised addresses may not distinguish individual resource instances.
- Concurrency cancellation and commit checks reduce but do not eliminate publishing races.
- Expired artifacts require the planning job to be rerun.

## Related Ticket

CI-03 — TEAMCHARLI-6: Publish Terraform plan results on pull requests.