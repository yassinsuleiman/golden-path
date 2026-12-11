# Verify the account is clean

A fixed list of checks that proves nothing is still billing after a teardown. Run it at the end of every teardown (see [`teardown.md`](teardown.md)), and any time you want to be sure that a cluster isn't running.

**Who:** anyone on the team. It only reads, and changes nothing.

**Time:** about 5 minutes.

---

## What is kept on purpose (not a leak)

These stay after a teardown, so they are not reported as problems. Keep this table in step with the one in `teardown.md`.

| Kept | Where it comes from |
|---|---|
| State bucket and the budget | `terraform/bootstrap` |
| GitHub login roles (OIDC provider, plan and apply roles) | `terraform/oidc` |
| Domain and the Route53 zone | domain ticket |
| ECR repositories and their images | `terraform/services/<name>/` |
| Anything else created by a service folder (queues, buckets) | `terraform/services/<name>/` |

If a check lists something from this table, it is not a leak. Check that it really belongs there before you ignore it.

---

## The eight checks

Run all eight. Every one should come back empty.

1. EKS clusters:

   ```bash
   aws eks list-clusters --region eu-west-2
   ```

2. NAT gateways:

   ```bash
   aws ec2 describe-nat-gateways --region eu-west-2 \
     --filter Name=state,Values=available,pending --query "NatGateways[].NatGatewayId"
   ```

3. Load balancers:

   ```bash
   aws elbv2 describe-load-balancers --region eu-west-2 --query "LoadBalancers[].LoadBalancerName"
   ```

4. Disks (EBS volumes) that nothing uses:

   ```bash
   aws ec2 describe-volumes --region eu-west-2 \
     --filters Name=status,Values=available --query "Volumes[].VolumeId"
   ```

5. Elastic IPs that nothing uses:

   ```bash
   aws ec2 describe-addresses --region eu-west-2 --query "Addresses[?AssociationId==null].PublicIp"
   ```

6. The VPC:

   ```bash
   aws ec2 describe-vpcs --region eu-west-2 \
     --filters Name=tag:Name,Values=linkly --query "Vpcs[].VpcId"
   ```

7. Network interfaces that nothing uses:

   ```bash
   aws ec2 describe-network-interfaces --region eu-west-2 \
     --filters Name=status,Values=available --query "NetworkInterfaces[].NetworkInterfaceId"
   ```

8. EKS log groups left behind (they outlive a deleted cluster and charge for stored data):

   ```bash
   aws logs describe-log-groups --region eu-west-2 \
     --log-group-name-prefix /aws/eks --query "logGroups[].logGroupName"
   ```

If all eight are empty, nothing is billing. If something is listed, see "If something goes wrong" in [`teardown.md`](teardown.md).