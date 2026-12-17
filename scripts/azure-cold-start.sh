#!/usr/bin/env bash
# Measures how long the first page load takes after the app has been idle.
# The app scales to zero after a few idle minutes, so each sample waits first
# and then times one load of the Swagger UI page (what a visitor opens).
#
#   scripts/azure-cold-start.sh [samples=5] [idle-minutes=10]
#
# Uses APP_URL if set, otherwise `terraform output app_url` from infra/azure.
# Nothing else should call the app while this runs, or samples come out warm.
set -euo pipefail

SAMPLES="${1:-5}"
IDLE_MINUTES="${2:-10}"
WARM_BELOW_SECONDS=2

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
URL="${APP_URL:-$(terraform -chdir="$ROOT/infra/azure" output -raw app_url)}"
URL="${URL%/}/swagger-ui.html"

echo "Timing the first load of $URL after ${IDLE_MINUTES} idle minutes, $SAMPLES times."
COLD=()
for i in $(seq 1 "$SAMPLES"); do
  sleep $((IDLE_MINUTES * 60))
  RESULT="$(curl -sL -o /dev/null --max-time 180 -w '%{http_code} %{time_total}' "$URL" || true)"
  read -r CODE SECONDS_TAKEN <<<"$RESULT"
  NOTE=""
  if [[ "$CODE" != "200" ]]; then
    NOTE="  (HTTP $CODE, not counted)"
  elif awk -v t="$SECONDS_TAKEN" -v w="$WARM_BELOW_SECONDS" 'BEGIN { exit !(t < w) }'; then
    NOTE="  (under ${WARM_BELOW_SECONDS}s: likely already warm, not counted)"
  else
    COLD+=("$SECONDS_TAKEN")
  fi
  echo "$(date -u +%FT%TZ)  sample $i: HTTP $CODE  ${SECONDS_TAKEN}s$NOTE"
done

if [[ ${#COLD[@]} -eq 0 ]]; then
  echo "No cold samples."
  exit 1
fi
printf '%s\n' "${COLD[@]}" | sort -n | awk '
  { v[NR] = $1 }
  END {
    med = (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2
    printf "Cold samples: %d   median %.1fs   min %.1fs   max %.1fs\n", NR, med, v[1], v[NR]
  }'
