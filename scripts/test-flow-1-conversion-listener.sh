#!/usr/bin/env bash
# Flow 1 — conversion-listener: catalog-api served directly as MCP tools.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== tools/list on /catalog =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/catalog" --transport http --method tools/list | jq -r '.tools[].name'

echo
echo "== tools/call list-products (category=software) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/catalog" --transport http --method tools/call \
  --tool-name list-products --tool-arg query_category=software \
  | jq -r '.content[0].text' | jq .

echo
echo "== tools/call get-product-by-id (id=1) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/catalog" --transport http --method tools/call \
  --tool-name get-product-by-id --tool-arg path_id=1 \
  | jq -r '.content[0].text' | jq .
