#!/usr/bin/env bash
# Flow 10 — dual-IdP `conversion-listener`: Kong Identity (external IdP)
# authenticates the MCP client calling Kong; Keycloak (internal IdP)
# authenticates Kong calling secure-catalog-api. Two independent OAuth2
# tokens, neither one crossing to the other side.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

: "${INBOUND_TOKEN_ENDPOINT:?Run scripts/04-setup-flow10-inbound-identity.sh first}"

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== No bearer token, calling Kong directly: expect 401 from inbound-identity-oidc =="
curl -s -o /dev/null -w "HTTP %{http_code}\n" \
  -X POST "$PROXY/secure-catalog-dual-idp" -H "Content-Type: application/json" --data '{}'

echo
echo "== Minting a Kong Identity token the way an MCP client would (external IdP) =="
MCP_CLIENT_TOKEN_RESPONSE=$(curl -sS -X POST "$INBOUND_TOKEN_ENDPOINT" \
  -d grant_type=client_credentials \
  -d client_id="$INBOUND_CLIENT_ID" \
  -d client_secret="$INBOUND_CLIENT_SECRET" \
  -d audience="$INBOUND_AUDIENCE")
MCP_CLIENT_TOKEN=$(echo "$MCP_CLIENT_TOKEN_RESPONSE" | jq -r '.access_token')
echo "    got a token (aud=$INBOUND_AUDIENCE)"

echo
echo "== tools/list on /secure-catalog-dual-idp, WITH the Kong Identity bearer token =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-catalog-dual-idp" --transport http --method tools/list \
  --header "Authorization: Bearer $MCP_CLIENT_TOKEN" | jq -r '.tools[].name' | sort

echo
echo "== tools/call list-products, same bearer token =="
echo "   Expect this to SUCCEED end-to-end: Kong validates the caller's"
echo "   Kong Identity JWT (inbound), then the request-callout AI Policy"
echo "   mints a SEPARATE Keycloak token (outbound) to call"
echo "   secure-catalog-api — the MCP client never sees that credential."
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-catalog-dual-idp" --transport http --method tools/call \
  --tool-name list-products --header "Authorization: Bearer $MCP_CLIENT_TOKEN" \
  | jq -r '.content[0].text' | jq .

echo
echo "== Direct call to secure-catalog-api with the MCP client's Kong Identity token: expect 401 =="
echo "   Proves the two tokens are NOT interchangeable: secure-catalog-api"
echo "   only trusts Keycloak-issued tokens (checked via azp against"
echo "   ai-gateway-upstream-client), not Kong Identity's."
curl -s -o /dev/null -w "HTTP %{http_code}\n" \
  http://localhost:4005/products -H "Authorization: Bearer $MCP_CLIENT_TOKEN"

echo
echo "== Direct call to secure-catalog-api, no token at all: expect 401 =="
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:4005/products
