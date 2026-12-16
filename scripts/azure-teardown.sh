#!/usr/bin/env bash
# Destroys everything azure-deploy.sh created, including the database and its
# data. Terraform asks for confirmation; pass -y to skip it.
#
# If the Terraform state is lost, delete the resource group instead:
#   az group delete --name payments-ledger-rg
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

ARGS=()
if [[ "${1:-}" == "-y" ]]; then
  ARGS+=(-auto-approve)
fi

cd "$ROOT/infra/azure"
terraform init -input=false >/dev/null
terraform destroy -input=false ${ARGS[@]+"${ARGS[@]}"}

echo
echo "Done. Check Cost Management in the Azure portal in a day to confirm nothing is still charging."
echo "The container image stays on ghcr.io; delete it from your GitHub packages if you want it gone."
