# Teardown runbook

How to remove the cluster at the end of a working session, and how to prove that nothing is still costing money.

**Why:** the cluster is billed by the hour, even when nobody is using it. The control plane alone is about $0.10 an hour, and the NAT gateway and nodes add to that. We have $200 for the whole project, so the cluster comes down at the end of every session.

**Who:** anyone on the team. Tell the team channel before you start, so nobody is mid-demo.

**Time:** about 20 to 30 minutes, most of it waiting for AWS.

---

## What this removes, and what it keeps

| Removed (the `platform` state) | Kept on purpose |
|---|---|
| VPC, subnets, NAT gateway, Elastic IPs | State bucket and the budget (`bootstrap`) |
| EKS cluster and nodes | GitHub login roles (`oidc`) |
| Cluster and node IAM roles, Pod Identity role | Domain and the Route53 zone |
| | ECR repositories and their images |
| | Anything created by a service folder (queues, buckets) |

Only the `platform` state is destroyed. Never run a destroy in `bootstrap`, `oidc` or a `services/` folder as part of teardown.

---

## Before you start

- [ ] You told the team channel.
- [ ] You have AWS access: `aws sso login --profile team-charlie`, then `export AWS_PROFILE=team-charlie`.
- [ ] You can reach the cluster with `kubectl`. If it times out, your IP has probably changed (see `terraform/platform/README.md`, "API access").

---

## Step 1: Remove what Kubernetes created

Terraform doesn't know about load balancers and disks that Kubernetes made. If they are still there, the VPC can't be deleted and the destroy fails halfway, and they keep billing.

1. See what exists:

   ```bash
   kubectl get svc -A | grep LoadBalancer
   kubectl get pvc -A
   ```

2. Delete the Argo CD apps, so the load balancer and everything installed by Argo is removed. Delete the root app first, because auto-sync would recreate anything you delete by hand:

   ```bash
   kubectl get applications -n argocd
   kubectl delete application <root-app> -n argocd
   ```

3. Wait until the load balancers are gone. Don't continue until this prints `[]`:

   ```bash
   aws elbv2 describe-load-balancers --region eu-west-2 --query "LoadBalancers[].LoadBalancerName"
   ```

4. Delete any volume claims that are left:

   ```bash
   kubectl delete pvc --all -A
   ```

If `kubectl` doesn't work because the cluster is already gone, skip to Step 3 and check for leftovers there.

---

## Step 2: Destroy the platform

Run the destroy through the pipeline, never from a laptop.

1. In GitHub, go to Actions, choose the destroy workflow for `platform`, and press **Run workflow**.
2. Read the plan it posts. It should only list resources from the `platform` state (VPC, cluster, nodes, roles). If it lists anything else, **stop** and ask the team.
3. Approve it, then wait for it to finish (10 to 20 minutes).

> **Open item:** the destroy workflow is not built yet. Until it exists, a destroy from a laptop is allowed **only** with a second person watching the plan, and only in `terraform/platform`. Record who watched in the log below. Remove this note when the workflow exists.

---

## Step 3: Prove nothing is left

Run all of these. Every one should come back empty.

```bash
aws eks list-clusters --region eu-west-2
aws ec2 describe-nat-gateways --region eu-west-2 \
  --filter Name=state,Values=available,pending --query "NatGateways[].NatGatewayId"
aws elbv2 describe-load-balancers --region eu-west-2 --query "LoadBalancers[].LoadBalancerName"
aws ec2 describe-volumes --region eu-west-2 \
  --filters Name=status,Values=available --query "Volumes[].VolumeId"
aws ec2 describe-addresses --region eu-west-2 --query "Addresses[?AssociationId==null].PublicIp"
aws ec2 describe-vpcs --region eu-west-2 \
  --filters Name=tag:Name,Values=linkly --query "Vpcs[].VpcId"
```

If everything is empty, teardown is done. If something is listed, go to "If something goes wrong".

---

## Step 4: Write it down

Add a line to `docs/teardown-log.md` (or comment on the session's ticket):

| Date | Who | Second person | Result |
|---|---|---|---|
| 2026-12-11 | name | name or none | All six checks empty |

The log is the proof that we tore down between sessions.

---

## If something goes wrong

**The destroy stops on the VPC or a subnet** ("has dependencies").
A load balancer, network interface or security group made by Kubernetes is still there.

```bash
aws elbv2 describe-load-balancers --region eu-west-2
aws ec2 describe-network-interfaces --region eu-west-2 \
  --filters Name=description,Values="*ELB*" --query "NetworkInterfaces[].NetworkInterfaceId"
aws ec2 describe-security-groups --region eu-west-2 \
  --query "SecurityGroups[?starts_with(GroupName, 'k8s-')].GroupId"
```

Delete what you find (load balancer first, then the security group), then run the destroy again.

**"Error acquiring the state lock".**
Someone else's run may still be going. Check with the team first. Only if you are sure that nobody is running, use `terraform force-unlock <ID>` in `terraform/platform`.

**A check lists something after a successful destroy.**
Delete it by hand in the console or CLI, then add a line in the log saying what it was and why Terraform didn't remove it, so we can fix the cause.

**A disk (volume) is still listed.**
`describe-volumes` with `status=available` shows volumes that no node is using. Check that it belongs to us (it has a `kubernetes.io/cluster` tag) before you delete it.

---

## Rebuilding

To bring the platform back, merge or run the apply for `platform` through the pipeline. Everything in the "Kept" column is already there, so a rebuild only recreates the VPC, cluster and nodes. Argo CD then reinstalls Traefik, cert-manager and monitoring from Git.