// secure-legacy-mcp-server — same idea as legacy-mcp-server, but this one
// requires a valid OAuth2 bearer token on every request. It represents a
// real upstream MCP server protected by machine-to-machine (M2M)
// authentication — exactly the case `config.server.tools_list_auth`
// (for upstream-server mode) and `config.upstream.auth` (for
// passthrough-listener mode) exist to solve.
//
// Token validation is real: it fetches the issuer's JWKS and verifies the
// JWT signature + issuer + audience with `jose`. The token itself is
// expected to come from a Kong Identity auth server using the OAuth2
// client credentials grant (see scripts/03-setup-kong-identity.sh).
const express = require("express");
const { randomUUID } = require("node:crypto");
const { AsyncLocalStorage } = require("node:async_hooks");
const { McpServer } = require("@modelcontextprotocol/sdk/server/mcp.js");
const {
  StreamableHTTPServerTransport,
} = require("@modelcontextprotocol/sdk/server/streamableHttp.js");
const { z } = require("zod");
const { createRemoteJWKSet, jwtVerify } = require("jose");

const PORT = process.env.PORT || 4004;
const ISSUER_URL = process.env.ISSUER_URL || "";
const AUDIENCE = process.env.AUDIENCE || undefined;
// Allows running this backend standalone (no issuer configured yet) during
// the first pass of the workshop, before Kong Identity is set up.
const AUTH_REQUIRED = process.env.AUTH_REQUIRED !== "false";

let jwksReady = null;

// req.authClaims (set by requireAuth) isn't visible inside the MCP SDK's
// tool handlers, which only receive the SDK's own `extra` context — not
// the Express `req`. Thread the verified claims through per-request via
// AsyncLocalStorage instead, so the `whoami` tool can read them.
const authClaimsStorage = new AsyncLocalStorage();

// Standard OIDC discovery: resolve jwks_uri from
// {issuer}/.well-known/openid-configuration instead of guessing the path,
// since different IdPs (including Kong Identity) can expose it differently.
async function initJwks() {
  if (!ISSUER_URL) return null;
  const discoveryUrl = `${ISSUER_URL.replace(/\/$/, "")}/.well-known/openid-configuration`;
  const res = await fetch(discoveryUrl);
  if (!res.ok) {
    throw new Error(`OIDC discovery failed: ${discoveryUrl} -> HTTP ${res.status}`);
  }
  const doc = await res.json();
  const jwks = createRemoteJWKSet(new URL(doc.jwks_uri));
  console.log(`[secure-legacy-mcp-server] verifying tokens against jwks_uri=${doc.jwks_uri}`);
  return jwks;
}

if (ISSUER_URL) {
  jwksReady = initJwks().catch((err) => {
    console.error(`[secure-legacy-mcp-server] JWKS init failed: ${err.message}`);
    return null;
  });
} else {
  console.warn(
    "[secure-legacy-mcp-server] ISSUER_URL not set — AUTH_REQUIRED=" +
      AUTH_REQUIRED +
      " (token signature cannot be verified without an issuer)"
  );
}

async function verifyBearer(req) {
  const header = req.headers["authorization"] || "";
  const [scheme, token] = header.split(" ");
  if (scheme !== "Bearer" || !token) {
    throw new Error("missing Authorization: Bearer <token> header");
  }
  const jwks = jwksReady ? await jwksReady : null;
  if (!jwks) {
    // No issuer configured (or discovery failed): accept any non-empty
    // bearer token. Used only for local smoke-testing before Kong Identity
    // is wired up — never do this in a real deployment.
    return { sub: "unverified" };
  }
  const { payload } = await jwtVerify(token, jwks, {
    issuer: ISSUER_URL,
    audience: AUDIENCE,
  });
  return payload;
}

function buildServer() {
  const server = new McpServer({
    name: "secure-legacy-inventory-mcp",
    version: "1.0.0",
  });

  server.registerTool(
    "get-server-time",
    {
      title: "Get server time",
      description: "Returns the secure legacy system's current UTC time.",
      inputSchema: {},
    },
    async () => ({
      content: [{ type: "text", text: new Date().toISOString() }],
    })
  );

  server.registerTool(
    "legacy-inventory-lookup",
    {
      title: "Legacy inventory lookup (secured)",
      description:
        "Looks up stock count for a SKU in the legacy warehouse system. " +
        "Requires a valid OAuth2 client-credentials access token.",
      inputSchema: { sku: z.string().describe("Warehouse SKU, e.g. WH-100") },
    },
    async ({ sku }) => {
      const stock = { "WH-100": 42, "WH-200": 0, "WH-300": 17 };
      const count = stock[sku];
      return {
        content: [
          {
            type: "text",
            text:
              count === undefined
                ? `Unknown SKU: ${sku}`
                : `${sku} has ${count} units in the secure legacy warehouse.`,
          },
        ],
      };
    }
  );

  server.registerTool(
    "whoami",
    {
      title: "Whoami",
      description: "Returns the identity claims from the bearer token this request authenticated with.",
      inputSchema: {},
    },
    async () => ({
      content: [
        {
          type: "text",
          text: JSON.stringify(authClaimsStorage.getStore() || {}, null, 2),
        },
      ],
    })
  );

  return server;
}

const app = express();
app.use(express.json());

app.use((req, res, next) => {
  console.log(`[secure-legacy-mcp-server] ${req.method} ${req.path}`);
  next();
});

const transports = {};

async function requireAuth(req, res, next) {
  if (!AUTH_REQUIRED) return next();
  try {
    const claims = await verifyBearer(req);
    req.authClaims = claims;
    next();
  } catch (err) {
    console.warn(`[secure-legacy-mcp-server] 401: ${err.message}`);
    res
      .status(401)
      .set("WWW-Authenticate", `Bearer realm="secure-legacy-mcp-server"`)
      .json({ error: "unauthorized", message: err.message });
  }
}

app.post("/mcp", requireAuth, async (req, res) => {
  const sessionId = req.headers["mcp-session-id"];
  let transport;

  if (sessionId && transports[sessionId]) {
    transport = transports[sessionId];
  } else {
    transport = new StreamableHTTPServerTransport({
      sessionIdGenerator: () => randomUUID(),
      onsessioninitialized: (sid) => {
        transports[sid] = transport;
        console.log(`[secure-legacy-mcp-server] session initialized: ${sid}`);
      },
    });
    transport.onclose = () => {
      if (transport.sessionId) delete transports[transport.sessionId];
    };
    const server = buildServer();
    await server.connect(transport);
  }

  await authClaimsStorage.run(req.authClaims || {}, () =>
    transport.handleRequest(req, res, req.body)
  );
});

app.get("/mcp", requireAuth, async (req, res) => {
  const sessionId = req.headers["mcp-session-id"];
  const transport = sessionId && transports[sessionId];
  if (!transport) {
    res.status(400).send("Unknown or missing session");
    return;
  }
  await transport.handleRequest(req, res);
});

app.get("/healthz", (req, res) => res.send("ok"));

app.listen(PORT, () => {
  console.log(`secure-legacy-mcp-server listening on :${PORT}/mcp (AUTH_REQUIRED=${AUTH_REQUIRED})`);
});
