# EKS module

Last Updated: 2026-12-02

Provisions the EKS cluster, node IAM role, managed node group, OIDC provider (IRSA), kubectl access entries and pinned managed add-ons. Spec: `docs/technical-spec.md#eks-cluster` (PETPLAT-12/13/14/84).

## kubectl access (PETPLAT-14)

Access is declared through EKS access entries (`access_entries` variable). Cluster-creator admin bootstrap is **disabled**, so the deploying principal is added explicitly by the environment root module (`deployer` entry, resolved from `aws_iam_session_context`).

```bash
aws eks update-kubeconfig --name petclinic-{env} --region eu-central-1
kubectl get nodes
```

The `deployer` entry is **cluster-admin**. Once other principals are added, consider scoping or removing it. The key `deployer` is reserved.

### Add another user or role

Add an entry in the environment's `terraform.tfvars` (use an IAM role/user ARN, never an assumed-role session ARN):

```hcl
eks_additional_access_entries = {
  alice = {
    principal_arn = "arn:aws:iam::<account-id>:role/DevOpsEngineer"
  }
  readonly = {
    principal_arn = "arn:aws:iam::<account-id>:role/Auditors"
    policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
    access_scope  = "namespace"
    namespaces    = ["petclinic-dev"]
  }
}
```

Then `terraform plan -out plan.out` and `terraform apply plan.out`.

## Upgrading add-on versions (PETPLAT-84)

Add-on versions are pinned in `addon_versions` (never `latest`). To upgrade:

1. List compatible versions for the cluster version:
   ```bash
   aws eks describe-addon-versions --addon-name coredns --kubernetes-version 1.29 --region eu-central-1 --query 'addons[0].addonVersions[].{v:addonVersion,default:compatibilities[0].defaultVersion}'
   ```
   Repeat for `kube-proxy`, `vpc-cni`, `aws-ebs-csi-driver`.
2. Update the versions in `addon_versions` (module default, or override in the environment).
3. Upgrade **dev** first: `terraform plan -out plan.out`, review, `terraform apply plan.out`.
4. Verify: `kubectl get pods -n kube-system` and `aws eks describe-addon --cluster-name petclinic-dev --addon-name <name> --query addon.status`.
5. Repeat for prod.

`resolve_conflicts` is `OVERWRITE` (initial setup). After the first apply, consider switching to `PRESERVE` so manual add-on configuration is not overwritten.

## Notes

- Nodes use a launch template: dedicated node SG, encrypted gp3 root volume, IMDSv2 required with hop limit 1 (pods must use IRSA; workloads needing region/VPC ID, such as the AWS Load Balancer Controller, must be given them explicitly).
- Kubernetes secrets are envelope-encrypted with a dedicated KMS key (rotation on).
- `desired_size` is ignored after creation so autoscalers can manage it.
- The default pinned versions target Kubernetes 1.29. Verify that the Kubernetes version and `AL2_ARM_64` AMI type are still available for new clusters in your account before the first apply — AWS retires old versions and AL2 AMIs.
