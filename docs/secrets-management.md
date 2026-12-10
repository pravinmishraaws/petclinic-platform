# Secrets Management

**Last Updated:** 2026-12-11

**Purpose:** How application secrets flow from AWS Secrets Manager into Kubernetes, and how to add or change one. Covers PETPLAT-33 to PETPLAT-37.

## Table of Contents

- [How it works](#how-it-works)
- [Procedures](#procedures)
  - [Install External Secrets Operator](#procedure-install-external-secrets-operator)
  - [Set the OpenAI API key](#procedure-set-the-openai-api-key)
  - [Add a new secret](#procedure-add-a-new-secret)
  - [Verify a sync](#procedure-verify-a-sync)

## How it works

```
Terraform ──creates──> AWS Secrets Manager  petclinic/{env}/...
                              │  (read-only, IRSA role petclinic-{env}-eso-role)
External Secrets Operator ────┘
   ClusterSecretStore aws-secrets-manager  (ServiceAccount external-secrets/external-secrets-sa)
        │
        └── ExternalSecret (namespace petclinic-{env}) ──> Kubernetes Secret
```

| Secret in Secrets Manager | Created by | K8s Secret | Keys |
|---------------------------|------------|------------|------|
| `petclinic/{env}/rds-credentials` (JSON) | `terraform/modules/rds/` | `rds-credentials` | `username`, `password` |
| `petclinic/{env}/openai-api-key` | `terraform/modules/secrets/` | `openai-api-key` | `OPENAI_API_KEY` |
| `petclinic/{env}/config-server/git-username` (optional) | `terraform/modules/secrets/` | none yet | - |
| `petclinic/{env}/config-server/git-password` (optional) | `terraform/modules/secrets/` | none yet | - |

Manifests: `k8s/base/external-secrets/` (dev defaults), `k8s/overlays/prod/external-secrets/` (prod keys and namespace), `k8s/base/external-secrets/bootstrap/` (ServiceAccount and ClusterSecretStore). The ESO role is defined in `terraform/modules/eks/` and limited to `petclinic/{env}/*` in that cluster's account and region.

## Procedures

### Procedure: Install External Secrets Operator

**When:** New cluster, after `terraform apply` created the `petclinic-{env}-eso-role` role.
**Who:** Engineer with cluster-admin and Helm, kubectl, Terraform installed.
**Time:** About 3 minutes.

**Steps:**
1. Install the operator, ServiceAccount and ClusterSecretStore. The script also annotates `external-secrets-sa` with the IRSA role ARN from `terraform output eks_eso_role_arn` (the committed `service-account.yaml` intentionally has no annotation):
   ```bash
   scripts/install-external-secrets.sh dev
   ```
2. Create the namespaces if they do not exist, then the ExternalSecrets:
   ```bash
   kubectl apply -f k8s/base/namespaces.yaml
   kubectl apply -k k8s/base/external-secrets
   ```
   For prod, use `scripts/install-external-secrets.sh prod` and `kubectl apply -k k8s/overlays/prod/external-secrets`.

**Verify:**
- `kubectl get pods -n external-secrets` shows 3 Running pods.
- `kubectl get clustersecretstore aws-secrets-manager` shows `Valid` / `Ready`.

**Rollback:**
- `kubectl delete -k k8s/base/external-secrets` removes the ExternalSecrets and the synced K8s Secrets (`creationPolicy: Owner`). In prod this removes secrets from running pods, so only do it with the owning team's approval.

### Procedure: Set the OpenAI API key

**When:** First deploy of the GenAI service, or key rotation.
**Who:** Engineer with Terraform access to the environment.
**Time:** 2 minutes.

**Steps:**
1. Export the key (never write it to a committed file) and apply from the environment directory:
   ```bash
   cd terraform/environments/dev
   export TF_VAR_openai_api_key='<your-key>'
   terraform plan -out plan.out
   terraform apply plan.out
   ```
2. ESO picks up the new value within the 1 hour refresh interval. Force it now:
   ```bash
   kubectl annotate externalsecret openai-api-key -n petclinic-dev force-sync=$(date +%s) --overwrite
   ```

**Verify:**
- `kubectl get externalsecret openai-api-key -n petclinic-dev` shows `SecretSynced`.

**Rollback:**
- Re-apply with the previous key. The value is stored in Terraform state, so the state bucket must stay private and encrypted.

### Procedure: Add a new secret

**When:** A service needs a new credential.
**Who:** Engineer with Terraform access.
**Time:** 15 minutes.

**Steps:**
1. Add an `aws_secretsmanager_secret` and `aws_secretsmanager_secret_version` to `terraform/modules/secrets/main.tf`, named `${local.prefix}/<name>`. Take the value from a sensitive variable and expose the ARN as an output. Pass it through `terraform/environments/{dev,prod}`.
2. Copy `k8s/base/external-secrets/openai-api-key.yaml`, change `metadata.name`, `target.name`, `secretKey` and `remoteRef.key` (`petclinic/dev/<name>`), and add the file to `k8s/base/external-secrets/kustomization.yaml`.
3. Add the matching key patch to `k8s/overlays/prod/external-secrets/kustomization.yaml`.
4. Apply Terraform (saved plan), then `kubectl apply -k k8s/base/external-secrets`.

**Verify:**
- See [Verify a sync](#procedure-verify-a-sync).

**Rollback:**
- Remove the manifest and run `kubectl delete externalsecret <name> -n petclinic-dev`. Remove the Terraform resource and re-apply.

### Procedure: Verify a sync

**When:** After applying or changing any ExternalSecret.
**Who:** Anyone with read access to the cluster.
**Time:** 1 minute.

**Steps:**
1. ```bash
   kubectl get externalsecret -n petclinic-dev
   kubectl get secret rds-credentials openai-api-key -n petclinic-dev
   ```
2. If a sync fails, read the reason:
   ```bash
   kubectl describe externalsecret <name> -n petclinic-dev
   ```

**Verify:**
- Status is `SecretSynced` and the Secret exists with the expected keys.
- A secret with no value (for example no `TF_VAR_openai_api_key` was set, so the secret has no version) makes the ExternalSecret report `ResourceNotFoundException` until a value is applied.
- `AccessDenied` means the IRSA role or ServiceAccount annotation is wrong. `ResourceNotFound` or a missing value means the secret has no value yet (for example no `TF_VAR_openai_api_key` was set).

**Rollback:**
- Not applicable (read-only checks).
