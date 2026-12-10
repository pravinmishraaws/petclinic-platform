# Kubernetes Manifests

**Last Updated:** 2026-12-11

**Purpose:** Layout of the base manifests and the dev/prod overlays for the 8 Petclinic services (PETPLAT-38 to 47), and how to render and apply them. The Helm chart (E-16) will take over these settings.

## Table of Contents

- [Layout](#layout)
- [Startup order](#startup-order)
- [Procedures](#procedures)

## Layout

| Path | Content |
|------|---------|
| `k8s/base/namespaces.yaml` | `petclinic-dev` and `petclinic-prod` with PSA labels (enforce baseline, warn restricted) |
| `k8s/base/{service}/` | `deployment.yaml`, `service.yaml`, `configmap.yaml`, `serviceaccount.yaml`, `kustomization.yaml` for each of the 8 services |
| `k8s/overlays/dev/` | 1 replica per service, dev ECR repos, dev RDS endpoint, resource quota; also pulls in the ingress and ExternalSecrets |
| `k8s/overlays/prod/` | HA replicas, HPA, PDBs, prod ECR repos, prod RDS endpoint, resource quota; also the prod ingress and ExternalSecrets |

Every Deployment has startup, readiness and liveness probes on `/actuator/health`, requests and limits, a pod and container `securityContext` (non-root UID 1000, `seccompProfile: RuntimeDefault`, all capabilities dropped), and no mounted ServiceAccount token. The resource sizes follow the spec table.

## Startup order

Init containers (`busybox:1.36`, `wget` loops) enforce it:

| Service | Waits for |
|---------|-----------|
| config-server | nothing |
| discovery-server | config-server |
| customers, vets, genai, api-gateway, admin | config-server, discovery-server |
| visits-service | config-server, discovery-server, customers-service (the `visits.pet_id` foreign key needs the `pets` table) |

## Procedures

### Procedure: Render and apply an overlay

**When:** Deploying or updating an environment's workloads.
**Who:** Engineer with cluster access and the ECR images pushed.
**Time:** 5 minutes plus image pull and Spring Boot start-up.

**Steps:**
1. Make sure the namespace and the ESO store exist (`k8s/base/namespaces.yaml`, `scripts/install-external-secrets.sh {env}`).
2. Render with the account ID filled in, check it, then apply. `REPLACE_WITH_SHA` must be set first (CI does this with `kustomize edit set image`; for a manual deploy edit the `images:` tags in the overlay):
   ```bash
   kubectl kustomize k8s/overlays/dev | sed "s/ACCOUNT_ID/$(aws sts get-caller-identity --query Account --output text)/g" | kubectl apply -f -
   ```
   Use `k8s/overlays/prod` for prod.

**Verify:**
- `kubectl get pods -n petclinic-{env}` shows every pod `Running` and `Ready`.
- `kubectl get hpa -n petclinic-prod` shows targets (they read `<unknown>` until Metrics Server is installed, PETPLAT-72).

**Rollback:**
- Re-apply the previous overlay revision. Do not delete prod resources by hand.

## Notes

- The prod RDS endpoint follows the dev pattern; confirm it with `terraform output rds_endpoint` in `terraform/environments/prod` once prod exists.
- `OPENAI_API_KEY` is read with `optional: true`, so `genai-service` can start before the secret exists.
- Network policies from the spec are not part of these stories and are not included yet.
