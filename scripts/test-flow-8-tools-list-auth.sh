#!/usr/bin/env bash
# Flow 8 — config.server.tools_list_auth (client credentials) on an
# upstream-server, aggregated by a listener alongside an unauthenticated
# conversion-only backend.
#
# Shows: the aggregated endpoint's tools/list succeeds and includes BOTH
# the secured upstream's tools and the plain REST API's tools — Kong used
# the client-credentials token only to fetch the secured server's tool
# list, invisibly to the caller.
#
# tools_list_auth is scoped narrowly to that one-time (then cached)
# tools/list fetch — it does NOT authenticate the forwarded tools/call
# traffic. secure-legacy-upstream's tools therefore show up in the catalog
# below, but calling one of them still 401s: there is currently no Kong
# mechanism that injects OAuth2 credentials into tool CALLS forwarded to
# an upstream-server (the same underlying gap as Flow 7's
# config.upstream.auth). This script demonstrates both halves of that:
# tools/list succeeding, tools/call still failing.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== tools/list on /secure-all-tools (expect secured upstream tools + catalog tools) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-all-tools" --transport http --method tools/list | jq -r '.tools[].name' | sort

echo
# upstream-server tools are namespaced "<server-ref>/<tool>" in the
# aggregated listing (see Flow 5) — the server ref here is
# secure-legacy-upstream.
echo "== tools/call secure-legacy-upstream/legacy-inventory-lookup, via the aggregated endpoint =="
echo "   Expect this to 401: tools_list_auth only covers the tools/list"
echo "   fetch above, not forwarded tools/call traffic."
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-all-tools" --transport http --method tools/call \
  --tool-name secure-legacy-upstream/legacy-inventory-lookup --tool-arg sku=WH-300 \
  || echo "(expected failure: upstream 401, surfaced as an MCP tool error)"

echo
echo "== tools/call list-products, via the SAME endpoint (unauthenticated source) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-all-tools" --transport http --method tools/call \
  --tool-name list-products | jq -r '.content[0].text' | jq .
