#!/usr/bin/env bash
# Validate the petclinic-service Helm chart for all 8 services in dev and prod:
#   1. helm lint
#   2. helm template (service values + env values)
#   3. kubectl apply --dry-run=client on the rendered output
#   4. assertions on the rendered output (ports, secrets, replicas, HPA, PDB) against the spec
# Usage: scripts/validate-helm.sh [--no-kubectl]
# Needs: helm, kubectl (step 3 needs a reachable cluster for API discovery), jq not required.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHART="$ROOT/helm/petclinic-service"
VALUES="$ROOT/helm-values"
OUT="${HELM_RENDER_DIR:-$(mktemp -d)}"
REGISTRY="000000000000.dkr.ecr.eu-central-1.amazonaws.com"   # dummy account, rendering only
SKIP_KUBECTL=0
[ "${1:-}" = "--no-kubectl" ] && SKIP_KUBECTL=1

SERVICES=(config-server discovery-server api-gateway customers-service visits-service vets-service genai-service admin-server)
ENVS=(dev prod)
declare -A PORT=([config-server]=8888 [discovery-server]=8761 [api-gateway]=8080 [customers-service]=8081
                 [visits-service]=8082 [vets-service]=8083 [genai-service]=8084 [admin-server]=9090)
# prod: replicas / HPA min-max / PDB  (must match k8s/overlays/prod). "-" = not rendered.
declare -A PROD_REPLICAS=([config-server]=2 [discovery-server]=2 [api-gateway]=- [customers-service]=- [visits-service]=- [vets-service]=- [genai-service]=- [admin-server]=1)
declare -A PROD_HPA=([api-gateway]="2 6" [customers-service]="2 4" [visits-service]="2 4" [vets-service]="2 4" [genai-service]="1 3")
declare -A PROD_PDB=([config-server]=1 [discovery-server]=1 [api-gateway]=1 [customers-service]=1 [visits-service]=1 [vets-service]=1)

fail=0
bad() { echo "  FAIL: $*"; fail=$((fail + 1)); }
count_kind() { grep -c "^kind: $2\$" "$1" || true; }

echo "== helm lint"
for env in "${ENVS[@]}"; do
  for svc in "${SERVICES[@]}"; do
    helm lint "$CHART" -f "$VALUES/$svc.yaml" -f "$VALUES/$env.yaml" --set image.registry="$REGISTRY" >"$OUT/lint.log" 2>&1 \
      && echo "  ok   $svc ($env)" || { bad "lint $svc ($env)"; cat "$OUT/lint.log"; }
  done
done

echo "== helm template + assertions"
for env in "${ENVS[@]}"; do
  for svc in "${SERVICES[@]}"; do
    f="$OUT/$svc-$env.yaml"
    if ! helm template "$svc" "$CHART" -f "$VALUES/$svc.yaml" -f "$VALUES/$env.yaml" --set image.registry="$REGISTRY" >"$f" 2>"$OUT/err.log"; then
      bad "template $svc ($env)"; cat "$OUT/err.log"; continue
    fi
    ns="petclinic-$env"
    grep -q "namespace: $ns\$" "$f"                                  || bad "$svc ($env): namespace is not $ns"
    grep -q "containerPort: ${PORT[$svc]}\$" "$f"                    || bad "$svc ($env): containerPort != ${PORT[$svc]}"
    grep -q "port: ${PORT[$svc]}\$" "$f"                             || bad "$svc ($env): service port != ${PORT[$svc]}"
    grep -q "image: $REGISTRY/petclinic-$env/$svc:" "$f"             || bad "$svc ($env): image path"
    # config-server probes /actuator/health (no readiness group); all others use the probe groups
    rp=/actuator/health/readiness; [ "$svc" = config-server ] && rp=/actuator/health
    grep -q "path: $rp\$" "$f"                                       || bad "$svc ($env): readiness probe path $rp"
    grep -q "runAsNonRoot: true" "$f" && grep -q "RuntimeDefault" "$f" || bad "$svc ($env): pod securityContext"
    case "$svc" in
      customers-service|visits-service|vets-service)
        grep -q "name: rds-credentials" "$f" && grep -q "key: username" "$f" && grep -q "key: password" "$f" \
          || bad "$svc ($env): rds-credentials secretKeyRef"
        grep -q "SPRING_PROFILES_ACTIVE" "$f" && grep -q 'value: "docker,mysql"' "$f" || bad "$svc ($env): profiles";;
      genai-service)
        grep -q "name: openai-api-key" "$f" && grep -q "key: OPENAI_API_KEY" "$f" || bad "$svc ($env): openai secretKeyRef";;
    esac
    hpa=$(count_kind "$f" HorizontalPodAutoscaler); pdb=$(count_kind "$f" PodDisruptionBudget)
    if [ "$env" = dev ]; then
      [ "$hpa" = 0 ] && [ "$pdb" = 0 ] || bad "$svc (dev): HPA/PDB must not render"
      grep -q "^  replicas: 1\$" "$f" || bad "$svc (dev): replicas != 1"
    else
      if [ -n "${PROD_HPA[$svc]:-}" ]; then
        read -r mn mx <<<"${PROD_HPA[$svc]}"
        [ "$hpa" = 1 ] && grep -q "minReplicas: $mn\$" "$f" && grep -q "maxReplicas: $mx\$" "$f" || bad "$svc (prod): HPA $mn-$mx"
        grep -q "^  replicas:" "$f" && bad "$svc (prod): Deployment must not set replicas when an HPA owns them"
      else
        [ "$hpa" = 0 ] || bad "$svc (prod): unexpected HPA"
        grep -q "^  replicas: ${PROD_REPLICAS[$svc]}\$" "$f" || bad "$svc (prod): replicas != ${PROD_REPLICAS[$svc]}"
      fi
      if [ -n "${PROD_PDB[$svc]:-}" ]; then
        [ "$pdb" = 1 ] && grep -q "minAvailable: ${PROD_PDB[$svc]}\$" "$f" || bad "$svc (prod): PDB minAvailable ${PROD_PDB[$svc]}"
      else
        [ "$pdb" = 0 ] || bad "$svc (prod): unexpected PDB"
      fi
    fi
    echo "  ok   $svc ($env) -> $f"
  done
done

if [ "$SKIP_KUBECTL" = 0 ]; then
  echo "== kubectl apply --dry-run=client"
  for f in "$OUT"/*-dev.yaml "$OUT"/*-prod.yaml; do
    if kubectl apply --dry-run=client -f "$f" >"$OUT/kubectl.log" 2>&1; then echo "  ok   $(basename "$f")"
    else bad "kubectl dry-run $(basename "$f")"; cat "$OUT/kubectl.log"; fi
  done
fi

echo
if [ "$fail" = 0 ]; then echo "ALL CHECKS PASSED (rendered output: $OUT)"; else echo "$fail CHECK(S) FAILED (rendered output: $OUT)"; exit 1; fi
