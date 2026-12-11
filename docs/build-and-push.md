# Reusable Container Build and Push Workflow

## Purpose

Provides a standard container build and publishing pipeline
for Golden Path service repositories.

Workflow: .github/workflows/build-and-push.yml

## Inputs

| Input | Required | Description |
|---|---|---|
| ecr-repository | Yes | Existing ECR repository name |
| aws-role-arn | Yes | Authorised ECR publishing role |
| aws-account-id | Yes | Expected AWS account ID |

## Outputs

| Output | Description |
|---|---|
| image-uri | Tagged image URI |
| image-digest | Registry image digest |
| image-reference | Immutable digest-pinned image reference |

Downstream deployment automation should consume
image-reference to deploy the exact published image.

## Build defaults

- AWS region: eu-west-2
- Target platform: linux/amd64
- Dockerfile: repository root
- Build context: repository root
- Runner: ubuntu-latest

Publishing is restricted to push and workflow_dispatch
events on the calling repository's main branch.

## Image tagging

Images use the following tag format:

    <commit-sha>-<run-id>-<run-attempt>

This prevents tag collisions when workflows are rerun
against immutable ECR repositories.

## AWS prerequisites

The service must have an existing ECR repository and an
authorised publishing role.

The role must trust the calling repository's GitHub OIDC
identity and restrict image publishing to the authorised
ECR repository.

Required ECR permissions:

Account-level permission:
- ecr:GetAuthorizationToken

Repository-scoped permissions:
- ecr:BatchCheckLayerAvailability
- ecr:InitiateLayerUpload
- ecr:UploadLayerPart
- ecr:CompleteLayerUpload
- ecr:PutImage
- ecr:DescribeImages

Do not reuse Terraform plan or apply roles.

The caller must grant contents: read and id-token: write.
No long-lived AWS access keys are required.

## Security

Third-party actions are pinned to full commit SHAs.

TEAMCHARLI-42 must add the vulnerability scan gate and
SBOM generation before this workflow is used for
production deployment.

ECR scan-on-push is not a replacement for a blocking
vulnerability scan gate.

## Validation

Run:

    actionlint .github/workflows/build-and-push.yml

Inspect pinned actions:

    grep -n 'uses:' .github/workflows/build-and-push.yml

Full integration verification requires a service caller,
an authorised publishing role and an existing ECR
repository.

A successful run must publish an image and report its
registry digest.


## Job isolation

The workflow separates building from publishing.

The build job has read-only repository access and no
OIDC permission. It builds the container image and
uploads it as a temporary GitHub Actions artifact.

The publish job depends on the successful build job.
It downloads the exact artifact by ID, loads the image,
authenticates using OIDC and publishes to ECR.

The container image is built once, not rebuilt during
publishing. Temporary image artifacts expire after one day.

The vulnerability scan gate must run in the build job
before the container image is uploaded for publishing.

The publish job consumes the original image tag from
the build job. If publishing fails before the image
is pushed, it can be retried using the original artifact
while that artifact remains available.

If the image was already pushed to immutable ECR before
a later step failed, rerun all jobs to generate a new tag.
