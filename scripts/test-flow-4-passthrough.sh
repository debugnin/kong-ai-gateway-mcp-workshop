#!/usr/bin/env bash
# Flow 4 — passthrough-listener: Kong forwards MCP traffic verbatim to the
# REAL legacy-mcp-server. Compare the output to calling legacy-mcp-server
# directly on :4003/mcp — it should be identical, just reached through Kong.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== Direct call to legacy-mcp-server (bypassing Kong) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  http://localhost:4003/mcp --transport http --method tools/list | jq -r '.tools[].name'

echo
echo "== Same call, THROUGH Kong's passthrough-listener at /legacy =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/legacy" --transport http --method tools/list | jq -r '.tools[].name'

echo
echo "== tools/call legacy-inventory-lookup via Kong =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/legacy" --transport http --method tools/call \
  --tool-name legacy-inventory-lookup --tool-arg sku=WH-100 \
  | jq -r '.content[0].text'
