# Kong AI Gateway — MCP Workshop

A hands-on workshop that demonstrates every Model Context Protocol (MCP) flow
supported by **Kong AI Gateway 2.x**:

| # | Flow | AI MCP Server mode |
|---|------|---------------------|
| 1 | Turn a REST API directly into MCP tools | `conversion-listener` |
| 2 | Define reusable tool specs without serving them | `conversion-only` |
| 3 | Aggregate tools from multiple REST backends into one MCP endpoint | `listener` (+ `conversion-only` sources) |
| 4 | Front an existing/third-party MCP server (pure proxy) | `passthrough-listener` |
| 5 | Register a real upstream MCP server into an aggregation pool | `upstream-server` (+ `listener`) |
| 6 | Lock down tool access per caller | `access.acls` / `default_tool_acls` on any listening mode |
| 7 | Authenticate Kong *to* a protected upstream MCP server, per tool call | `config.upstream.auth` (OAuth2 client credentials — currently a documented platform limitation, not a working demo) |
| 8 | Authenticate Kong *to* a protected upstream, only for tool-list discovery | `config.server.tools_list_auth` (OAuth2 client credentials) |
| 9 | Authenticate Kong *to* a protected upstream MCP server, per tool call — working | `request-callout` AI Policy (OAuth2 client credentials via Kong Identity) |
| 10 | Dual-IdP: one IdP authenticates the MCP client calling Kong, a DIFFERENT IdP authenticates Kong calling a protected REST backend | `conversion-listener` + `openid-connect` AI Auth Strategy (inbound, Kong Identity) + `request-callout` AI Policy (outbound, Keycloak) |

Everything runs against a **real Kong Konnect AI Gateway control plane** (free
tier works), with a **local Kong Data Plane in Docker** doing the actual MCP
traffic handling, and a handful of tiny mock backends (also in Docker) that
play the role of "your APIs" and "someone else's MCP server." Flows 7, 8, and
9 use **Kong Identity** — Konnect's built-in OAuth2 authorization server — as
the token issuer for a real client credentials (machine-to-machine) grant, so
Kong itself authenticates to a protected upstream MCP server on the agent's
behalf. Flow 10 goes further: it uses Kong Identity to authenticate the MCP
*client* calling Kong, and a separate internal IdP (**Keycloak**) to
authenticate Kong calling the backend — two independent OAuth2 trust
relationships that never cross.

```
┌─────────────────────────────┐           mTLS            ┌────────────────────────────┐
│  Kong Konnect (control plane)│◄──────────────────────────┤ Local Data Plane (Docker)  │
│  - AI Gateway config         │   config push / telemetry  │  kong/kong-ai-gateway       │
│  - AI MCP Server entities    │                             │  :8000 (HTTP) :8443 (HTTPS)│
└──────────────┬───────────────┘                             └────────────┬────────────────┘
               │ kongctl apply (declarative YAML)                         │ proxies MCP + REST
               │                                                           ▼
      ┌────────┴────────┐                                   ┌─────────────────────────────┐
      │  You (operator)  │                                   │  docker-compose network      │
      └──────────────────┘                                   │  - catalog-api  (REST)       │
                                                               │  - orders-api   (REST)       │
      MCP client (Inspector / curl / Claude / Cursor) ───────▶│  - legacy-mcp-server (MCP)   │
                                                               └─────────────────────────────┘
```

## Why this matters

MCP clients (Claude Desktop, Cursor, custom agents, ...) expect a server that
speaks the MCP Streamable HTTP transport. Most of your APIs don't speak that.
Kong AI Gateway's **AI MCP Proxy** sits between the two:

- It can **generate** MCP tools from a plain OpenAPI-shaped REST API
  (`conversion-listener` / `conversion-only`), so you don't write MCP server
  code for every service.
- It can **front** an MCP server you (or a vendor) already run, adding auth,
  observability, and rate limiting without touching that server
  (`passthrough-listener`).
- It can **aggregate** tools from many of the above into a single endpoint an
  agent calls once (`listener` + `conversion-only`/`upstream-server`).
- It enforces **per-tool access control** (`access.acls`) keyed off AI
  Consumers / AI Consumer Groups, so "the agent can read orders but not
  delete pets" is a config, not custom code.
- It can **authenticate itself** to a protected upstream MCP server using a
  machine-to-machine OAuth2 client credentials grant
  (`config.upstream.auth` / `config.server.tools_list_auth`) — the agent
  and the MCP client calling Kong never see or manage that credential.

## Repo layout

```
kong-ai-gateway-mcp-workshop/
├── README.md                     <- you are here
├── Taskfile.yml                  <- `task` automation for every step below
├── docker-compose.yml            <- Kong Data Plane + mock backends
├── .env.example
├── certs/                        <- generated mTLS cert/key (gitignored)
├── scripts/
│   ├── 00-generate-certs.sh
│   ├── 01-bootstrap-gateway.sh   <- creates the AI Gateway via kongctl, writes .env
│   ├── 02-up-dataplane.sh        <- docker compose up
│   ├── test-flow-1-conversion-listener.sh
│   ├── test-flow-3-aggregation.sh
│   ├── test-flow-4-passthrough.sh
│   ├── test-flow-5-upstream-aggregation.sh
│   ├── test-flow-6-acl.sh
│   ├── test-flow-7-upstream-auth.sh
│   ├── test-flow-8-tools-list-auth.sh
│   ├── test-flow-9-request-callout-upstream-auth.sh
│   ├── test-flow-10-dual-idp-conversion.sh
│   ├── sanity-check-client-credentials.sh
│   └── 04-setup-flow10-inbound-identity.sh <- Flow 10's SEPARATE inbound Kong Identity auth server
├── kongctl/
│   ├── 00-ai-gateway.yaml        <- the AI Gateway + Data Plane certificate
│   ├── 01-conversion-listener.yaml   <- Flow 1
│   ├── 02-conversion-only-aggregated.yaml <- Flow 2 + 3 (listener aggregates two conversion-only servers)
│   ├── 03-passthrough-listener.yaml      <- Flow 4
│   ├── 04-upstream-server-aggregation.yaml <- Flow 5 (listener aggregates an upstream-server + conversion-only)
│   ├── 05-acl-tool-access.yaml           <- Flow 6 (key-auth + consumer groups + per-tool ACLs)
│   ├── 06-upstream-auth-passthrough.yaml <- Flow 7 (config.upstream.auth, client credentials)
│   ├── 07-tools-list-auth-upstream-server.yaml <- Flow 8 (config.server.tools_list_auth, client credentials)
│   ├── 08-request-callout-upstream-auth.yaml <- Flow 9 (request-callout AI Policy, client credentials)
│   └── 09-dual-idp-conversion.yaml <- Flow 10 (openid-connect AI Auth Strategy in / request-callout out)
├── keycloak/
│   └── realm-export.json         <- Flow 10's internal IdP: realm + confidential client, imported at startup
└── backends/
    ├── catalog-api/              <- tiny REST API (Express) — products
    ├── orders-api/               <- tiny REST API (Express) — orders
    ├── legacy-mcp-server/        <- a *real* MCP server (MCP TS SDK, Streamable HTTP)
    ├── secure-legacy-mcp-server/ <- same, but requires an OAuth2 bearer token (Flows 7 + 8 + 9)
    └── secure-catalog-api/       <- REST API requiring a Keycloak-issued bearer token (Flow 10)
```

## Prerequisites

- Docker + Docker Compose
- Node.js 20+ (only to build/run the mock backends locally if you don't use
  the provided Dockerfiles)
- [`kongctl`](https://developer.konghq.com/kongctl/) installed and
  authenticated to Kong Konnect
- `openssl`, `curl`, `jq`
- A Kong Konnect account with permission to manage AI Gateway resources
- `npx` available (used to run the official `@modelcontextprotocol/inspector`
  CLI for testing — no install needed)
- [`task`](https://taskfile.dev/installation/) (go-task) — optional but
  recommended; automates every command below

Export your Konnect personal access token once per terminal session:

```bash
export KONNECT_TOKEN='YOUR_KONNECT_PAT'
```

## Fastest path: run everything with `task`

Every step in this README has a corresponding `task` target in
`Taskfile.yml`. Run `task -l` (or `task default`) to list them all with
descriptions. The two commands most people want:

```bash
# Everything from zero: certs, AI Gateway, backends, Data Plane,
# Flows 1-6, Kong Identity, Flows 8-10.
task all

# Tear it all down: docker-compose, every kongctl-managed resource,
# and both Kong Identity auth servers.
task down
```

Or step through it incrementally — useful for a live workshop, where you
want to pause and inspect each flow before moving on:

```bash
task setup          # certs + AI Gateway + backends + Data Plane
task flow:1          # apply + test Flow 1 (conversion-listener)
task flow:3          # apply + test Flows 2+3 (conversion-only aggregation)
task flow:4          # apply + test Flow 4 (passthrough-listener)
task flow:5          # apply + test Flow 5 (upstream-server aggregation)
task flow:6          # apply + test Flow 6 (ACLs)
task flows:auth      # Kong Identity setup + Flow 8 + Flow 9 + Flow 10
task flow:7          # apply + test Flow 7 (documents the config.upstream.auth limitation; not in flows:auth/all)
```

Each `flow:N` target is itself `flow:N:apply` + `flow:N:test`, so you can
run just the apply or just the test independently (handy for re-testing a
flow without re-applying its config, or re-reading its `kongctl` YAML
between the two). Other useful targets:

| Task | What it does |
|---|---|
| `task status` | Container status, Data Plane node registration, `.env` summary |
| `task backends:status` | Smoke-test the mock backends directly, bypassing Kong |
| `task dataplane:status` | List Data Plane nodes registered with the AI Gateway |
| `task identity:sanity-check` | Verify the OAuth2 client credentials grant works, independent of Kong |
| `task logs:dataplane` | Tail the Kong Data Plane container logs |

`Taskfile.yml` loads `.env` automatically and gates every Konnect-touching
task behind a `check:token` precondition, so running any task without
`KONNECT_TOKEN` exported fails fast with a clear message instead of a
confusing `kongctl` error. The rest of this README walks through the same
steps manually, in case you want to run the underlying commands/scripts
directly instead of through `task`.

## Step 0 — Start the mock backends

`docker-compose.yml` also defines the `kong-data-plane` service, which reads
`.env` via `env_file`. Docker Compose parses the whole file up front, so
any command — even one scoped to just the mock backends — fails fast if
`.env` doesn't exist yet. Seed a placeholder now; `scripts/01-bootstrap-gateway.sh`
overwrites it with real values later:

```bash
cp .env.example .env
```

These backends stand in for "your existing APIs" and "a vendor's MCP
server." They have no dependency on Kong and can be explored on their own
first.

```bash
docker compose up -d --build catalog-api orders-api legacy-mcp-server secure-legacy-mcp-server
curl -s localhost:4001/products | jq .     # catalog-api
curl -s localhost:4002/orders | jq .       # orders-api
```

`legacy-mcp-server` (port 4003) is a genuine MCP server built with the
official SDK — it is **not** Kong. It represents an MCP server you didn't
build and can't change, which is exactly the case `passthrough-listener` and
`upstream-server` exist for.

`secure-legacy-mcp-server` (port 4004) is the same idea, but it rejects
every request without a valid OAuth2 bearer token:

```bash
curl -i -X POST localhost:4004/mcp -H 'Content-Type: application/json' -d '{}'
# HTTP/1.1 401 Unauthorized
```

This is the backend Flows 7 and 8 (below) authenticate Kong against, using
Kong Identity and the OAuth2 client credentials grant.

## Step 1 — Generate the Data Plane certificate

The local Data Plane authenticates to the Konnect control plane with a
client certificate (mTLS), the same mechanism self-managed Kong Gateway
hybrid-mode nodes use.

```bash
./scripts/00-generate-certs.sh
```

This writes `certs/data-plane.crt` (registered with Konnect) and
`certs/data-plane.key` (stays local, never commit it).

## Step 2 — Create the AI Gateway with `kongctl`

`kongctl` manages AI Gateway resources on Konnect declaratively — the same
relationship `decK` has to self-managed Kong Gateway entities.

```bash
./scripts/01-bootstrap-gateway.sh
```

This script:

1. Runs `kongctl apply -f kongctl/00-ai-gateway.yaml`, which creates:
   - an `ai_gateways` entity (`mcp-workshop`)
   - an `ai_gateway_data_plane_certificates` entity pinned to
     `certs/data-plane.crt`
2. Reads back the AI Gateway's `id`, configuration endpoint, and telemetry
   endpoint with `kongctl get ai-gateway ...`
3. Writes everything to `.env` (`AI_GATEWAY_ID`, `AIGW_CONTROL_PLANE`,
   `AIGW_TELEMETRY`) so every later `kongctl apply` and `docker compose`
   invocation can reference the same gateway.

Peek at `kongctl/00-ai-gateway.yaml` — note the `!file`, `!env`, and `!secret`
YAML tags. These let declarative configs reference local files and
environment variables without ever writing secrets into the YAML itself.

## Step 3 — Start the local Data Plane

```bash
./scripts/02-up-dataplane.sh
```

This brings up `docker-compose.yml`'s `kong-data-plane` service: the real
`kong/kong-ai-gateway` image, running as `KONG_ROLE=data_plane`, mTLS'd to
your Konnect control plane, with no local database (`KONG_DATABASE=off` —
all config is pushed from Konnect). It joins the same Docker network as the
mock backends, so Kong can reach them by service name
(`http://catalog-api:4001`, etc.) exactly like it would reach internal
services in a real deployment.

Confirm it registered:

```bash
kongctl get ai-gateway nodes --gateway-name mcp-workshop --pat "$KONNECT_TOKEN"
```

Your proxy is now live at `http://localhost:8000`.

---

## Flow 1 — `conversion-listener`: REST API → MCP tools, served directly

**Use case:** you own `catalog-api`, a plain REST service. You want an agent
to call it over MCP with zero code changes on your side.

```bash
source .env
kongctl apply -f kongctl/01-conversion-listener.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-1-conversion-listener.sh
```

What happens: Kong defines two MCP tools (`list-products`,
`get-product-by-id`) that map directly onto `GET /products` and
`GET /products/{id}` on `catalog-api`. The AI MCP Server itself accepts the
MCP `initialize` → `tools/list` → `tools/call` handshake on
`/catalog/mcp` — one Route does both jobs: tool generation *and* serving.

Read `kongctl/01-conversion-listener.yaml` for the full tool definitions.

## Flow 2 + 3 — `conversion-only` tool specs aggregated by a `listener`

**Use case:** you have two backends — `catalog-api` and `orders-api` — and
you want **one** MCP endpoint for an agent to talk to, instead of two.

```bash
kongctl apply -f kongctl/02-conversion-only-aggregated.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-3-aggregation.sh
```

What happens:

- `catalog-tools` and `orders-tools` are both AI MCP Servers in
  `conversion-only` mode. They define tools but **don't** accept MCP
  traffic — they have no `config.server` block at all.
- `unified-mcp` is a `listener`-mode AI MCP Server whose `sources: [catalog-tools, orders-tools]`
  field pulls in every tool both of them define, merges them into a single
  catalog, and exposes it on one Route (`/unified/mcp`).
- One `tools/list` call against `/unified/mcp` returns tools from both
  backends. Kong routes each `tools/call` to the correct origin
  automatically.

This is the pattern you reach for once you have more than a couple of
internal APIs you want agents to use through one door.

## Flow 4 — `passthrough-listener`: front an existing MCP server

**Use case:** `legacy-mcp-server` is a real MCP server you don't own/can't
modify (think: a vendor's hosted MCP server, or a service team's own MCP
implementation). You still want Kong's authentication, rate limiting, and
MCP traffic observability in front of it.

```bash
kongctl apply -f kongctl/03-passthrough-listener.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-4-passthrough.sh
```

What happens: Kong does **no** tool conversion here. It terminates the MCP
Streamable HTTP connection on `/legacy/mcp`, forwards every `initialize`,
`tools/list`, and `tools/call` call verbatim to
`http://legacy-mcp-server:4003/mcp`, and streams the response back. The only
things that change for the client are the URL (now Kong's) and the fact that
Kong is now in the metrics/logs/ACL path.

## Flow 5 — `upstream-server` aggregated into a `listener`

**Use case:** same as Flow 3, but one of the "sources" is itself a *real* MCP
server (not a REST API Kong converts), aggregated alongside converted REST
tools, in one unified catalog.

```bash
kongctl apply -f kongctl/04-upstream-server-aggregation.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-5-upstream-aggregation.sh
```

What happens:

- `legacy-upstream` is an AI MCP Server in `upstream-server` mode pointed at
  `legacy-mcp-server:4003`. Unlike `passthrough-listener`, it doesn't serve
  traffic itself — it dynamically **fetches and caches** the legacy server's
  tool list for a `listener` to pull in.
- `catalog-tools-2` is a `conversion-only` AI MCP Server (same idea as Flow
  2) wrapping `catalog-api`.
- `all-tools-mcp` is the `listener` with
  `sources: [legacy-upstream, catalog-tools-2]`. One `tools/list` call
  against `/all-tools/mcp` returns tools from the real MCP server *and* the
  converted REST API side by side. If both expose a tool with the same name,
  Kong disambiguates with a `source-name/tool-name` prefix.

This is the "I have some real MCP servers and some REST APIs, I want one
MCP endpoint for all of it" end-state most teams land on.

## Flow 6 — Access control: AI Consumers, AI Consumer Groups, per-tool ACLs

**Use case:** not every caller should see every tool. Support staff should
read orders, not cancel them. A suspended account should see nothing.

```bash
kongctl apply -f kongctl/05-acl-tool-access.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-6-acl.sh
```

What happens:

- A `key-auth` AI Auth Strategy authenticates callers via an `apikey` header.
- Three AI Consumers (`alice`, `bob`, `carol`) are created, each generating
  its own API key, and placed into AI Consumer Groups (`admin`, `support`,
  `suspended`).
- The AI MCP Server's `access.default_tool_acls` denies `suspended` from
  everything by default.
- The destructive tool (`cancel-order`) carries its own `access.acls`
  overriding the default — only `admin` may call it.
- The test script calls `tools/list` and `tools/call` as each persona and
  shows: Alice (admin) can cancel orders, Bob (support) can list orders but
  gets `403 Forbidden` cancelling one, and Carol (suspended) sees an empty
  tool list.

This is enforced entirely by AI Gateway — `orders-api` has no idea any of
this access control exists.

---

## Kong Identity setup (required for Flows 7 and 8)

Flows 1–6 authenticate the *inbound* MCP client (`access.auth_strategies`,
`access.acls`). Flows 7 and 8 solve a different problem: authenticating
**Kong itself** to an upstream MCP server that requires its own credential
— regardless of who's calling Kong.

[Kong Identity](https://developer.konghq.com/identity/auth-servers/) is
Konnect's built-in OAuth2 authorization server. It isn't a `kongctl`
declarative resource (AI Gateway resources and Identity auth servers are
separate Konnect products) — it's provisioned through its own REST API.
This workshop uses it to issue a machine-to-machine (M2M) client
credentials grant that AI Gateway presents to `secure-legacy-mcp-server`.

```bash
./scripts/03-setup-kong-identity.sh
```

This script:

1. `POST /v1/auth-servers` — creates an auth server (`mcp-workshop`) and
   captures its `issuer` URL.
2. `POST /v1/auth-servers/$AUTH_SERVER_ID/clients` — creates an OAuth2
   client scoped to the `client_credentials` grant type only. Kong Identity
   generates the `client_id` / `client_secret` pair for you.
3. Resolves the `token_endpoint` via standard OIDC discovery
   (`{issuer}/.well-known/openid-configuration`) instead of assuming a URL
   shape.
4. Appends `IDENTITY_AUTH_SERVER_ID`, `ISSUER_URL`, `IDENTITY_AUDIENCE`,
   `IDENTITY_CLIENT_ID`, `IDENTITY_CLIENT_SECRET`, and
   `IDENTITY_TOKEN_ENDPOINT` to `.env`.

Rebuild `secure-legacy-mcp-server` so it picks up `ISSUER_URL` and starts
verifying tokens against Kong Identity's real JWKS instead of accepting any
non-empty bearer token:

```bash
docker compose up -d --build secure-legacy-mcp-server
```

Sanity-check the grant end-to-end, independent of Kong, before layering AI
Gateway on top:

```bash
./scripts/sanity-check-client-credentials.sh
```

This requests a token directly from `IDENTITY_TOKEN_ENDPOINT` using the
client credentials, then calls `secure-legacy-mcp-server` directly on
`:4004` with it. If this doesn't work, Flows 7/8 won't either — debug here
first.

## Flow 7 — `config.upstream.auth`: Kong authenticates to a protected upstream (passthrough)

**Use case:** `secure-legacy-mcp-server` is a real MCP server that requires
a valid OAuth2 bearer token on every request, including every `tools/call`.
The MCP client talking to Kong shouldn't need to know or carry that
credential — Kong should get its own and attach it when forwarding.

```bash
source .env
kongctl apply -f kongctl/06-upstream-auth-passthrough.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-7-upstream-auth.sh
```

What happens: the AI MCP Server's `config.upstream.auth` is set to
`type: credentials` with the `token_endpoint`, `client_id`, and
`client_secret` from Kong Identity. On the *first* proxied tool call, AI
Gateway performs the OAuth2 client credentials grant itself, caches the
access token, and attaches it as `Authorization: Bearer <token>` on every
request it forwards to `secure-legacy-mcp-server` — refreshing automatically
before it expires. A direct call to `:4004/mcp` with no token gets `401`;
the exact same call through Kong's `/secure-legacy` route succeeds, because
Kong is the one authenticating now, not the caller.

This is scoped to `passthrough-listener` (the only mode that forwards every
tool CALL to a single upstream service itself). Compare to Flow 8, which
authenticates a *different* request — the tool-list fetch, not the tool
call — on an `upstream-server`.

**Known limitation (see the header comment in
`kongctl/06-upstream-auth-passthrough.yaml` for the full writeup):** as of
kongctl 1.15.1–1.20.2 / AI Gateway 2.2.0, `config.upstream.auth` only
supports `type: aws` (AWS IAM / SigV4). There is no `credentials` member in
the schema for OAuth2 client credentials, so the description above is the
intended behavior, not what currently ships — `./scripts/test-flow-7-upstream-auth.sh`
demonstrates the passthrough mechanics with *no* upstream auth applied, and
every `tools/call` against it 401s. **Flow 9, below, is the working
replacement** for exactly this use case, using a `request-callout` AI
Policy instead of `config.upstream.auth`.

## Flow 8 — `config.server.tools_list_auth`: authenticating tool discovery on an aggregated upstream

**Use case:** same protected backend, but this time it's one source among
several in an aggregated `listener` endpoint (like Flow 5). An
`upstream-server` AI MCP Server doesn't forward tool calls itself — the
`listener` that aggregates it does that, routing each call to the right
backend. But the `upstream-server` DOES make one call on its own: fetching
the protected backend's tool list to hand to the listener. That call needs
its own credential.

```bash
kongctl apply -f kongctl/07-tools-list-auth-upstream-server.yaml --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-8-tools-list-auth.sh
```

What happens:

- `secure-legacy-upstream` is an `upstream-server` AI MCP Server with
  `config.server.tools_list_auth` set to the same `type: credentials` shape
  as Flow 7. AI Gateway uses it **only** to authenticate the `tools/list`
  call it makes against `secure-legacy-mcp-server` to discover its tools —
  it caches that list for `config.tools_cache_ttl_seconds` (60s here).
- `catalog-tools-3` is a plain, unauthenticated `conversion-only` wrapper
  around `catalog-api` — included to show an authenticated and an
  unauthenticated source living side by side in one aggregation.
- `secure-all-tools-mcp` is the `listener` aggregating both. Its
  `tools/list` call returns tools from the protected upstream (fetched
  using the cached, auto-refreshed client-credentials token) and the plain
  REST API, merged into one catalog — the caller never sees that one half
  of this came from an authenticated source and the other didn't.

**The key distinction from Flow 7:** `config.upstream.auth` authenticates
*every tool call* forwarded to a single upstream on a `passthrough-listener`.
`config.server.tools_list_auth` authenticates *only the one-time (then
cached) tool-list discovery call* an `upstream-server` makes for a
`listener` to aggregate. Neither credential is ever exposed to, or required
from, the MCP client calling Kong.

## Flow 9 — `request-callout` AI Policy: the working fix for Flow 7's gap

**Use case:** the Flow 7 use case — authenticate every forwarded
`tools/call` on a `passthrough-listener` with an OAuth2 client credentials
grant — but using a mechanism that actually works today.

```bash
source .env
kongctl apply -f kongctl/08-request-callout-upstream-auth.yaml --base-dir . --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-9-request-callout-upstream-auth.sh
```

What happens: `upstream-oauth2-callout` is a `request-callout` [AI
Policy](https://developer.konghq.com/ai-gateway/policies/request-callout/)
— the AI Gateway 2.x equivalent of the [Request Callout
plugin](https://developer.konghq.com/plugins/request-callout/) — attached
to `secure-legacy-callout-mcp` (another `passthrough-listener` pointed at
`secure-legacy-mcp-server`, same as Flow 7) via its `policies` field. On
every proxied request, before Kong forwards the tool call upstream, the
policy:

1. Runs a `callouts` entry that `POST`s a `client_credentials` grant to
   `IDENTITY_TOKEN_ENDPOINT` (Kong Identity, the same auth server Flows 7
   and 8 use). The request body has to be `application/x-www-form-urlencoded`
   per RFC 6749 §4.4.2, and the plugin's declarative body field only
   supports JSON — so the body is built with a `by_lua` snippet
   (`ngx.encode_args(...)`), which is the plugin's own documented pattern
   for this exact case.
2. Reads `client_id` / `client_secret` / `audience` via
   `kong.vault.get("{vault://env/...}")` against the Data Plane container's
   own environment, rather than putting them in the YAML — Kong's built-in
   `env` vault backend needs no separate Vault entity, and the secret is
   never written into the policy config synced to Konnect.
3. Caches the resulting token in memory for 250 seconds (just under the
   300s `access_token_duration` Kong Identity issues it with), so Kong
   doesn't request a fresh token on every single tool call.
4. Attaches the cached token as `Authorization: Bearer
   $(callouts.identity_token.response.body.access_token)` on the request it
   forwards upstream. (The callout is named `identity_token`, not
   `identity-token` — the plugin's `$(...)` expressions are parsed as Lua,
   where a hyphen in an identifier is read as subtraction, not punctuation.
   `identity-token` silently becomes `identity - token`, which fails with
   `attempt to index global 'token' (a nil value)`.)

Unlike Flow 7, every `tools/call` against `/oauth-callout-upstream` succeeds
— the same way a direct call to `secure-legacy-mcp-server` with a manually
fetched token does in `scripts/sanity-check-client-credentials.sh`. This
AI Policy is scoped to AI MCP Servers (also to AI Models, AI Agents, AI
Consumers, AI Consumer Groups, and globally) and runs on MCP traffic before
tool invocation — see
[its policy priority](https://developer.konghq.com/ai-gateway/policies/request-callout/reference/)
— so, unlike `config.server.tools_list_auth`, it isn't limited to the
one-time tool-list fetch; it applies to every forwarded `tools/call` too.

---

## Flow 10 — dual-IdP `conversion-listener`: Kong Identity in, Keycloak out

**Use case:** your upstream is a **plain REST API**, not an MCP server, so
this is `conversion-listener`, not `passthrough-listener` like Flows 7-9.
The MCP client authenticates to Kong with a JWT from one IdP (**Kong
Identity**, external). Kong authenticates itself to the upstream with a
completely different, Kong-managed credential from a **different** IdP
(**Keycloak**, internal). Neither side ever sees the other's token:

```
            Kong Identity JWT                 Keycloak JWT
MCP client ───────────────────▶  Kong  ───────────────────▶  secure-catalog-api
(external IdP: is this caller         (internal IdP: how Kong
 allowed to call this endpoint?)        authenticates itself)
```

```bash
source .env
kongctl apply -f kongctl/09-dual-idp-conversion.yaml --base-dir . --auto-approve --pat "$KONNECT_TOKEN"
./scripts/test-flow-10-dual-idp-conversion.sh
```

**Inbound (external IdP, Kong Identity).** `scripts/04-setup-flow10-inbound-identity.sh`
provisions a **second**, separate Kong Identity auth server/client from the
one Flows 7-9 use — that one's audience (`mcp-workshop-upstream`) identifies
tokens Kong mints *for itself*; this one's audience
(`mcp-workshop-inbound-mcp`) identifies tokens an *MCP client* mints for
itself to call Kong. Keeping them on separate auth servers means a token
minted for one audience can never be replayed against the other. An
`openid-connect` [AI Auth Strategy](https://developer.konghq.com/ai-gateway/entities/ai-auth-strategy/)
(`inbound-identity-oidc`) validates the bearer JWT against that auth
server's issuer and required audience, attached to the `conversion-listener`
via `access.auth_strategies` — the same field Flow 6 uses for `key-auth`.

**Outbound (internal IdP, Keycloak).** The upstream, `secure-catalog-api`,
is a plain REST API (same product data as `catalog-api`) that requires a
valid JWT issued by **Keycloak** — a separate `keycloak` docker-compose
service with a realm and confidential client declared in
`keycloak/realm-export.json`, imported at startup. Critically,
`config.upstream.auth` — Flow 7's AWS-SigV4-only setting — **isn't even an
option on `conversion-listener`**: per Kong's docs, it only applies to
modes that proxy directly to an upstream in passthrough fashion, and the
only mode listed is `passthrough-listener`. So outbound auth reuses Flow
9's `request-callout` AI Policy mechanism verbatim, just pointed at
Keycloak's token endpoint instead of Kong Identity's — same `by_lua` form
encoding, same `kong.vault.get("{vault://env/...}")` pattern reading
`KEYCLOAK_CLIENT_ID` / `KEYCLOAK_CLIENT_SECRET` from the Data Plane
container's own environment, same 250s memory cache, same `Authorization`
header injection on the forwarded request.

`secure-catalog-api` validates the token's signature and issuer against
Keycloak's JWKS (standard OIDC discovery, same `jose` library pattern as
`secure-legacy-mcp-server`), then checks the `azp` (authorized party) claim
matches `ai-gateway-upstream-client` — Keycloak's `client_credentials`
grant sets `aud` to `account` by default, not the requesting client, so
`azp` is the standard Keycloak claim for "which client was this token
issued to."

The test script proves all four quadrants: no token against Kong 401s; a
valid Kong Identity token against Kong succeeds (and the policy's Keycloak
token rides along, invisibly, on the backend call); that *same* Kong
Identity token replayed directly against `secure-catalog-api` 401s (wrong
issuer, wrong IdP entirely); and no token at all against `secure-catalog-api`
also 401s. The two credentials are never interchangeable.

---

## Cleanup

```bash
docker compose down -v
kongctl delete -f kongctl/09-dual-idp-conversion.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/08-request-callout-upstream-auth.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/07-tools-list-auth-upstream-server.yaml --auto-approve --pat "$KONNECT_TOKEN"

kongctl delete -f kongctl/06-upstream-auth-passthrough.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/05-acl-tool-access.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/04-upstream-server-aggregation.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/03-passthrough-listener.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/02-conversion-only-aggregated.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/01-conversion-listener.yaml --auto-approve --pat "$KONNECT_TOKEN"
kongctl delete -f kongctl/00-ai-gateway.yaml --auto-approve --pat "$KONNECT_TOKEN"
```

(Or, since every resource shares one namespace, `kongctl sync` against an
empty file / use `kongctl delete` per-ref — see
`kongctl/declarative` docs for namespace-wide teardown options.)

Kong Identity's auth servers aren't part of the `kongctl` namespace — delete
them separately via their own API if you want a full teardown. There are
**two** of them now: the one `scripts/03-setup-kong-identity.sh` created
(Flows 7-9's outbound credential) and the one
`scripts/04-setup-flow10-inbound-identity.sh` created (Flow 10's inbound
credential). `force=true` is required on both: each still has an OAuth2
client attached to it, and a plain `DELETE` 400s with `"cannot delete auth
server with associated resources: [clients]"` otherwise.

```bash
source .env
curl -X DELETE "https://us.api.konghq.com/v1/auth-servers/$IDENTITY_AUTH_SERVER_ID?force=true" \
  -H "Authorization: Bearer $KONNECT_TOKEN"
curl -X DELETE "https://us.api.konghq.com/v1/auth-servers/$INBOUND_AUTH_SERVER_ID?force=true" \
  -H "Authorization: Bearer $KONNECT_TOKEN"
```

## Reference material

- [AI MCP Servers entity](https://developer.konghq.com/ai-gateway/entities/ai-mcp-server/)
- [Using kongctl to manage AI Gateway](https://developer.konghq.com/ai-gateway/kongctl/)
- [AI Gateway architecture](https://developer.konghq.com/ai-gateway/architecture/)
- [Map a RESTful API to MCP tools](https://developer.konghq.com/ai-gateway/map-api-to-mcp-tools/)
- [Aggregate MCP tools from multiple AI MCP Server entities](https://developer.konghq.com/ai-gateway/aggregate-mcp-tools/)
- [Control MCP tool access with AI Consumer and AI Consumer Group ACLs](https://developer.konghq.com/ai-gateway/use-access-controls-for-mcp-tools/)
- [AI MCP Proxy plugin](https://developer.konghq.com/plugins/ai-mcp-proxy/) (self-managed Kong Gateway equivalent)
- [Request Callout AI Policy](https://developer.konghq.com/ai-gateway/policies/request-callout/) ([config reference](https://developer.konghq.com/ai-gateway/policies/request-callout/reference/))
- [Request Callout plugin](https://developer.konghq.com/plugins/request-callout/) (self-managed Kong Gateway equivalent; see its ["request a token and insert it"](https://developer.konghq.com/plugins/request-callout/examples/request-and-insert-token/) example)
- [MCP specification — Streamable HTTP transport](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports#streamable-http)
- [Kong Identity authorization servers, claims, scopes, and clients](https://developer.konghq.com/identity/auth-servers/)
- [Authenticate OAuth clients with a Kong Identity authorization server](https://developer.konghq.com/how-to/authenticate-oauth-clients-with-kong-identity/)
- [Secure AI Agent traffic with an AI Auth Strategy and Kong Identity](https://developer.konghq.com/ai-gateway/secure-ai-agent-with-oidc/)
- [AI Auth Strategies entity (key-auth / openid-connect)](https://developer.konghq.com/ai-gateway/entities/ai-auth-strategy/)
- [OpenID Connect authentication with AI Gateway 2.0](https://developer.konghq.com/ai-gateway/openid-connect/)
- [Secure Internal MCP Gateway cookbook (openid-connect + conversion-listener)](https://developer.konghq.com/cookbooks/secure-internal-mcp-gateway/)
- [Keycloak documentation](https://www.keycloak.org/documentation)
