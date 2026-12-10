# terraform/platform
 
The shared infrastructure that every Linkly service runs on: the network (VPC), the EKS cluster, the IAM roles, and the Pod Identity setup.
 
**Who applies it:** the pipeline, never a person. A person opens a PR, the pipeline posts the plan, a second person approves, and the pipeline applies on merge.
 
**Status:** plan works (38 resources to add). Not applied yet. The cluster is applied only through the pipeline, after the teardown script (INF-13), the verify script (INF-14) and the budget alert (SEC-06) exist. The first apply is INF-15.
 
---
 
## What this creates
 
| Part | Module | What you get |
|---|---|---|
| Network | `../modules/vpc` | One VPC, 3 public and 3 private subnets across 3 AZs, an internet gateway, and a NAT gateway for outbound traffic |
| IAM | `../modules/iam` | Cluster role and node role (including the VPC CNI policy) |
| Cluster | `../modules/eks` | EKS cluster, managed node group, the Pod Identity agent add-on, and admin access entries |
| Pod Identity | `../modules/pod-identity` | A reusable role for a service account, inside a permissions boundary |
 
The modules have no state of their own. This folder is the only place their state lives.
 
## Files
 
| File | Purpose |
|---|---|
| `provider.tf` | Terraform and provider versions, the S3 backend, default tags, the allowed account |
| `main.tf` | Calls the four modules and connects them |
| `variables.tf` | Every input and what it means, including the mandatory tags |
| `terraform.tfvars` | The values for this deployment (committed, no secrets) |
| `outputs.tf` | Values other things need (cluster name, endpoint, role ARNs) |
| `.terraform.lock.hcl` | Locks the provider versions. Commit it |
 
## Versions
 
- Terraform `>= 1.15.0`
- AWS provider `~> 6.75`. The lock file pins the exact version, so everyone gets the same one.
 
These match `bootstrap` and `oidc`. Change all three together, never one.
 
## State
 
- Bucket: `golden-path-state-673664038538` (created by `terraform/bootstrap`)
- Key: `platform/terraform.tfstate`
- Locking: S3 lock file (`use_lockfile = true`). There is no DynamoDB table.
- Dev and prod share this one cluster, so there is one state key and no `dev/` or `prod/` folder here.
 
## Tags
 
Every resource gets four tags from the `default_tags` variable: `Team`, `Service`, `Environment` and `CostCentre`. The current values are `platform`, `platform`, `shared` and `engineering`.
 
A validation rule stops a plan if any of the four is empty. The same values are used in `bootstrap` and `oidc`. If you change one, change it in all three roots. See `docs/TAGGING.md`.
 
## Running it
 
Everything below is for **plan only** on your laptop. Do not apply from here.
 
```bash
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
export AWS_PROFILE=team-charlie
aws sso login --profile team-charlie
 
cd terraform/platform
terraform init -reconfigure   # use -reconfigure, NOT -migrate-state
terraform validate
terraform plan
```
 
Expected result today: `Plan: 38 to add, 0 to change, 0 to destroy.`
 
If the number is different, one of your `terraform.tfvars` values doesn't match what the team agreed. Check it before you go further.
 
## Inputs you will most likely change
 
| Variable | What it does |
|---|---|
| `cluster_name` | Must be `linkly-platform`. The permissions-boundary module uses the same name |
| `admin_principal_arns` | Who gets cluster admin. Use the SSO role ARN **without** the `aws-reserved/sso.amazonaws.com/eu-west-2/` part |
| `public_access_cidrs` | Who can reach the Kubernetes API from the internet. Never leave this as `0.0.0.0/0` |
| `instance_types`, `capacity_type`, `desired_size`, `min_size`, `max_size` | Node size, on-demand or spot, and how many. These drive most of the bill |
| `cluster_version` | Kubernetes version. Check that it is still in standard support before you change it |
| `default_tags` | The four mandatory tags. All four must be non-empty |
 
## Rules for this folder
 
1. Never `terraform apply` from a laptop. Open a PR.
2. Keep PRs small. Don't mix a `terraform.tfvars` change with unrelated work.
3. No secrets in any file here. The pipeline logs in with OIDC, so there are no keys to store.
4. Tag values live in `default_tags` only. Don't hard-code a tag in a module.
 
## Known gaps (we know about these)
 
- **API endpoint:** the Kubernetes API is public and limited by IP for now.
- **Node size:** two `t3.medium` nodes may run out of pod space once Argo CD, Traefik, cert-manager and monitoring are all installed.
- **Pod Identity policies:** the module accepts any policy ARN. We want it to take only the approved inline policies.
 
## Teardown
 
The teardown script and verify script are not built yet. Until both exist, nothing here should be applied.
