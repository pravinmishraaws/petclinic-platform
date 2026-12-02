#!/usr/bin/env bash
set -euo pipefail

#
# build-push.sh — Build the 8 Petclinic images for linux/arm64 and push them to ECR
#
# Maven builds the JARs only (no buildDocker profile). Each image is then built with
# `docker buildx build --platform linux/arm64` from the application repo's docker/Dockerfile,
# so the images run on the Graviton (t4g) EKS nodes even when built on an x86 host.
# See docs/technical-spec.md#docker-build and #ecr-container-registry
#
# Requirements: Java 17 (for ./mvnw), docker with buildx, aws CLI, ECR repos already created.
# On x86 hosts, arm64 emulation needs QEMU (Docker Desktop includes it; on Linux run
#   docker run --privileged --rm tonistiigi/binfmt --install arm64).
#
# Usage:
#   ./scripts/build-push.sh                                  # dev, tag v1.0.0, all 8 services
#   ./scripts/build-push.sh --tag a1b2c3d --env dev
#   ./scripts/build-push.sh --services api-gateway,vets-service --skip-build
#   ./scripts/build-push.sh --app-repo /path/to/spring-petclinic-microservices
#

ENVIRONMENT="dev"
REGION="eu-central-1"
TAG="v1.0.0"
SERVICES="config-server,discovery-server,api-gateway,customers-service,visits-service,vets-service,genai-service,admin-server"
SKIP_BUILD="false"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_REPO="${SCRIPT_DIR}/../../spring-petclinic-microservices"

usage() {
  cat <<EOF
Usage: $0 [options]
  --env <dev|prod>        Target environment / ECR namespace (default: dev)
  --tag <tag>             Image tag; never 'latest' (default: v1.0.0, CI uses the short commit SHA)
  --services <a,b,...>    Comma-separated subset of services (default: all 8)
  --app-repo <path>       Path to the application repo (default: ../spring-petclinic-microservices)
  --region <region>       AWS region (default: eu-central-1)
  --skip-build            Reuse existing JARs in <service>/target instead of running Maven
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)        [[ $# -ge 2 ]] || usage; ENVIRONMENT="$2"; shift 2 ;;
    --tag)        [[ $# -ge 2 ]] || usage; TAG="$2"; shift 2 ;;
    --services)   [[ $# -ge 2 ]] || usage; SERVICES="$2"; shift 2 ;;
    --app-repo)   [[ $# -ge 2 ]] || usage; APP_REPO="$2"; shift 2 ;;
    --region)     [[ $# -ge 2 ]] || usage; REGION="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD="true"; shift ;;
    -h|--help)    usage ;;
    *) echo "Unknown argument: $1"; usage ;;
  esac
done

[[ "${ENVIRONMENT}" == "dev" || "${ENVIRONMENT}" == "prod" ]] || { echo "ERROR: --env must be dev or prod" >&2; exit 1; }
[[ "${TAG}" != "latest" ]] || { echo "ERROR: the 'latest' tag is not allowed; use a version or commit SHA" >&2; exit 1; }
[[ -d "${APP_REPO}" ]] || { echo "ERROR: application repo not found at ${APP_REPO} (use --app-repo)" >&2; exit 1; }
APP_REPO="$(cd "${APP_REPO}" && pwd)"
[[ -f "${APP_REPO}/docker/Dockerfile" ]] || { echo "ERROR: ${APP_REPO}/docker/Dockerfile not found" >&2; exit 1; }

for cmd in aws docker; do
  command -v "${cmd}" >/dev/null 2>&1 || { echo "ERROR: '${cmd}' is not installed or not on PATH" >&2; exit 1; }
done
docker buildx version >/dev/null 2>&1 || { echo "ERROR: docker buildx is not available" >&2; exit 1; }

# Runtime port per service (docs/technical-spec.md service inventory). The pom.xml
# docker.image.exposed.port values are wrong for several services, so they are not used.
port_for() {
  case "$1" in
    config-server)     echo 8888 ;;
    discovery-server)  echo 8761 ;;
    api-gateway)       echo 8080 ;;
    customers-service) echo 8081 ;;
    visits-service)    echo 8082 ;;
    vets-service)      echo 8083 ;;
    genai-service)     echo 8084 ;;
    admin-server)      echo 9090 ;;
    *) echo "" ;;
  esac
}

IFS=',' read -r -a SERVICE_LIST <<< "${SERVICES}"
for svc in "${SERVICE_LIST[@]}"; do
  [[ -n "$(port_for "${svc}")" ]] || { echo "ERROR: unknown service '${svc}'" >&2; exit 1; }
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

echo "Account:     ${ACCOUNT_ID}"
echo "Registry:    ${REGISTRY}"
echo "Environment: ${ENVIRONMENT}"
echo "Tag:         ${TAG}"
echo "Platform:    linux/arm64"
echo "Services:    ${SERVICES}"
echo ""

# --- 1. Build the JARs with Maven (no Docker involved) -------------------------
if [[ "${SKIP_BUILD}" == "false" ]]; then
  echo "[maven] building JARs"
  MODULES=""
  for svc in "${SERVICE_LIST[@]}"; do MODULES="${MODULES:+${MODULES},}spring-petclinic-${svc}"; done
  (cd "${APP_REPO}" && ./mvnw -B clean package -DskipTests -pl "${MODULES}" -am)
else
  echo "[maven] skipped (--skip-build)"
fi

# --- 2. Log in to ECR ----------------------------------------------------------
"${SCRIPT_DIR}/ecr-login.sh" --region "${REGION}"

# --- 3. buildx: build arm64 image and push, one service at a time --------------
# A dedicated builder is used so the build does not depend on the default docker driver.
BUILDER="petclinic-builder"
docker buildx inspect "${BUILDER}" >/dev/null 2>&1 || docker buildx create --name "${BUILDER}" --driver docker-container >/dev/null

STAGING="$(mktemp -d)"
trap 'rm -rf "${STAGING}"' EXIT

PUSHED=()
for svc in "${SERVICE_LIST[@]}"; do
  module="spring-petclinic-${svc}"
  jar=""
  for candidate in "${APP_REPO}/${module}/target/${module}"-*.jar; do
    [[ -e "${candidate}" ]] || continue
    [[ "${candidate}" == *.original ]] && continue
    jar="${candidate}"
    break
  done
  [[ -n "${jar}" ]] || { echo "ERROR: no JAR found in ${APP_REPO}/${module}/target (run without --skip-build)" >&2; exit 1; }

  artifact="$(basename "${jar}" .jar)"
  image="${REGISTRY}/petclinic-${ENVIRONMENT}/${svc}:${TAG}"

  # The Dockerfile copies ${ARTIFACT_NAME}.jar from the build context root.
  ctx="${STAGING}/${svc}"
  mkdir -p "${ctx}"
  cp "${jar}" "${ctx}/${artifact}.jar"

  echo ""
  echo "[buildx] ${svc} -> ${image}"
  docker buildx build \
    --builder "${BUILDER}" \
    --platform linux/arm64 \
    --file "${APP_REPO}/docker/Dockerfile" \
    --build-arg "ARTIFACT_NAME=${artifact}" \
    --build-arg "EXPOSED_PORT=$(port_for "${svc}")" \
    --tag "${image}" \
    --provenance=false \
    --push \
    "${ctx}"
  PUSHED+=("${image}")
done

echo ""
echo "Pushed ${#PUSHED[@]} image(s):"
printf '  %s\n' "${PUSHED[@]}"
