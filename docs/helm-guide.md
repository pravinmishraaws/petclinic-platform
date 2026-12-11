# Helm Guide

**Last Updated:** 2026-12-11
**Purpose:** How the generic Helm chart and the values files fit together, and how to deploy, change and extend services with them (PETPLAT-107 to PETPLAT-111).

## Table of Contents

1. [Layout](#layout)
2. [Values merge order](#values-merge-order)
3. [Deploy a service manually](#deploy-a-service-manually)
4. [Common changes](#common-changes)
5. [Add a new service](#add-a-new-service)
6. [Validation](#validation)
7. [ArgoCD (E-17)](#argocd-e-17)

One generic chart, `helm/petclinic-service/`, deploys all 8 Petclinic services. What differs per service and per environment lives in `helm-values/`. The chart renders the same resources as `k8s/base` + `k8s/overlays` (Deployment, Service, ConfigMap, ServiceAccount, and in prod HPA and PDB). See [Helm Charts](./technical-spec.md#helm-charts) and ADR-0007.

## Layout

```
helm/petclinic-service/
├── Chart.yaml
├── values.yaml                # defaults common to every service
└── templates/
    ├── _helpers.tpl           # labels, selector, image, probe, effective-values helpers
    ├── deployment.yaml        # init containers (waitFor), probes, securityContext, env
    ├── service.yaml           # ClusterIP, port name http
    ├── configmap.yaml         # `config` map, values pass through tpl
    ├── serviceaccount.yaml    # automountServiceAccountToken: false, optional IRSA annotation
    ├── hpa.yaml               # only if autoscaling.enabled
    └── pdb.yaml               # only if podDisruptionBudget.enabled
helm-values/
├── <service>.yaml  (x8)       # port, image name/tag, config, secrets, waitFor, prod tuning
├── dev.yaml                   # environment: dev, namespace, ECR project, RDS endpoint
└── prod.yaml                  # same for prod
```

## Values merge order

`values.yaml` < `helm-values/<service>.yaml` < `helm-values/<env>.yaml` (later `-f` wins; `--set` beats all).

Prod differs **per service** (replicas, HPA bounds, PDB), so those settings sit in the service file under `environments.prod`. The env file sets `environment: prod`, and the chart merges `environments.<environment>` over the top-level values (see `petclinic.values` in `_helpers.tpl`). Constraint: because of how Sprig `mergeOverwrite` works, an environment block can switch things on or set non-zero numbers, but cannot set a value to `false`/`0`/empty over a non-empty default.

| Service | Port | Prod replicas | Prod HPA (min-max @70% CPU) | Prod PDB |
|---|---|---|---|---|
| config-server | 8888 | 2 | none | minAvailable 1 |
| discovery-server | 8761 | 2 | none | minAvailable 1 |
| api-gateway | 8080 | 2 (HPA) | 2-6 | minAvailable 1 |
| customers-service | 8081 | 2 (HPA) | 2-4 | minAvailable 1 |
| visits-service | 8082 | 2 (HPA) | 2-4 | minAvailable 1 |
| vets-service | 8083 | 2 (HPA) | 2-4 | minAvailable 1 |
| genai-service | 8084 | 1 (HPA) | 1-3 | none |
| admin-server | 9090 | 1 | none | none |

Dev: 1 replica, no HPA, no PDB (chart defaults).

When an HPA is enabled the Deployment omits `spec.replicas`, so Helm/ArgoCD syncs do not reset the replica count the HPA has chosen. The HPA needs Metrics Server (PETPLAT-72).

## Deploy a service manually

```bash
# Image registry is a placeholder in the chart: supply your account's ECR registry.
REGISTRY="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.eu-central-1.amazonaws.com"

helm upgrade --install customers-service helm/petclinic-service/ \
  -n petclinic-dev \
  -f helm-values/customers-service.yaml \
  -f helm-values/dev.yaml \
  --set image.registry="$REGISTRY" \
  --set image.tag=<tag>
```

Preview without touching the cluster: `helm template customers-service helm/petclinic-service -f helm-values/customers-service.yaml -f helm-values/dev.yaml`.

Prerequisites outside the chart (not Helm-managed, still in `k8s/`): namespaces (`k8s/base/namespaces.yaml`), the Ingress (`k8s/base/ingress`), and the ExternalSecrets that create `rds-credentials` and `openai-api-key` (`k8s/base/external-secrets`). Secret names and keys referenced by the values files must match those ExternalSecrets.

`-n` must equal the `namespace` in the env file, since resources are created in `.Values.namespace` (falling back to the release namespace when unset).

### Switching an existing Kustomize deployment to Helm

Selectors are unchanged (`app.kubernetes.io/name` only), so Helm can take over the same Deployments. Existing objects were created by `kubectl apply`, so Helm refuses to adopt them. Delete them first (brief downtime in dev), or annotate/label them for adoption (`meta.helm.sh/release-name`, `meta.helm.sh/release-namespace`, `app.kubernetes.io/managed-by: Helm`).

## Common changes

| Change | Where |
|---|---|
| Image tag | `image.tag` in `helm-values/<service>.yaml` (CI updates it) |
| Resources | `resources` in the service file (api-gateway has 200m/1000m) |
| Replicas | dev: `replicaCount`; prod: `environments.prod.replicaCount` (ignored while an HPA is enabled) |
| HPA bounds / target | `environments.prod.autoscaling` in the service file |
| Non-secret env var | `config:` map (rendered into `<service>-config`, injected with envFrom) |
| Secret env var | `env:` entry with `valueFrom.secretKeyRef`. Never put a secret value in a values file |
| Startup dependency | `waitFor:` list of `{name, port}` (busybox init container per entry) |
| Probe path/timings | `probes.startup|readiness|liveness` (config-server overrides to `/actuator/health`) |
| RDS endpoint | `rds.endpoint` in `dev.yaml` / `prod.yaml` (`terraform output rds_endpoint`) |

## Add a new service

1. Create `helm-values/<new-service>.yaml`: `name`, `component`, `image.name`, `image.tag`, `service.port`, `config`, `waitFor`, plus `env` secrets and an `environments.prod` block if needed.
2. Add the service to the `SERVICES`, `PORT` and prod tables in `scripts/validate-helm.sh` and run it.
3. Create the ECR repo (`ecr_repositories` in the Terraform environment) and, for ArgoCD, add an `Application` in `k8s/argocd/applications/{dev,prod}/` that lists `../../helm-values/<new-service>.yaml` then `../../helm-values/<env>.yaml` as `valueFiles` (E-17).

## Validation

```bash
export PATH="$PATH:<helm install dir>"      # winget Helm is not on the Git Bash PATH by default
scripts/validate-helm.sh                    # lint + template + assertions + kubectl dry-run (all 8 x dev/prod)
scripts/validate-helm.sh --no-kubectl       # skip the kubectl step (kubectl dry-run needs a reachable cluster for API discovery)
```

It asserts per service and environment: namespace, ports, image path, probe paths, pod securityContext, RDS and OpenAI secret references, and the prod replica/HPA/PDB table above. Rendered files are kept in the directory it prints (`HELM_RENDER_DIR` to choose).

## ArgoCD (E-17)

ArgoCD points at `helm/petclinic-service` with `valueFiles: ../../helm-values/<service>.yaml, ../../helm-values/<env>.yaml` and destination namespace `petclinic-<env>`. CI commits a new `image.tag` to the service file; dev auto-syncs, prod waits for manual sync. Because the tag lives in the service file, dev and prod currently share it. Promoting different tags per environment needs either an env-specific tag (e.g. `environments.prod.image.tag`) or a per-env copy; decide before wiring `update-image-tags.yml`.
