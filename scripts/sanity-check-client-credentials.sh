#!/usr/bin/env bash
# Standalone sanity check for the OAuth2 client credentials grant against
# Kong Identity — useful BEFORE wiring Kong AI Gateway around it, to
# confirm the auth server, client, and secure-legacy-mcp-server all agree.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

: "${IDENTITY_TOKEN_ENDPOINT:?Run scripts/03-setup-kong-identity.sh first}"

echo "== Requesting an access token via client_credentials grant =="
TOKEN_RESPONSE=$(curl -sS -X POST "$IDENTITY_TOKEN_ENDPOINT" \
  -d grant_type=client_credentials \
  -d client_id="$IDENTITY_CLIENT_ID" \
  -d client_secret="$IDENTITY_CLIENT_SECRET" \
  -d audience="$IDENTITY_AUDIENCE")

echo "$TOKEN_RESPONSE" | jq .
ACCESS_TOKEN=$(echo "$TOKEN_RESPONSE" | jq -r '.access_token')

echo
echo "== Calling secure-legacy-mcp-server directly with that token =="
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  http://localhost:4004/mcp --transport http --method tools/call \
  --tool-name whoami --header "Authorization: Bearer $ACCESS_TOKEN" \
  | jq -r '.content[0].text' | jq .
