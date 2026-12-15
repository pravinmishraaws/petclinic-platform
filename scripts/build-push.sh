#!/usr/bin/env bash
# Builds the Petclinic service images for linux/arm64 (Graviton nodes) and pushes
# them to ECR (PETPLAT-85). CI takes over once the pipeline exists (E-10).
#
# 1. Clones the application repo's current commit to a temp folder (it is read-only).
# 2. Builds the JARs with Maven in a Java 17 container, so no local JDK is needed.
# 3. Builds each image with docker buildx, then pushes it.
#
# Usage:
#   ./scripts/build-push.sh <dev|prod> <tag> [options]
# Options:
#   --no-push           Build and load into local Docker only; does not contact AWS ECR
#   --service <name>    Build one service only (repeatable)
#   --region <region>   AWS region (default: us-east-1)
# Environment:
#   APP_REPO   Application repo path (default: ../spring-petclinic-microservices)
set -euo pipefail

PLATFORM="linux/arm64"
MAVEN_IMAGE="eclipse-temurin:17-jdk"
REGION="us-east-1"
PUSH=true
SELECTED=""
ALL_SERVICES="config-server discovery-server api-gateway customers-service visits-service vets-service genai-service admin-server"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_REPO="${APP_REPO:-${SCRIPT_DIR}/../../spring-petclinic-microservices}"

usage() { sed -n '9,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
die() { echo "Error: $*" >&2; exit 1; }

# Runtime ports from CLAUDE.md. The pom.xml values are wrong for several services
# (see docs/technical-spec.md#docker-build).
service_port() {
  case "$1" in
    config-server) echo 8888 ;;
    discovery-server) echo 8761 ;;
    api-gateway) echo 8080 ;;
    customers-service) echo 8081 ;;
    visits-service) echo 8082 ;;
    vets-service) echo 8083 ;;
    genai-service) echo 8084 ;;
    admin-server) echo 9090 ;;
    *) return 1 ;;
  esac
}

# --- Arguments ---------------------------------------------------------------

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }
[[ $# -ge 2 ]] || { usage >&2; exit 1; }
ENV="$1"
TAG="$2"
shift 2

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-push) PUSH=false; shift ;;
    --service)
      service_port "${2:-}" >/dev/null || die "unknown service '${2:-}'. Valid: ${ALL_SERVICES}"
      SELECTED="${SELECTED} $2"
      shift 2
      ;;
    --region) [[ -n "${2:-}" ]] || die "--region needs a value"; REGION="$2"; shift 2 ;;
    *) die "unknown argument '$1'" ;;
  esac
done

[[ "${ENV}" == "dev" || "${ENV}" == "prod" ]] || die "environment must be 'dev' or 'prod'"
[[ "${TAG}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || die "invalid image tag '${TAG}'"
[[ "${TAG}" != "latest" ]] || die "'latest' is not allowed; use a version (v1.0.0) or commit SHA"
SERVICES="${SELECTED:-${ALL_SERVICES}}"

for cmd in aws docker git; do
  command -v "${cmd}" >/dev/null || die "'${cmd}' is not installed"
done
docker buildx version >/dev/null 2>&1 || die "docker buildx is not available"
git -C "${APP_REPO}" rev-parse HEAD >/dev/null 2>&1 || die "application repo not found at ${APP_REPO} (set APP_REPO)"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

# --- ECR checks before the slow build ----------------------------------------

TO_BUILD=""
if [[ "${PUSH}" == "true" ]]; then
  for svc in ${SERVICES}; do
    repo="petclinic-${ENV}/${svc}"
    mutability="$(aws ecr describe-repositories --region "${REGION}" --repository-names "${repo}" \
      --query 'repositories[0].imageTagMutability' --output text)" \
      || die "cannot read ECR repository ${repo}. Apply the ecr module first (PETPLAT-20)."
    # Lets an interrupted prod run be repeated: pushed tags cannot be overwritten.
    if [[ "${mutability}" == "IMMUTABLE" ]]; then
      existing="$(aws ecr list-images --region "${REGION}" --repository-name "${repo}" \
        --filter tagStatus=TAGGED --query "imageIds[?imageTag=='${TAG}'].imageTag" --output text)"
      if [[ -n "${existing}" ]]; then
        echo "Skipping ${repo}:${TAG}, already pushed and immutable."
        continue
      fi
    fi
    TO_BUILD="${TO_BUILD} ${svc}"
  done
  [[ -n "${TO_BUILD}" ]] || { echo "Nothing to do."; exit 0; }
  "${SCRIPT_DIR}/ecr-login.sh" --region "${REGION}"
else
  TO_BUILD="${SERVICES}"
fi

# --- Build the JARs ----------------------------------------------------------

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

git clone --quiet --no-hardlinks "${APP_REPO}" "${WORK_DIR}/app"
COMMIT="$(git -C "${WORK_DIR}/app" rev-parse HEAD)"
echo "Application commit: ${COMMIT}"
[[ -z "$(git -C "${APP_REPO}" status --porcelain)" ]] \
  || echo "Warning: uncommitted changes in ${APP_REPO} are not included." >&2

modules=""
for svc in ${TO_BUILD}; do
  modules="${modules:+${modules},}spring-petclinic-${svc}"
done

# Tests belong to the application's own CI; this step only packages the JARs.
# ~/.m2 is shared so that later runs do not download the dependencies again.
mkdir -p "${HOME}/.m2"
echo "Building JARs with Maven (Java 17 container)..."
docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp -e MAVEN_USER_HOME=/m2 \
  -v "${WORK_DIR}/app:/app" -v "${HOME}/.m2:/m2" -w /app \
  "${MAVEN_IMAGE}" \
  ./mvnw --batch-mode --no-transfer-progress -Dmaven.repo.local=/m2/repository \
  clean package -DskipTests -pl "${modules}" -am

# --- Build and push the images -----------------------------------------------

if [[ "${PUSH}" == "true" ]]; then OUTPUT="--push"; else OUTPUT="--load"; fi

for svc in ${TO_BUILD}; do
  image="${REGISTRY}/petclinic-${ENV}/${svc}:${TAG}"
  target_dir="${WORK_DIR}/app/spring-petclinic-${svc}/target"

  jars=("${target_dir}/spring-petclinic-${svc}"-*.jar)
  [[ ${#jars[@]} -eq 1 && -f "${jars[0]}" ]] || die "expected exactly one JAR in ${target_dir}"

  echo "Building ${image} (${PLATFORM})..."
  # Attestations are off so the tag points straight at the image. With them on,
  # buildx pushes an image index plus untagged manifests.
  docker buildx build \
    --platform "${PLATFORM}" \
    --provenance=false --sbom=false \
    --build-arg "ARTIFACT_NAME=$(basename "${jars[0]}" .jar)" \
    --build-arg "EXPOSED_PORT=$(service_port "${svc}")" \
    --label "org.opencontainers.image.revision=${COMMIT}" \
    --label "org.opencontainers.image.version=${TAG}" \
    --file "${WORK_DIR}/app/docker/Dockerfile" \
    --tag "${image}" \
    "${OUTPUT}" \
    "${target_dir}"

  if [[ "${PUSH}" == "true" ]]; then
    arch="$(docker buildx imagetools inspect "${image}" --format '{{.Image.OS}}/{{.Image.Architecture}}')"
  else
    arch="$(docker image inspect "${image}" --format '{{.Os}}/{{.Architecture}}')"
  fi
  [[ "${arch}" == "${PLATFORM}" ]] || die "${image} is ${arch}, expected ${PLATFORM}"
done

echo ""
if [[ "${PUSH}" == "true" ]]; then echo "Pushed (${PLATFORM}):"; else echo "Built locally, not pushed (${PLATFORM}):"; fi
for svc in ${TO_BUILD}; do
  echo "  ${REGISTRY}/petclinic-${ENV}/${svc}:${TAG}"
done
