#!/usr/bin/env bash
# Provisions a SECOND Kong Identity auth server + OAuth2 client, dedicated
# to Flow 10's INBOUND side: this is the external IdP MCP clients authenticate
# against before calling Kong AI Gateway's conversion-listener MCP endpoint.
#
# This is deliberately a separate auth server from the one
# scripts/03-setup-kong-identity.sh creates. That one's audience
# ("mcp-workshop-upstream") identifies tokens Kong mints FOR ITSELF to call
# secure-legacy-mcp-server (Flows 7/8/9) — an outbound credential the MCP
# client never sees. This one's audience ("mcp-workshop-inbound-mcp")
# identifies tokens an MCP client mints for ITSELF to call Kong — the
# inbound side of Flow 10. Keeping them on separate auth servers / clients
# means the inbound caller's audience can never be replayed against the
# outbound-only upstream, and vice versa.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${KONNECT_TOKEN:?Set KONNECT_TOKEN to your Konnect personal access token}"

KONNECT_API="${KONNECT_API_BASE:-https://us.api.konghq.com}"
AUDIENCE="mcp-workshop-inbound-mcp"

echo "==> Creating Kong Identity auth server (inbound MCP client auth)"
_as_response=$(curl -sS -X POST "$KONNECT_API/v1/auth-servers" \
  --fail-with-body \
  -H "Authorization: Bearer $KONNECT_TOKEN" \
  -H "Content-Type: application/json" \
  --json "{
    \"name\": \"mcp-workshop-inbound\",
    \"audience\": \"$AUDIENCE\",
    \"description\": \"Auth server for Flow 10: tokens MCP clients present to Kong AI Gateway's conversion-listener\"
  }")

INBOUND_AUTH_SERVER_ID=$(echo "$_as_response" | jq -r '.id')
INBOUND_ISSUER_URL=$(echo "$_as_response" | jq -r '.issuer')
echo "    auth server id: $INBOUND_AUTH_SERVER_ID"
echo "    issuer:         $INBOUND_ISSUER_URL"

echo "==> Creating OAuth2 client (client_credentials grant) representing an MCP client"
_client_response=$(curl -sS -X POST "$KONNECT_API/v1/auth-servers/$INBOUND_AUTH_SERVER_ID/clients" \
  --fail-with-body \
  -H "Authorization: Bearer $KONNECT_TOKEN" \
  -H "Content-Type: application/json" \
  --json '{
    "name": "mcp-workshop-flow10-client",
    "allow_all_scopes": true,
    "allow_scopes": [],
    "access_token_duration": 300,
    "grant_types": ["client_credentials"],
    "response_types": ["token"],
    "redirect_uris": [],
    "login_uri": ""
  }')

INBOUND_CLIENT_ID=$(echo "$_client_response" | jq -r '.id')
INBOUND_CLIENT_SECRET=$(echo "$_client_response" | jq -r '.client_secret')
echo "    client id:      $INBOUND_CLIENT_ID"

INBOUND_TOKEN_ENDPOINT=$(curl -sS "$INBOUND_ISSUER_URL/.well-known/openid-configuration" | jq -r '.token_endpoint')
echo "    token endpoint: $INBOUND_TOKEN_ENDPOINT"

{
  echo "INBOUND_AUTH_SERVER_ID=$INBOUND_AUTH_SERVER_ID"
  echo "INBOUND_ISSUER_URL=$INBOUND_ISSUER_URL"
  echo "INBOUND_AUDIENCE=$AUDIENCE"
  echo "INBOUND_CLIENT_ID=$INBOUND_CLIENT_ID"
  echo "INBOUND_CLIENT_SECRET=$INBOUND_CLIENT_SECRET"
  echo "INBOUND_TOKEN_ENDPOINT=$INBOUND_TOKEN_ENDPOINT"
} >> .env

echo
echo "==> Appended Flow 10 inbound-identity values to .env"
echo
echo "Sanity check — mint a token the way an MCP client would:"
echo "  curl -s -X POST \"$INBOUND_TOKEN_ENDPOINT\" \\"
echo "    -d grant_type=client_credentials \\"
echo "    -d client_id=$INBOUND_CLIENT_ID \\"
echo "    -d client_secret=$INBOUND_CLIENT_SECRET \\"
echo "    -d audience=$AUDIENCE | jq ."
echo
echo "Next: docker compose up -d --build keycloak secure-catalog-api"
echo "Then: kongctl apply -f kongctl/09-dual-idp-conversion.yaml --base-dir . --auto-approve --pat \"\$KONNECT_TOKEN\""
