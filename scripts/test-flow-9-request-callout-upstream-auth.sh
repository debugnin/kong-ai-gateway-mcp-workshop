#!/usr/bin/env bash
# Flow 9 — `request-callout` AI Policy minting an OAuth2 client-credentials
# token from Kong Identity and attaching it to every forwarded `tools/call`
# on a `passthrough-listener`.
#
# Unlike Flow 7 (scripts/test-flow-7-upstream-auth.sh), this is expected to
# SUCCEED: the Request Callout policy, not config.upstream.auth, is doing
# the credential injection, and it isn't limited to AWS SigV4.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== Direct call to secure-legacy-mcp-server, no token: expect 401 =="
curl -s -o /dev/null -w "HTTP %{http_code}\n" \
  -X POST http://localhost:4004/mcp -H "Content-Type: application/json" --data '{}'

echo
echo "== Same tool, THROUGH Kong's passthrough-listener at /oauth-callout-upstream =="
echo "   Expect this to SUCCEED: the request-callout AI Policy fetches an"
echo "   OAuth2 token from Kong Identity and attaches it to the forwarded"
echo "   request, before Kong proxies the tools/call to the upstream."
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/oauth-callout-upstream" --transport http --method tools/call \
  --tool-name legacy-inventory-lookup --tool-arg sku=WH-100 \
  | jq -r '.content[0].text'

echo
echo "== whoami, to show the claims on the token the policy minted =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/oauth-callout-upstream" --transport http --method tools/call \
  --tool-name whoami | jq -r '.content[0].text' | jq .
