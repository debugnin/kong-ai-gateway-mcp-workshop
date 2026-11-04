#!/usr/bin/env bash
# Flow 6 — ACLs: alice (admin) can cancel orders, bob (support) can read
# but not cancel, carol (suspended) sees no tools at all.
#
# AI Gateway Consumer Credential `api_key` values are write-only secrets
# (Konnect never returns them from `get`/`list`), so the fixed values from
# .env (ALICE_API_KEY / BOB_API_KEY / CAROL_API_KEY, declared alongside the
# matching Consumer Credentials in kongctl/05-acl-tool-access.yaml) are used
# directly against the /orders-acl MCP endpoint for all three personas.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== Alice (admin): tools/list =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/orders-acl" --transport http --method tools/list \
  --header "apikey: $ALICE_API_KEY" | jq -r '.tools[].name' | sort

echo
echo "== Alice (admin): tools/call cancel-order (should succeed) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/orders-acl" --transport http --method tools/call \
  --tool-name cancel-order --tool-arg path_id=ord_1001 \
  --header "apikey: $ALICE_API_KEY" | jq -r '.content[0].text'

echo
echo "== Bob (support): tools/list (cancel-order should be filtered out) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/orders-acl" --transport http --method tools/list \
  --header "apikey: $BOB_API_KEY" | jq -r '.tools[].name' | sort

echo
echo "== Bob (support): tools/call cancel-order (should 403) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/orders-acl" --transport http --method tools/call \
  --tool-name cancel-order --tool-arg path_id=ord_1002 \
  --header "apikey: $BOB_API_KEY" || echo "(expected failure: HTTP 403 Forbidden)"

echo
echo "== Carol (suspended): tools/list (should be empty) =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/orders-acl" --transport http --method tools/list \
  --header "apikey: $CAROL_API_KEY" | jq '.tools | length'
