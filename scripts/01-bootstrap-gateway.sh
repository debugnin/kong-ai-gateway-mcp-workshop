#!/usr/bin/env bash
# Creates the AI Gateway + Data Plane certificate in Konnect via kongctl,
# then writes the resulting IDs/endpoints to .env for every later step
# (kongctl applies, docker compose) to consume.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${KONNECT_TOKEN:?Set KONNECT_TOKEN to your Konnect personal access token}"

if [[ ! -f certs/data-plane.crt ]]; then
  echo "Run scripts/00-generate-certs.sh first." >&2
  exit 1
fi

echo "==> Applying kongctl/00-ai-gateway.yaml"
kongctl apply -f kongctl/00-ai-gateway.yaml --base-dir . --auto-approve --pat "$KONNECT_TOKEN"

echo "==> Reading back AI Gateway id and endpoints"
AI_GATEWAY_ID="$(kongctl get ai-gateway mcp-workshop --output json --pat "$KONNECT_TOKEN" --jq '.id' --jq-raw-output)"

AIGW_CONTROL_PLANE="$(kongctl get ai-gateway mcp-workshop --output json --pat "$KONNECT_TOKEN" \
  --jq '.endpoints.configuration | sub("^https://"; "") | sub(":443$"; "")' --jq-raw-output)"

AIGW_TELEMETRY="$(kongctl get ai-gateway mcp-workshop --output json --pat "$KONNECT_TOKEN" \
  --jq '.endpoints.telemetry | sub("^https://"; "") | sub(":443$"; "")' --jq-raw-output)"

# Preserve any keys this script doesn't own (notably the Kong Identity
# values IDENTITY_*/ISSUER_URL written by scripts/03-setup-kong-identity.sh)
# instead of blindly truncating .env. Safe to re-run.
EXTRA_ENV=""
if [[ -f .env ]]; then
  EXTRA_ENV="$(grep -v -E '^(KONNECT_TOKEN|AI_GATEWAY_ID|KONNECT_CONTROL_PLANE_NAME|AIGW_CONTROL_PLANE|AIGW_TELEMETRY|KONNECT_PROXY_URL)=' .env || true)"
fi

cat > .env <<EOF
KONNECT_TOKEN=$KONNECT_TOKEN
AI_GATEWAY_ID=$AI_GATEWAY_ID
KONNECT_CONTROL_PLANE_NAME=mcp-workshop
AIGW_CONTROL_PLANE=$AIGW_CONTROL_PLANE
AIGW_TELEMETRY=$AIGW_TELEMETRY
KONNECT_PROXY_URL=http://localhost:8000
EOF

if [[ -n "$EXTRA_ENV" ]]; then
  echo "$EXTRA_ENV" >> .env
fi

echo "==> Wrote .env:"
cat .env
echo
echo "Next: ./scripts/02-up-dataplane.sh"
