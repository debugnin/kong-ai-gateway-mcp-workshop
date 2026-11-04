#!/usr/bin/env bash
# Provisions a Kong Identity auth server + OAuth2 client (client_credentials
# grant) for the "secure-legacy-mcp-server" backend, and appends the
# resulting values to .env.
#
# Kong Identity is a separate Konnect product from AI Gateway: it isn't a
# kongctl-managed declarative resource, it's configured through its own
# REST API (/v1/auth-servers). See:
#   https://developer.konghq.com/identity/auth-servers/
#
# This is the machine-to-machine credential AI Gateway will exchange on
# your behalf in Flows 7 and 8 (config.upstream.auth / config.server.tools_list_auth).
set -euo pipefail
cd "$(dirname "$0")/.."

: "${KONNECT_TOKEN:?Set KONNECT_TOKEN to your Konnect personal access token}"

KONNECT_API="${KONNECT_API_BASE:-https://us.api.konghq.com}"
AUDIENCE="mcp-workshop-upstream"

echo "==> Creating Kong Identity auth server"
_as_response=$(curl -sS -X POST "$KONNECT_API/v1/auth-servers" \
  --fail-with-body \
  -H "Authorization: Bearer $KONNECT_TOKEN" \
  -H "Content-Type: application/json" \
  --json "{
    \"name\": \"mcp-workshop\",
    \"audience\": \"$AUDIENCE\",
    \"description\": \"Auth server for the Kong AI Gateway MCP workshop (secure-legacy-mcp-server)\"
  }")

AUTH_SERVER_ID=$(echo "$_as_response" | jq -r '.id')
ISSUER_URL=$(echo "$_as_response" | jq -r '.issuer')
echo "    auth server id: $AUTH_SERVER_ID"
echo "    issuer:         $ISSUER_URL"

echo "==> Creating OAuth2 client (client_credentials grant)"
_client_response=$(curl -sS -X POST "$KONNECT_API/v1/auth-servers/$AUTH_SERVER_ID/clients" \
  --fail-with-body \
  -H "Authorization: Bearer $KONNECT_TOKEN" \
  -H "Content-Type: application/json" \
  --json '{
    "name": "ai-gateway-mcp-workshop",
    "allow_all_scopes": true,
    "allow_scopes": [],
    "access_token_duration": 300,
    "grant_types": ["client_credentials"],
    "response_types": ["token"],
    "redirect_uris": [],
    "login_uri": ""
  }')

CLIENT_ID=$(echo "$_client_response" | jq -r '.id')
CLIENT_SECRET=$(echo "$_client_response" | jq -r '.client_secret')
echo "    client id:      $CLIENT_ID"

# Discover the token endpoint via standard OIDC discovery, rather than
# assuming a path.
TOKEN_ENDPOINT=$(curl -sS "$ISSUER_URL/.well-known/openid-configuration" | jq -r '.token_endpoint')
echo "    token endpoint: $TOKEN_ENDPOINT"

{
  echo "IDENTITY_AUTH_SERVER_ID=$AUTH_SERVER_ID"
  echo "ISSUER_URL=$ISSUER_URL"
  echo "IDENTITY_AUDIENCE=$AUDIENCE"
  echo "IDENTITY_CLIENT_ID=$CLIENT_ID"
  echo "IDENTITY_CLIENT_SECRET=$CLIENT_SECRET"
  echo "IDENTITY_TOKEN_ENDPOINT=$TOKEN_ENDPOINT"
} >> .env

echo
echo "==> Appended Kong Identity values to .env"
echo
echo "Sanity check — request a token directly with these client credentials:"
echo "  curl -s -X POST \"$TOKEN_ENDPOINT\" \\"
echo "    -d grant_type=client_credentials \\"
echo "    -d client_id=$CLIENT_ID \\"
echo "    -d client_secret=$CLIENT_SECRET \\"
echo "    -d audience=$AUDIENCE | jq ."
echo
echo "Next: docker compose up -d --build secure-legacy-mcp-server"
echo "Then: kongctl apply -f kongctl/06-upstream-auth-passthrough.yaml --base-dir . --auto-approve --pat \"\$KONNECT_TOKEN\""
