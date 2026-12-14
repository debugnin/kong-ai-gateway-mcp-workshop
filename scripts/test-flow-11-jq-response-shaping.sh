#!/usr/bin/env bash
# Flow 11 — jq AI Policy shapes a ~250-field REST response down to {"customerType": ...}.
set -euo pipefail
cd "$(dirname "$0")/.."
source .env

fail=0
check() { # <msisdn> <expected customerType> <expect isError>
  local out text err
  out=$(./scripts/_mcp-call.sh /customer get-customer-type "{\"path_msisdn\":\"$1\"}" | sed -n 's/^data: //p')
  text=$(jq -r '.result.content[0].text' <<<"$out")
  err=$(jq -r '.result.isError' <<<"$out")
  if grep -qE 'SECRET|attr_|Jane|jane@' <<<"$out"; then echo "LEAK for $1: $out"; fail=1; fi
  if [[ "$text" == *"\"customerType\":\"$2\""* && "$err" == "$3" ]]; then echo "ok   $1 -> $2 (isError=$err)"
  else echo "FAIL $1: expected $2/$3, got: $text (isError=$err)"; fail=1; fi
}
check 0400000001 Gomo false
check 0400000002 AIS-Postpaid false
check 0400000003 AIS-Biz-Prepaid false
check 0400000004 AIS-Enterprise false
check does-not-exist non-ais true   # 404: MCP layer still flags isError=true
exit $fail
