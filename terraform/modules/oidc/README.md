# GitHub Actions OIDC Authentication

## Overview

This Terraform configuration establishes a trust relationship between GitHub Actions and AWS using OpenID Connect (OIDC).

OIDC allows infrastructure pipelines to obtain temporary AWS credentials without storing long-lived AWS access keys in GitHub Secrets.

Separate IAM roles are used for Terraform plan and apply operations to enforce separation of privileges between infrastructure planning and deployment.

## Authentication Flow

1. A GitHub Actions workflow starts with the `id-token: write` permission.
2. GitHub issues a signed OIDC token containing information about the repository and execution context.
3. The workflow exchanges the token for temporary AWS credentials through AWS Security Token Service (STS).
4. AWS validates the token against the configured OIDC provider and IAM role trust policy.
5. If the token satisfies the trust conditions, AWS issues temporary credentials for the requested IAM role.
6. The workflow uses these credentials to perform authorised AWS operations.
7. The temporary credentials expire automatically.

## OIDC Provider

The IAM OIDC provider establishes trust between AWS and GitHub Actions.

| Setting | Value |
|---|---|
| Provider URL | `https://token.actions.githubusercontent.com` |
| Audience | `sts.amazonaws.com` |

The provider URL identifies GitHub as the trusted identity provider.

The audience restriction ensures that tokens presented to AWS are intended for AWS STS.

A single OIDC provider is shared by both IAM roles.

## IAM Roles

Separate IAM roles provide different levels of access for infrastructure planning and deployment.

### Terraform Plan Role

**Role name:** `team-charlie-terraform-plan`

The plan role is intended for pull request workflows where proposed infrastructure changes are reviewed before deployment.

Its current permissions allow it to:

- Read Terraform state for the development and production environments.
- List permitted state prefixes within the S3 bucket.
- Create, read and delete Terraform state lock files.

The role is not granted permission to modify or delete Terraform state.

### Terraform Apply Role

**Role name:** `team-charlie-terraform-apply`

The apply role is intended for infrastructure deployment workflows running on the `main` branch.

Its current permissions allow it to:

- Read and update Terraform state for the development and production environments.
- List permitted state prefixes within the S3 bucket.
- Create, read and delete Terraform state lock files.

The role is not granted permission to delete Terraform state.

### Permission Scope

The current IAM policies provide scoped access to Terraform remote state and associated lock files.

Infrastructure provisioning permissions must be configured according to the AWS resources managed by the infrastructure pipelines and the approved permissions boundary.

This avoids granting unnecessary AWS permissions to either role.

## IAM Trust Policies

IAM trust policies determine which GitHub Actions execution contexts are authorised to assume each role.

Both roles require:

- A token issued by the configured GitHub OIDC provider.
- An audience matching `sts.amazonaws.com`.
- A subject claim matching the authorised repository and execution context.

AWS evaluates these conditions before issuing temporary credentials.

### Repository Identity

The trust policies use GitHub's immutable subject format, incorporating both the repository owner's ID and repository ID.

This binds the IAM trust relationship to the intended repository identity rather than relying solely on repository and owner names, reducing the risk of unauthorised role assumption through name reuse.

The repository identifiers and authorised execution contexts are defined in `iam.tf`.

### Plan Role Trust

The plan role accepts tokens containing the authorised repository identity and the `pull_request` execution context.

This allows pull request workflows associated with the authorised repository to assume the plan role.

The subject claim does not restrict the pull request target branch. Workflow triggers and repository security controls determine when pull request workflows execute.

### Apply Role Trust

The apply role accepts tokens containing the authorised repository identity and the following branch reference:

`refs/heads/main`

This restricts deployment authentication to the authorised repository and main branch execution context.

Pull request workflows and workflows executing on other branches cannot assume the apply role under the configured trust policy.

## Remote State

The OIDC configuration uses the S3 remote backend provisioned by the bootstrap configuration.

| Setting | Value |
|---|---|
| Region | `eu-west-2` |
| State key | `oidc/terraform.tfstate` |
| Encryption | AES256 |
| Versioning | Enabled |
| State locking | S3 native lock file |

The S3 bucket name is defined in the Terraform configuration.

Remote state provides a central location for tracking infrastructure resources.

Encryption protects the stored state file, while S3 versioning retains previous object versions for recovery.

State locking prevents concurrent Terraform operations from interfering with one another.

### State Isolation

The OIDC configuration uses a dedicated state key to separate foundational authentication resources from environment infrastructure.

The pipeline roles are granted access only to the configured development and production state objects:

- `dev/terraform.tfstate`
- `prod/terraform.tfstate`

Neither role is granted access to the bootstrap or OIDC state objects.

This prevents routine infrastructure pipelines from accessing or modifying foundational Terraform state through their configured IAM permissions.

### State Locking

Terraform uses native S3 lock files to coordinate concurrent operations.

Each environment has a corresponding lock file:

- `dev/terraform.tfstate.tflock`
- `prod/terraform.tfstate.tflock`

Both IAM roles require permission to create, read and delete these lock files.

The ability to delete lock files allows Terraform to release a lock after an operation completes without granting permission to delete the state itself.

### State Access Matrix

| Permission | Plan role | Apply role |
|---|---|---|
| List permitted state prefixes | Allowed | Allowed |
| Read environment state | Allowed | Allowed |
| Write environment state | Not granted | Allowed |
| Delete environment state | Not granted | Not granted |
| Read lock files | Allowed | Allowed |
| Create lock files | Allowed | Allowed |
| Delete lock files | Allowed | Allowed |
| Access bootstrap state | Not granted | Not granted |
| Access OIDC state | Not granted | Not granted |

## GitHub Actions Integration

The authentication verification workflow is located at:

`.github/workflows/verify-oidc.yml`

The workflow uses the `aws-actions/configure-aws-credentials` action to exchange GitHub OIDC tokens for temporary AWS credentials.

The action is pinned to a specific commit SHA to reduce dependency supply chain risks and prevent unexpected changes to the action version.

### Workflow Permissions

The verification workflow uses the following GitHub Actions permissions:

| Permission | Purpose |
|---|---|
| `id-token: write` | Allows the workflow to request an OIDC token |
| `contents: read` | Provides read access to repository contents |

The AWS account ID is obtained from the GitHub repository variable `AWS_ACCOUNT_ID`.

The account ID is used to construct the IAM role ARN and validate that authentication occurs against the intended AWS account.

No static AWS access keys are required by the workflow.

## Authentication Verification

The verification workflow contains three independent jobs that validate successful authentication and enforcement of IAM trust policies.

| Job | Purpose |
|---|---|
| `verify-plan-role` | Verifies plan role authentication from pull requests |
| `verify-apply-role` | Verifies apply role authentication from the main branch |
| `verify-unauthorised-access` | Verifies that unauthorised execution contexts cannot assume the apply role |

### Successful Authentication

Successful authentication is verified using:

`aws sts get-caller-identity`

The workflow retrieves the authenticated AWS identity and compares the returned ARN against the expected assumed role ARN and session name.

This confirms that the workflow has authenticated using the intended IAM role and AWS account rather than an unexpected identity.

### Unauthorised Authentication

The unauthorised access verification job requests an OIDC token directly from GitHub and attempts to assume the Terraform apply role using the AWS STS `AssumeRoleWithWebIdentity` operation.

The verification job passes only when AWS returns an explicit `AccessDenied` response.

The workflow fails if:

- The unauthorised role assumption succeeds.
- Authentication fails for an unexpected reason.

This ensures that an unrelated configuration or network error is not incorrectly reported as successful enforcement of the trust policy.

OIDC tokens are masked to prevent their exposure in workflow logs.

### Expected Authentication Behaviour

| Execution context | Requested role | Expected result |
|---|---|---|
| Authorised repository pull request | Plan | Allowed |
| Authorised repository main branch | Apply | Allowed |
| Pull request | Apply | Denied |
| Feature branch | Apply | Denied |
| Unauthorised repository | Either role | Denied |

These outcomes describe the intended behaviour of the IAM trust policies. The verification workflow tests the execution contexts available within the repository.

## Terraform Configuration

The OIDC configuration operates as an independent Terraform root configuration with its own remote state.

| File | Responsibility |
|---|---|
| `main.tf` | Terraform requirements, AWS provider, remote backend and OIDC provider |
| `iam.tf` | IAM roles, trust policies and state access policies |
| `variables.tf` | Configurable state bucket and permitted state keys |
| `outputs.tf` | OIDC provider ARN and IAM role ARNs |
| `.terraform.lock.hcl` | Provider dependency versions and checksums |

### Variables

| Variable | Description |
|---|---|
| `state_bucket_name` | S3 bucket used for Terraform remote state |
| `state_keys` | Environment state object keys accessible to the pipeline roles |

### Outputs

| Output | Description |
|---|---|
| `oidc_provider_arn` | ARN of the GitHub OIDC provider |
| `terraform_plan_role_arn` | ARN of the Terraform plan IAM role |
| `terraform_apply_role_arn` | ARN of the Terraform apply IAM role |

The role ARNs identify the IAM roles that GitHub Actions workflows request when authenticating to AWS.

## Security Controls

| Control | Purpose |
|---|---|
| OIDC authentication | Removes reliance on long-lived AWS access keys |
| Temporary credentials | Limits credential lifetime |
| Immutable repository identity | Restricts trust to the intended repository identity |
| Branch restrictions | Limits deployment authentication to authorised execution contexts |
| Separate IAM roles | Enforces separation of planning and deployment privileges |
| Scoped state permissions | Restricts access to designated state objects and lock files |
| State isolation | Separates foundational infrastructure state from environment state |
| S3 encryption | Protects Terraform state at rest |
| S3 versioning | Retains previous state versions for recovery |
| State locking | Prevents conflicting concurrent Terraform operations |
| Pinned GitHub Actions dependencies | Reduces dependency supply chain risks |
| AWS identity validation | Confirms authentication uses the intended account and role |
| Unauthorised access testing | Verifies enforcement of IAM trust restrictions |
| Token masking | Prevents OIDC token exposure in workflow logs |