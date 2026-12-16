#!/usr/bin/env bash
# Deploys the app to Azure (free-tier setup, see docs/DEPLOY-AZURE.md).
#
#   1. Builds the Docker image, tags it with the git SHA and pushes it to the
#      GitHub Container Registry (ghcr.io).
#   2. Checks that the image can be pulled without credentials (the package
#      must be public; Azure pulls it anonymously).
#   3. Applies the Terraform in infra/azure with that image tag.
#   4. Waits for /actuator/health to report UP and prints the app URL.
#
# Needs: terraform, az (logged in), docker (logged in to ghcr.io), git, curl.
# Needs: infra/azure/terraform.tfvars (copy terraform.tfvars.example).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TF_DIR="$ROOT/infra/azure"

for tool in terraform az docker git curl; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done
[[ -f "$TF_DIR/terraform.tfvars" ]] || {
  echo "Create $TF_DIR/terraform.tfvars first (see terraform.tfvars.example)." >&2
  exit 1
}
az account show >/dev/null 2>&1 || { echo "Not logged in to Azure. Run: az login" >&2; exit 1; }

TAG="$(git -C "$ROOT" rev-parse --short HEAD)"
if ! git -C "$ROOT" diff --quiet HEAD; then
  TAG="$TAG-dirty-$(date +%s)"
fi

cd "$TF_DIR"
terraform init -input=false >/dev/null

IMAGE="$(echo 'var.image' | terraform console | tr -d '"\r')"
if [[ "$IMAGE" != ghcr.io/*/* ]]; then
  echo "image in terraform.tfvars must look like ghcr.io/<owner>/payments-ledger (got: $IMAGE)." >&2
  exit 1
fi
REPO_PATH="${IMAGE#ghcr.io/}"

LABELS=()
ORIGIN="$(git -C "$ROOT" remote get-url origin 2>/dev/null || true)"
if [[ "$ORIGIN" =~ github\.com[:/]([^/]+/[^/.]+) ]]; then
  # Links the package to the GitHub repository it was built from.
  LABELS+=(--label "org.opencontainers.image.source=https://github.com/${BASH_REMATCH[1]}")
fi

echo "==> Building and pushing $IMAGE:$TAG"
docker build --platform linux/amd64 ${LABELS[@]+"${LABELS[@]}"} -t "$IMAGE:$TAG" "$ROOT"
docker push "$IMAGE:$TAG" || {
  echo "Push failed. Log in first: docker login ghcr.io -u <github-username>" >&2
  echo "(password: a GitHub personal access token with the write:packages scope)" >&2
  exit 1
}

echo "==> Checking that $IMAGE:$TAG can be pulled anonymously"
TOKEN="$(curl -fsS "https://ghcr.io/token?scope=repository:${REPO_PATH}:pull" 2>/dev/null \
  | sed -n 's/.*"token":"\([^"]*\)".*/\1/p' || true)"
STATUS="$(curl -s -o /dev/null -w '%{http_code}' \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json" \
  "https://ghcr.io/v2/${REPO_PATH}/manifests/${TAG}")"
if [[ "$STATUS" != "200" ]]; then
  echo "The image isn't publicly pullable yet (HTTP $STATUS). Azure pulls it without credentials." >&2
  echo "On GitHub: your profile -> Packages -> ${REPO_PATH#*/} -> Package settings ->" >&2
  echo "Change visibility -> Public. Then run this script again." >&2
  exit 1
fi

echo "==> Applying the infrastructure (Postgres takes several minutes the first time)"
terraform apply -input=false -var "image_tag=$TAG"

URL="$(terraform output -raw app_url)"
echo "==> Waiting for $URL/actuator/health to report UP"
for _ in $(seq 1 60); do
  HEALTH="$(curl -fsS --max-time 30 "$URL/actuator/health" 2>/dev/null || true)"
  if [[ "$HEALTH" == *'"UP"'* ]]; then
    "$ROOT/scripts/azure-app-url.sh"
    exit 0
  fi
  sleep 10
done
echo "The app didn't report UP within 10 minutes. Check its logs:" >&2
echo "  az containerapp logs show -g \"$(terraform output -raw resource_group)\" -n payments-ledger --tail 100" >&2
exit 1
