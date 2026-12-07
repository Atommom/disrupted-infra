#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BACKEND_ROOT="${BACKEND_ROOT:-$SCRIPT_DIR/../disrupted-backend}"

if [ ! -f "${BACKEND_ROOT}/disrupted-backend.csproj" ]; then
  echo "Could not find disrupted-backend project at: ${BACKEND_ROOT}"
  echo "Set BACKEND_ROOT to the disrupted-backend repo path and rerun."
  exit 1
fi

cd "${BACKEND_ROOT}"

GITHUB_USER="${GITHUB_USER:-}"
IMAGE_NAME="${IMAGE_NAME:-disrupted-backend}"
IMAGE_TAG="${IMAGE_TAG:-latest}"

if [ -z "${GITHUB_USER}" ]; then
  echo "Missing GITHUB_USER."
  echo "Usage: GITHUB_USER=<github-username> [IMAGE_NAME=disrupted-backend] [IMAGE_TAG=latest] ../disrupted-infra/deploy.sh"
  exit 1
fi

IMAGE_REF="ghcr.io/${GITHUB_USER}/${IMAGE_NAME}:${IMAGE_TAG}"
BACKEND_DEPLOYMENT="${SCRIPT_DIR}/backend/backend-deployment.yaml"

echo "Building Docker image: ${IMAGE_REF}"
docker build -t "${IMAGE_REF}" .

if [ -n "${GHCR_TOKEN:-}" ]; then
  echo "Logging in to ghcr.io using GHCR_TOKEN..."
  echo "${GHCR_TOKEN}" | docker login ghcr.io -u "${GITHUB_USER}" --password-stdin
else
  echo "GHCR_TOKEN not set; using interactive docker login for ghcr.io..."
  docker login ghcr.io -u "${GITHUB_USER}"
fi

echo "Pushing image: ${IMAGE_REF}"
docker push "${IMAGE_REF}"

if [ -f "${BACKEND_DEPLOYMENT}" ]; then
  TMP_FILE="$(mktemp)"
  awk -v image_ref="${IMAGE_REF}" '
    /^[[:space:]]*image:/ {
      sub(/image:.*/, "image: " image_ref)
    }
    { print }
  ' "${BACKEND_DEPLOYMENT}" > "${TMP_FILE}"
  mv "${TMP_FILE}" "${BACKEND_DEPLOYMENT}"
  echo "Updated ${BACKEND_DEPLOYMENT} image to ${IMAGE_REF}"
fi

echo ""
echo "Image pushed to ${IMAGE_REF}"
echo ""
echo "Next steps:"
echo "1. If GHCR package is private, create image pull secret:"
echo "   kubectl -n disrupt-ed create secret docker-registry ghcr-pull-secret --docker-server=ghcr.io --docker-username=${GITHUB_USER} --docker-password=<github-pat-with-read:packages>"
echo "   Then add to pod spec:"
echo "     imagePullSecrets:"
echo "       - name: ghcr-pull-secret"
echo ""
echo "2. Update ${SCRIPT_DIR}/secrets/secrets.yaml with your actual secret values"
echo "3. Update ${SCRIPT_DIR}/postgres/postgres-auth-secret.yaml with DB superuser/app credentials"
echo "4. Update ${SCRIPT_DIR}/config/configmap.yaml ALLOWED_ORIGINS with your frontend URL"
echo ""
echo "5. Apply manifests in order:"
echo "   kubectl apply -f ${SCRIPT_DIR}/namespace/namespace.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/secrets/secrets.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/config/configmap.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/postgres/postgres-auth-secret.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/postgres/postgres-configmap.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/postgres/postgres-initdb-configmap.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/postgres/postgres-service.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/postgres/postgres-deployment.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/backend/backend-deployment.yaml"
echo "   kubectl apply -f ${SCRIPT_DIR}/backend/backend-service.yaml"
