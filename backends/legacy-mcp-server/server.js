// legacy-mcp-server — a REAL MCP server built with the official TypeScript
// SDK, speaking the Streamable HTTP transport. This represents a
// third-party or legacy MCP server that Kong AI Gateway does NOT generate —
// it is fronted as-is via `passthrough-listener` (Flow 4) or registered
// into an aggregation pool via `upstream-server` (Flow 5).
//
// It is intentionally NOT a Kong component. If you deleted Kong entirely,
// this server would still work exactly the same, reachable directly on
// :4003/mcp.
const express = require("express");
const { randomUUID } = require("node:crypto");
const { McpServer } = require("@modelcontextprotocol/sdk/server/mcp.js");
const {
  StreamableHTTPServerTransport,
} = require("@modelcontextprotocol/sdk/server/streamableHttp.js");
const { z } = require("zod");

const PORT = process.env.PORT || 4003;

function buildServer() {
  const server = new McpServer({
    name: "legacy-inventory-mcp",
    version: "1.0.0",
  });

  server.registerTool(
    "get-server-time",
    {
      title: "Get server time",
      description: "Returns the legacy system's current UTC time.",
      inputSchema: {},
    },
    async () => ({
      content: [{ type: "text", text: new Date().toISOString() }],
    })
  );

  server.registerTool(
    "legacy-inventory-lookup",
    {
      title: "Legacy inventory lookup",
      description:
        "Looks up stock count for a SKU in the legacy warehouse system " +
        "(a system that predates REST APIs and only this MCP server can talk to).",
      inputSchema: { sku: z.string().describe("Warehouse SKU, e.g. WH-100") },
    },
    async ({ sku }) => {
      const stock = {
        "WH-100": 42,
        "WH-200": 0,
        "WH-300": 17,
      };
      const count = stock[sku];
      return {
        content: [
          {
            type: "text",
            text:
              count === undefined
                ? `Unknown SKU: ${sku}`
                : `${sku} has ${count} units in the legacy warehouse.`,
          },
        ],
      };
    }
  );

  server.registerTool(
    "echo",
    {
      title: "Echo",
      description: "Echoes back the provided message. Useful for smoke-testing the connection.",
      inputSchema: { message: z.string() },
    },
    async ({ message }) => ({
      content: [{ type: "text", text: `legacy-mcp-server says: ${message}` }],
    })
  );

  return server;
}

const app = express();
app.use(express.json());

// Stateful session map, per the MCP Streamable HTTP spec.
const transports = {};

app.post("/mcp", async (req, res) => {
  const sessionId = req.headers["mcp-session-id"];
  let transport;

  if (sessionId && transports[sessionId]) {
    transport = transports[sessionId];
  } else {
    transport = new StreamableHTTPServerTransport({
      sessionIdGenerator: () => randomUUID(),
      onsessioninitialized: (sid) => {
        transports[sid] = transport;
        console.log(`[legacy-mcp-server] session initialized: ${sid}`);
      },
    });
    transport.onclose = () => {
      if (transport.sessionId) delete transports[transport.sessionId];
    };
    const server = buildServer();
    await server.connect(transport);
  }

  await transport.handleRequest(req, res, req.body);
});

app.get("/mcp", async (req, res) => {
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
  console.log(`legacy-mcp-server (real MCP server) listening on :${PORT}/mcp`);
});
