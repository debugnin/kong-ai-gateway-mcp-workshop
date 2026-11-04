#!/usr/bin/env bash
# Flow 5 — upstream-server + conversion-only aggregated by a listener at
# /all-tools: a REAL MCP server's tools next to a converted REST API's
# tools, in one catalog.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== tools/list on /all-tools (expect legacy-mcp-server tools + catalog tools) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/all-tools" --transport http --method tools/list | jq -r '.tools[].name' | sort

echo
# upstream-server tools are namespaced "<server-ref>/<tool>" in the
# aggregated listing, to avoid collisions with tool names Kong doesn't
# control (they're discovered dynamically from the real MCP server, unlike
# conversion-only's statically-declared tools, which keep their bare name).
echo "== tools/call legacy-upstream/echo (from the real upstream MCP server) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/all-tools" --transport http --method tools/call \
  --tool-name legacy-upstream/echo --tool-arg message="hello from the workshop" \
  | jq -r '.content[0].text'

echo
echo "== tools/call list-products (from the converted REST API) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/all-tools" --transport http --method tools/call \
  --tool-name list-products \
  | jq -r '.content[0].text' | jq .
