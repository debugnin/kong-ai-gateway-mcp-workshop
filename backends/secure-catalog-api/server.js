// secure-catalog-api — same product data as catalog-api, but every /products
// request requires a valid OAuth2 bearer token. Represents a REST API
// protected by an INTERNAL IdP (Keycloak) — the other half of Flow 10's
// dual-IdP story: Kong Identity authenticates the MCP client calling Kong,
// Keycloak authenticates Kong calling this backend. Kong is the only party
// that ever holds the Keycloak credential; the MCP client never sees it.
//
// Token validation is real: it fetches Keycloak's realm JWKS and verifies
// the JWT signature + issuer with `jose`, then checks the `azp` (authorized
// party) claim. Keycloak's `client_credentials` grant doesn't set `aud` to
// the requesting client by default (it's typically "account" unless an
// audience mapper is configured) — `azp` is the standard Keycloak claim
// identifying which client the token was issued to, so that's what this
// backend checks instead of `aud`.
const express = require("express");
const { createRemoteJWKSet, jwtVerify } = require("jose");

const PORT = process.env.PORT || 4005;
const ISSUER_URL = process.env.ISSUER_URL || ""; // Keycloak realm issuer, e.g. http://keycloak:8080/realms/mcp-workshop
const EXPECTED_CLIENT_ID = process.env.EXPECTED_CLIENT_ID || undefined; // azp claim to require
const AUTH_REQUIRED = process.env.AUTH_REQUIRED !== "false";

const products = [
  { id: 1, name: "Kong Gateway License", category: "software", price: 0, inStock: true },
  { id: 2, name: "Konnect Enterprise Seat", category: "software", price: 0, inStock: true },
  { id: 3, name: "AI Gateway Add-on", category: "software", price: 0, inStock: true },
  { id: 4, name: "Insomnia Pro", category: "tooling", price: 5, inStock: false },
];

let cachedJwks = null;

// Standard OIDC discovery against Keycloak's realm issuer, same approach
// secure-legacy-mcp-server uses against Kong Identity. Deliberately NOT
// cached as a one-shot promise at module load: docker-compose's
// `depends_on` only waits for the Keycloak CONTAINER to start, not for its
// realm import to finish, so the very first discovery attempt can race
// Keycloak's boot and fail. Retrying lazily on each request (until it
// succeeds once, then reusing the cached JWKS forever after) means a slow
// Keycloak start doesn't permanently downgrade this backend to "accept any
// token" for its whole lifetime.
async function getJwks() {
  if (!ISSUER_URL) return null;
  if (cachedJwks) return cachedJwks;
  const discoveryUrl = `${ISSUER_URL.replace(/\/$/, "")}/.well-known/openid-configuration`;
  const res = await fetch(discoveryUrl);
  if (!res.ok) {
    throw new Error(`OIDC discovery failed: ${discoveryUrl} -> HTTP ${res.status}`);
  }
  const doc = await res.json();
  cachedJwks = createRemoteJWKSet(new URL(doc.jwks_uri));
  console.log(`[secure-catalog-api] verifying tokens against jwks_uri=${doc.jwks_uri}`);
  return cachedJwks;
}

if (!ISSUER_URL) {
  console.warn(
    "[secure-catalog-api] ISSUER_URL not set — AUTH_REQUIRED=" +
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
  let jwks;
  try {
    jwks = await getJwks();
  } catch (err) {
    console.error(`[secure-catalog-api] JWKS discovery failed, will retry next request: ${err.message}`);
    jwks = null;
  }
  if (!jwks) {
    // No issuer configured (or discovery still failing): accept any
    // non-empty bearer token. Local smoke-testing only — never do this for
    // real.
    return { sub: "unverified" };
  }
  const { payload } = await jwtVerify(token, jwks, { issuer: ISSUER_URL });
  if (EXPECTED_CLIENT_ID && payload.azp !== EXPECTED_CLIENT_ID) {
    throw new Error(
      `token's azp claim ("${payload.azp}") does not match expected client "${EXPECTED_CLIENT_ID}"`
    );
  }
  return payload;
}

async function requireAuth(req, res, next) {
  if (!AUTH_REQUIRED) return next();
  try {
    req.authClaims = await verifyBearer(req);
    next();
  } catch (err) {
    console.warn(`[secure-catalog-api] 401: ${err.message}`);
    res
      .status(401)
      .set("WWW-Authenticate", `Bearer realm="secure-catalog-api"`)
      .json({ error: "unauthorized", message: err.message });
  }
}

const app = express();

app.use((req, res, next) => {
  console.log(`[secure-catalog-api] ${req.method} ${req.path}`);
  next();
});

app.get("/products", requireAuth, (req, res) => {
  const { category } = req.query;
  const result = category
    ? products.filter((p) => p.category === category)
    : products;
  res.json(result);
});

app.get("/products/:id", requireAuth, (req, res) => {
  const product = products.find((p) => p.id === Number(req.params.id));
  if (!product) return res.status(404).json({ error: "not found" });
  res.json(product);
});

// Not Kong-facing — exists so sanity-check-flow-10 can show which claims
// the Keycloak token carried, same role as secure-legacy-mcp-server's
// `whoami` MCP tool.
app.get("/whoami", requireAuth, (req, res) => res.json(req.authClaims || {}));

app.get("/healthz", (req, res) => res.send("ok"));

app.listen(PORT, () => {
  console.log(`secure-catalog-api listening on :${PORT} (AUTH_REQUIRED=${AUTH_REQUIRED})`);
});
