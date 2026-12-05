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
- Terraform execution plan: 6 to add, 0 to change, 0 to destroy.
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