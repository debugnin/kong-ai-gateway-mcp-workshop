#!/usr/bin/env bash
# Brings up the full docker-compose stack: mock backends + the Kong AI
# Gateway Data Plane connected to your Konnect control plane.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ! -f .env ]]; then
  echo "Run scripts/01-bootstrap-gateway.sh first." >&2
  exit 1
fi

docker compose up -d --build
echo
echo "Waiting for the data plane to register with Konnect..."
sleep 8

source .env
kongctl get ai-gateway nodes --gateway-name mcp-workshop --pat "$KONNECT_TOKEN" || true

echo
echo "Proxy is live at: ${KONNECT_PROXY_URL:-http://localhost:8000}"
echo "If no node is listed above, check: docker logs kong-data-plane"
