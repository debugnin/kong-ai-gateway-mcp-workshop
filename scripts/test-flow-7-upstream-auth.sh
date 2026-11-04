#!/usr/bin/env bash
# Flow 7 — `config.upstream.auth` on a `passthrough-listener`.
#
# NOT a working OAuth2-upstream-auth demo: see the header comment in
# kongctl/06-upstream-auth-passthrough.yaml. `config.upstream.auth` only
# supports AWS SigV4 today, not OAuth2 client credentials, so Kong has no
# token to attach to the forwarded request. Both calls below are expected
# to return 401 — this script demonstrates (and documents) that current
# limitation rather than a working credential-injection flow. For a
# working OAuth2 machine-to-machine demo, see Flow 8
# (scripts/test-flow-8-tools-list-auth.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"

echo "== Direct call to secure-legacy-mcp-server, no token: expect 401 =="
curl -s -o /dev/null -w "HTTP %{http_code}\n" \
  -X POST http://localhost:4004/mcp -H "Content-Type: application/json" --data '{}'

echo
echo "== Same tool, THROUGH Kong's passthrough-listener at /secure-legacy =="
echo "   Expect this to ALSO fail: Kong has no OAuth2 upstream-auth"
echo "   mechanism for passthrough-listener, so it forwards no credentials."
npx -y @modelcontextprotocol/inspector@0.22.0 --cli \
  "$PROXY/secure-legacy" --transport http --method tools/call \
  --tool-name legacy-inventory-lookup --tool-arg sku=WH-100 \
  || echo "(expected failure: upstream 401, surfaced as an MCP tool error)"
