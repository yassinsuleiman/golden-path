# terraform/oidc

Lets GitHub Actions log in to our AWS account without any stored keys. It creates the trust between GitHub and AWS, and the two roles the pipeline uses: one that can only **plan**, and one that can **apply**.

This is a **foundational** root. It is applied by a **person** using AWS SSO, never by the pipeline. The pipeline can't create its own login, and it must never be able to change what it is allowed to do.

**Status:** the corrected configuration is written and its plan was reviewed. Check with `terraform state list`: if it lists the OIDC provider and both roles, it is applied.

---

## What this creates

| Resource | Purpose |
|---|---|
| GitHub OIDC provider | Tells AWS to trust tokens from `token.actions.githubusercontent.com` |
| `team-charlie-terraform-plan` | Read-only role for pull requests |
| `team-charlie-terraform-apply` | Role that applies changes after a merge to `main` |
| State policies on both roles | What each role may do in the state bucket |

## Who can assume which role

The trust policy checks the GitHub token's `sub` (subject) claim. We use the plain format with no ID numbers.

| Role | Only trusts | In plain words |
|---|---|---|
| Plan | `repo:yassinsuleiman/golden-path:pull_request` | A workflow running on a pull request in this repo |
| Apply | `repo:yassinsuleiman/golden-path:ref:refs/heads/main` | A workflow running on `main` in this repo |

A branch, a fork or another repo cannot assume the apply role. Once branch protection and the apply environment are set (CI-01), a merge also needs a second person's approval.

## What each role can do

| | Plan role | Apply role |
|---|---|---|
| Read AWS | yes (`ReadOnlyAccess`) | yes |
| Read state | yes | yes |
| Write state (`platform/` and `services/`) | **no** | yes |
| Take and release state locks (`.tflock`) | yes | yes |
| Build the VPC and cluster | no | not yet. SEC-05 adds exactly the permissions needed |

The plan role runs code from a PR that nobody has reviewed yet, so it can never change real state. It can only lock.

The state policies match on `*.tfstate` patterns, so a new service needs no policy change. Locks (`.tflock` files) don't match those patterns, which is why the plan role can still lock.

## State

- Bucket: `golden-path-state-673664038538` (created by `terraform/bootstrap`)
- Key: `oidc/terraform.tfstate`
- Locking: S3 lock file (`use_lockfile = true`)

## Files

| File | Purpose |
|---|---|
| `main.tf` | Versions, backend, provider and default tags, the OIDC provider, both roles and their policies, outputs |
| `.terraform.lock.hcl` | Locks the provider version. Commit it |

There is no `variables.tf`. The values are fixed in the code on purpose, so the pipeline can't be pointed at something else with a variable.

## Outputs

| Output | Used by |
|---|---|
| `plan_role_arn` | The plan workflow (CI-03) |
| `apply_role_arn` | The apply workflow (CI-04) |
| `oidc_provider_arn` | To be added in INF-19, for roots that need it later |

## Running it

```bash
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
export AWS_PROFILE=team-charlie
aws sso login --profile team-charlie

cd terraform/oidc
terraform init -reconfigure     # use -reconfigure, NOT -migrate-state
terraform plan
```

Only apply if you have changed this folder and a second person has reviewed the plan. Look for `destroy` lines before you apply. A wrong trust policy can lock the pipeline out.

## Checking the trust

To see exactly what GitHub sends, run the temporary `show-oidc-sub.yml` workflow. It prints the `sub` claim. Delete it when you're done.

```bash
aws iam get-role --role-name team-charlie-terraform-plan --query Role.AssumeRolePolicyDocument
aws iam get-role --role-name team-charlie-terraform-apply --query Role.AssumeRolePolicyDocument
```

## Rules for this folder

1. A person applies this root, never the pipeline.
2. Two people review every change. A trust-policy mistake either blocks the pipeline or lets the wrong code in.
3. Never use `AdministratorAccess` or `*` on `*` for the apply role. SEC-05 lists the exact actions.
4. No access keys anywhere. If a step seems to need one, stop and ask.
5. Keep the `sub` values exact. Don't widen them to `repo:yassinsuleiman/*`.