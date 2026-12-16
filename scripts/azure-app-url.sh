#!/usr/bin/env bash
# Prints the URLs of the Azure deployment. The host name stays the same across
# deploys. The app scales to zero when idle, so the first request after a quiet
# spell waits while it starts.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
URL="$(terraform -chdir="$ROOT/infra/azure" output -raw app_url)"

echo "App:        $URL"
echo "Swagger UI: $URL/swagger-ui.html"
echo "Health:     $URL/actuator/health"
