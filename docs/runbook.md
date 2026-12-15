# Petclinic Platform Runbook

**Last Updated:** 2026-12-15

**Purpose:** Day-to-day operating procedures for the petclinic platform: cluster access, add-on upgrades, container images, and other routine tasks.

## Table of Contents

1. [EKS Cluster Access](#eks-cluster-access)
   - [Procedure: Configure kubectl for an EKS cluster](#procedure-configure-kubectl-for-an-eks-cluster)
   - [Procedure: Grant kubectl access to an IAM user or role](#procedure-grant-kubectl-access-to-an-iam-user-or-role)
   - [Procedure: Revoke kubectl access](#procedure-revoke-kubectl-access)
   - [Procedure: Update the allowed API endpoint IP](#procedure-update-the-allowed-api-endpoint-ip)
2. [EKS Add-ons](#eks-add-ons)
   - [Procedure: Upgrade EKS add-on versions](#procedure-upgrade-eks-add-on-versions)
3. [EKS Versions and Node Scaling](#eks-versions-and-node-scaling)
4. [Container Images (ECR)](#container-images-ecr)
   - [Procedure: Build and push service images](#procedure-build-and-push-service-images)

---

## EKS Cluster Access

Access is managed with EKS access entries in `terraform/modules/eks/access.tf` (PETPLAT-14). The cluster uses authentication mode `API_AND_CONFIG_MAP`. Cluster-creator admin bootstrap is disabled: every admin is an explicit access entry with `AmazonEKSClusterAdminPolicy`.

- The IAM principal that runs `terraform apply` always gets an access entry.
- Extra principals come from `eks_admin_principal_arns` in `terraform/environments/{env}/terraform.tfvars`.
- The public API endpoint only accepts the CIDRs in `eks_endpoint_public_access_cidrs`, a required value in `terraform.tfvars` (`0.0.0.0/0` is rejected). If your IP is not in that list, kubectl times out even with a valid access entry. Terraform itself still works, because it uses the AWS API, not the cluster endpoint.
- Whoever runs `terraform apply` becomes cluster-admin. If CI runs Terraform later, its role gets a permanent admin entry; decide that deliberately.

### Procedure: Configure kubectl for an EKS cluster

**When:** First use of a cluster, or a new workstation
**Who:** Any IAM principal with an access entry on the cluster
**Time:** 2 minutes

**Steps:**
1. Confirm which IAM principal your CLI is using:
   ```bash
   aws sts get-caller-identity
   ```
2. Print the kubeconfig command from Terraform and run it:
   ```bash
   cd terraform/environments/{env}
   terraform output -raw kubeconfig_command
   aws eks update-kubeconfig --name petclinic-{env} --region us-east-1
   ```

**Verify:**
- `kubectl get nodes` lists the nodes as `Ready`.
- `kubectl get pods -n kube-system` shows `coredns`, `kube-proxy`, `aws-node` and `ebs-csi-*` pods running.

**Rollback:**
- Remove the context: `kubectl config delete-context arn:aws:eks:us-east-1:<account-id>:cluster/petclinic-{env}`

### Procedure: Grant kubectl access to an IAM user or role

**When:** A new engineer, CI role or automation needs cluster access
**Who:** Engineer with Terraform apply rights for the environment
**Time:** 10 minutes

**Steps:**
1. Get the principal's ARN. For an SSO or assumed role, use the **role** ARN (`arn:aws:iam::<account-id>:role/<role-name>`), not the `assumed-role/...` session ARN.
   ```bash
   aws iam get-role --role-name <role-name> --query Role.Arn --output text
   aws iam get-user --user-name <user-name> --query User.Arn --output text
   ```
2. Add the ARN to `terraform/environments/{env}/terraform.tfvars`:
   ```hcl
   eks_admin_principal_arns = ["arn:aws:iam::<account-id>:role/<role-name>"]
   ```
3. If the new principal connects from a different network, add its public IP to `eks_endpoint_public_access_cidrs` as `x.x.x.x/32`.
4. Plan and apply:
   ```bash
   cd terraform/environments/{env}
   terraform plan -out plan.out
   terraform apply plan.out
   ```
   The plan should add one `aws_eks_access_entry` and one `aws_eks_access_policy_association`.

**Verify:**
- `aws eks list-access-entries --cluster-name petclinic-{env} --region us-east-1` includes the new ARN.
- The new principal runs the configure-kubectl procedure and `kubectl get nodes` succeeds.

**Rollback:**
- Remove the ARN from `eks_admin_principal_arns`, then plan and apply.

> Non-admin access: `AmazonEKSClusterAdminPolicy` is the only policy managed today. For namespace-scoped access (for example `AmazonEKSEditPolicy` on `petclinic-dev`), add a separate `aws_eks_access_policy_association` with `access_scope { type = "namespace", namespaces = [...] }` in `terraform/modules/eks/access.tf`.

### Procedure: Revoke kubectl access

**When:** An engineer leaves, or a role is retired
**Who:** Engineer with Terraform apply rights for the environment
**Time:** 5 minutes

**Steps:**
1. Remove the ARN from `eks_admin_principal_arns` in `terraform/environments/{env}/terraform.tfvars`.
2. Plan and apply:
   ```bash
   cd terraform/environments/{env}
   terraform plan -out plan.out
   terraform apply plan.out
   ```

**Verify:**
- `aws eks list-access-entries --cluster-name petclinic-{env} --region us-east-1` no longer lists the ARN.

**Rollback:**
- Add the ARN back, then plan and apply.

### Procedure: Update the allowed API endpoint IP

**When:** kubectl times out after your public IP changed (new network, ISP reassignment)
**Who:** Engineer with Terraform apply rights for the environment
**Time:** 5–10 minutes (the endpoint update takes a few minutes)

**Steps:**
1. Get your current public IP:
   ```bash
   curl -s https://checkip.amazonaws.com
   ```
2. Set it in `terraform/environments/{env}/terraform.tfvars`:
   ```hcl
   eks_endpoint_public_access_cidrs = ["<your-ip>/32"]
   ```
3. Plan and apply:
   ```bash
   cd terraform/environments/{env}
   terraform plan -out plan.out
   terraform apply plan.out
   ```
   The plan should show an in-place update to `aws_eks_cluster.main` only.

**Verify:**
- `kubectl get nodes` responds.

**Rollback:**
- Put the previous CIDR back, then plan and apply.

---

## EKS Add-ons

`coredns`, `kube-proxy`, `vpc-cni` and `aws-ebs-csi-driver` are EKS managed add-ons in `terraform/modules/eks/addons.tf` (PETPLAT-84). Versions are pinned in the `addon_versions` variable in `terraform/modules/eks/variables.tf`, and must be compatible with `cluster_version` in the same file. Conflict resolution is `OVERWRITE` on create, which adopts the copies EKS installs with a new cluster, and `PRESERVE` on update, so an upgrade keeps settings changed in the cluster.

### Procedure: Upgrade EKS add-on versions

**When:** A new add-on build is published, a CVE fix is needed, or after a Kubernetes version upgrade
**Who:** Engineer with Terraform apply rights for the environment
**Time:** 20–30 minutes per environment

**Steps:**
1. Find the cluster's Kubernetes version:
   ```bash
   aws eks describe-cluster --name petclinic-{env} --region us-east-1 --query cluster.version --output text
   ```
2. List compatible versions for each add-on. `True` marks the EKS default for that Kubernetes version:
   ```bash
   for a in coredns kube-proxy vpc-cni aws-ebs-csi-driver; do
     echo "== $a"
     aws eks describe-addon-versions --region us-east-1 --addon-name "$a" --kubernetes-version <k8s-version> \
       --query 'addons[0].addonVersions[].[addonVersion,compatibilities[0].defaultVersion]' --output text | head -5
   done
   ```
3. Read the release notes for any version you move to. Upgrade `vpc-cni` one minor version at a time.
4. Update the defaults in `addon_versions` in `terraform/modules/eks/variables.tf`. Dev and prod share this file, so the change reaches prod the next time prod is planned; apply dev first and only plan prod after dev is verified.
5. Plan and apply dev first:
   ```bash
   cd terraform/environments/dev
   terraform plan -out plan.out
   terraform apply plan.out
   ```
   The plan should show only in-place updates to `aws_eks_addon` resources.
6. Run the checks below in dev, then repeat steps 5–6 for prod (prod uses manual approval).

**Verify:**
- `aws eks describe-addon --cluster-name petclinic-{env} --addon-name <addon> --region us-east-1 --query 'addon.[addonVersion,status]' --output text` shows the new version and `ACTIVE`.
- `kubectl get pods -n kube-system` shows all add-on pods `Running`.
- `kubectl get nodes` shows all nodes `Ready`.

**Rollback:**
- Set the previous version back in `addon_versions`, then plan and apply.
- If EKS rejects the downgrade, fix forward to another compatible version instead. This is why every upgrade goes to dev first.

---

## EKS Versions and Node Scaling

- **Kubernetes version:** `cluster_version` in `terraform/modules/eks/variables.tf` (1.37; the spec's 1.29 is no longer offered by EKS). The node group follows the control plane version.
- **Support policy:** the cluster uses `upgrade_policy = STANDARD`. When 1.37 leaves standard support on 2027-11-30, EKS upgrades the control plane automatically rather than billing extended support. Upgrade deliberately before that date: raise `cluster_version` one minor version, update `addon_versions` to match (see the add-on procedure), then plan and apply dev before prod. After an automatic upgrade, Terraform would try to set the old version back, so update `cluster_version` first.
- **Node scaling:** `min_size`, `max_size` and `desired_size` are applied when the node group is created, then ignored by Terraform. `scripts/stop-env.sh` and `scripts/start-env.sh` own scaling afterwards. To resize on purpose:
  ```bash
  aws eks update-nodegroup-config --cluster-name petclinic-{env} --nodegroup-name petclinic-{env}-nodes \
    --scaling-config minSize=2,maxSize=4,desiredSize=2 --region us-east-1
  ```

---

## Container Images (ECR)

Each service has a private repository, `petclinic-{env}/{service}`, created by `terraform/modules/ecr/` (PETPLAT-18 to 20). EKS nodes are ARM (Graviton), so every image must be built for `linux/arm64`.

- **Tags:** can be overwritten in dev, never in prod. `latest` is not used.
- **Clean-up:** ECR keeps the last 10 tagged images per repository and deletes untagged ones after 7 days. You can only roll back to a release that is still among those 10.

### Procedure: Build and push service images

**When:** First deployment, or a manual build while CI is not available (PETPLAT-85)
**Who:** Engineer with ECR push rights, and Docker with buildx running
**Time:** Depends on the machine. On Intel/AMD, part of the image build runs under ARM emulation.

The script needs the application repo next to this one, or its path in `APP_REPO`. It builds the last commit from a temporary copy and does not change the application repo. No local Java is needed.

**Steps:**
1. On Linux with an Intel/AMD processor, check that ARM emulation works. It should print `aarch64`:
   ```bash
   docker run --rm --platform linux/arm64 eclipse-temurin:17 uname -m
   ```
2. Optional: build all 8 images without pushing them:
   ```bash
   ./scripts/build-push.sh {env} v1.0.0 --no-push
   ```
3. Build and push. The script logs in to ECR first:
   ```bash
   ./scripts/build-push.sh {env} v1.0.0
   ```
   To build one service only, add `--service`, for example `--service api-gateway`.

To log Docker in to ECR without building anything, run `./scripts/ecr-login.sh`.

**Verify:**
- Every repository lists the new tag:
  ```bash
  for s in config-server discovery-server api-gateway customers-service visits-service vets-service genai-service admin-server; do
    aws ecr describe-images --region us-east-1 --repository-name petclinic-{env}/$s \
      --query 'imageDetails[?imageTags].[repositoryName,imageTags[0],imagePushedAt]' --output text
  done
  ```

**Rollback:**
- Deploy the previous tag. To remove a bad image:
  ```bash
  aws ecr batch-delete-image --region us-east-1 --repository-name petclinic-{env}/<service> --image-ids imageTag=<tag>
  ```
