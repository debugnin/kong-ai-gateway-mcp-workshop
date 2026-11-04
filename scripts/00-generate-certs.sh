#!/usr/bin/env bash
# Generates the self-signed certificate/key pair the local Data Plane uses
# to authenticate to Kong Konnect over mTLS. Only the .crt is registered
# with Konnect (kongctl/00-ai-gateway.yaml); the .key stays local.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p certs

if [[ -f certs/data-plane.key && -f certs/data-plane.crt ]]; then
  echo "certs/data-plane.{crt,key} already exist. Delete them first to regenerate."
  exit 0
fi

openssl req -new -x509 -nodes -newkey rsa:2048 -days 365 \
  -subj "/CN=mcp-workshop-data-plane/C=US" \
  -keyout certs/data-plane.key \
  -out certs/data-plane.crt

chmod 640 certs/data-plane.key
echo "Generated certs/data-plane.crt and certs/data-plane.key"

# NOTE: kongctl/00-ai-gateway.yaml's !file tag reads ../certs/data-plane.crt
# relative to itself. kongctl's !file tag refuses to resolve paths that
# escape its "base dir" boundary (default: the YAML file's own parent
# directory). Every kongctl invocation in this workshop therefore passes
# `--base-dir .` (the repo root) — see scripts/01-bootstrap-gateway.sh and
# Taskfile.yml — so this path resolves correctly.
