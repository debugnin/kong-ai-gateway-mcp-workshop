// orders-api — a plain REST API. Includes one destructive endpoint
// (cancel) used in the Flow 6 ACL demo to show "read" vs "write" tool
// permissions.
const express = require("express");
const app = express();
app.use(express.json());
const PORT = process.env.PORT || 4002;

let orders = [
  { id: "ord_1001", customer: "acme-corp", status: "processing", total: 499.0 },
  { id: "ord_1002", customer: "globex", status: "shipped", total: 129.5 },
  { id: "ord_1003", customer: "initech", status: "processing", total: 899.99 },
];

app.use((req, res, next) => {
  console.log(`[orders-api] ${req.method} ${req.path}`);
  next();
});

app.get("/orders", (req, res) => {
  const { status } = req.query;
  const result = status ? orders.filter((o) => o.status === status) : orders;
  res.json(result);
});

app.get("/orders/:id", (req, res) => {
  const order = orders.find((o) => o.id === req.params.id);
  if (!order) return res.status(404).json({ error: "not found" });
  res.json(order);
});

app.post("/orders/:id/cancel", (req, res) => {
  const order = orders.find((o) => o.id === req.params.id);
  if (!order) return res.status(404).json({ error: "not found" });
  order.status = "cancelled";
  res.json(order);
});

app.get("/healthz", (req, res) => res.send("ok"));

app.listen(PORT, () => console.log(`orders-api listening on :${PORT}`));
