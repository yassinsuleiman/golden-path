# AWS-01 — Terraform Bootstrap

## Overview

This configuration provisions the foundational AWS infrastructure required by the Golden Path platform.

It provides secure remote Terraform state storage and a container image registry for the team's CI/CD pipelines.

## Resources

- S3 bucket for Terraform remote state.
- S3 bucket versioning for state recovery.
- AES256 server-side encryption.
- S3 public access restrictions.
- S3 bucket policy enforcing access restrictions.
- ECR repository with immutable image tags, encryption and scan-on-push enabled.
- AWS Budget with a $200 cost threshold and email notifications at 20%, 40%, 60%, 80% and 100% of the budget.

All supported resources receive project, team, service, environment, cost centre and management tags.

## Remote State

Bucket: `golden-path-state-673664038538`

Region: `eu-west-2`

| Component | State key |
|---|---|
| Bootstrap | `bootstrap/terraform.tfstate` |
| OIDC | `oidc/terraform.tfstate` |
| Development | `dev/terraform.tfstate` |
| Production | `prod/terraform.tfstate` |

Each backend uses native S3 state locking through `use_lockfile = true`.

Separate state keys allow independent state management and locking.

## Access Control

AWS IAM identity policies grant permissions, while the S3 bucket policy enforces explicit security restrictions.

- The authorised SSO role manages foundational state, subject to its IAM permissions.
- The Terraform plan role can read environment state and manage environment locks.
- The Terraform apply role can read and write environment state and manage environment locks.
- CI roles are denied access to foundational state.
- State deletion is explicitly denied.
- Insecure transport and unauthorised object access are denied.

The CI role identity policies are managed separately under CI-01.

## Bootstrap Sequence

**Deployment requires team approval.**

The bootstrap configuration initially uses local state because the remote state bucket does not yet exist.

After approval:

1. Authenticate using the authorised AWS SSO profile.
2. Initialise Terraform.
3. Validate the configuration.
4. Generate and review an execution plan.
5. Apply the approved plan.
6. Verify the S3 bucket, ECR repository and effective access permissions.
7. Securely back up the local state.
8. Activate the remote backend and migrate the bootstrap state.

Once the bucket exists and access has been verified, activate the backend:

```bash
cp backend.tf.example backend.tf
terraform init -migrate-state
```

Verify the migrated state before removing any local backups.


## AWS Budget and Cost Monitoring (AWS-03)

### Overview

The AWS Budget monitors spending against the agreed $200 USD project budget.

The budget is managed within the bootstrap configuration so that cost monitoring can remain active during routine environment teardown.

### Budget Configuration

| Setting | Value |
|---|---|
| Budget name | golden-path-project-budget |
| Budget limit | $200 USD |
| Budget type | Cost |
| Budget period | Monthly |
| Cost scope | Team Charlie AWS account-wide |
| Notification type | Actual spending |
| Recipients | Agreed team email addresses |

The agreed monthly budget is $200 USD and resets at the beginning of each calendar month.

### Spending Alerts

Email notifications are configured when actual spending exceeds the following thresholds:

| Threshold | Amount | Recommended action |
|---|---|---|
| 20% | $40 | Review current spending. |
| 40% | $80 | Compare spending against the cost estimate. |
| 60% | $120 | Investigate the main cost drivers. |
| 80% | $160 | Review unnecessary running resources. |
| 100% | $200 | Escalate to the team and agree corrective action. |

### Email Recipient Configuration

The email recipients are supplied through the
`budget_alert_emails` Terraform variable.

If a local `terraform.tfvars` file does not already exist,
copy the example file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Replace the example email addresses with the agreed team
email addresses.

The `terraform.tfvars` file is excluded from Git to prevent
personal email addresses from being committed.

Only `terraform.tfvars.example` should be committed.

Terraform state must remain protected because sensitive
variable values may still be stored in state.

### Cost Assumptions

The estimated infrastructure cost is $46.18 based on
the planned three-week usage period and approximately
120 hours of infrastructure operation.

The estimate assumes routine Terraform teardown of
eligible infrastructure, while foundational resources
such as S3 and ECR are retained.

Actual spending may vary depending on resource usage,
uptime, data transfer and teardown effectiveness.

Refer to the billing decisions in `decisions.md` for
the detailed cost breakdown and assumptions.

### Monitoring Procedures

Team members with authorised billing access should:

1. Open AWS Billing and Cost Management.
2. Navigate to AWS Budgets.
3. Review actual and forecasted spending against the budget.
4. Use AWS Cost Explorer to investigate unexpected costs.
5. Review spending by service to identify cost drivers.
6. Verify that unnecessary resources have been removed
   following the agreed teardown process.
7. Communicate unexpected spending and budget alerts
   to the team.

Spending should be reviewed daily during active
infrastructure usage.

AWS Budgets provides spending visibility and notifications.
It does not automatically stop infrastructure or prevent
spending beyond the configured limit.

Billing data and notifications may be delayed.

## Recovery and Teardown

S3 versioning provides access to previous state versions for authorised recovery operations.

Restoring a previous state version does not automatically roll back AWS infrastructure.

The state bucket has `force_destroy = false`, and state deletion is explicitly denied to prevent accidental data loss.

Before teardown, migrate the bootstrap state to secure storage outside the bucket and obtain approval for any necessary policy changes and object deletion.

The final recovery and teardown procedure requires team review and testing.

## Validation

Completed:

- Terraform formatting.
- Terraform initialisation using the local backend.
- Terraform validation.
- Original bootstrap execution plan (before AWS-03): 6 to add, 0 to change, 0 to destroy.
- Updated bootstrap execution plan (including AWS-03): 7 to add, 0 to change, 0 to destroy.
- SSO role ARN verification.
- Backend configuration inspection.
- Git exclusion checks for sensitive Terraform files.

Outstanding:
- Peer review and deployment approval.
- Team-wide Terraform and AWS provider version alignment.
- Live AWS provisioning and effective IAM permission testing.
- Remote state migration and locking tests.
- CI-01 OIDC integration testing.
- Recovery and teardown testing.

No AWS infrastructure has been deployed by this configuration.