#!/usr/bin/env bash
# Usage: _mcp-call.sh <path> <tool> <json-arguments>   (prints the raw SSE/JSON reply)
set -euo pipefail
PROXY="${KONNECT_PROXY_URL:-http://localhost:8000}"
H=(-H 'content-type: application/json' -H 'accept: application/json, text/event-stream' -H 'mcp-protocol-version: 2025-06-18')
SID=$(curl -s -i -X POST "$PROXY$1" "${H[@]}" -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' | awk -F': ' 'tolower($1)=="mcp-session-id"{print $2}' | tr -d '\r')
curl -s -X POST "$PROXY$1" "${H[@]}" ${SID:+-H "mcp-session-id: $SID"} \
  -d "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"$2\",\"arguments\":$3}}"
echo
