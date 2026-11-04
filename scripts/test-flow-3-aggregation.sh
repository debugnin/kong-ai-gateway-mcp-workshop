#!/usr/bin/env bash
# Flows 2+3 — conversion-only tools from catalog-api AND orders-api,
# aggregated behind one `listener` endpoint at /unified.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== tools/list on /unified (should include catalog AND orders tools) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/unified" --transport http --method tools/list | jq -r '.tools[].name' | sort

echo
echo "== tools/call list-orders (status=processing), via the aggregated endpoint =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/unified" --transport http --method tools/call \
  --tool-name list-orders --tool-arg query_status=processing \
  | jq -r '.content[0].text' | jq .

echo
echo "== tools/call list-products, via the SAME aggregated endpoint =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/unified" --transport http --method tools/call \
  --tool-name list-products \
  | jq -r '.content[0].text' | jq .
