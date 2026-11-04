// catalog-api — a plain REST API with no knowledge of MCP or Kong.
// Stands in for "a service your team already owns."
const express = require("express");
const app = express();
const PORT = process.env.PORT || 4001;

const products = [
  { id: 1, name: "Kong Gateway License", category: "software", price: 0, inStock: true },
  { id: 2, name: "Konnect Enterprise Seat", category: "software", price: 0, inStock: true },
  { id: 3, name: "AI Gateway Add-on", category: "software", price: 0, inStock: true },
  { id: 4, name: "Insomnia Pro", category: "tooling", price: 5, inStock: false },
];

app.use((req, res, next) => {
  console.log(`[catalog-api] ${req.method} ${req.path}`);
  next();
});

app.get("/products", (req, res) => {
  const { category } = req.query;
  const result = category
    ? products.filter((p) => p.category === category)
    : products;
  res.json(result);
});

app.get("/products/:id", (req, res) => {
  const product = products.find((p) => p.id === Number(req.params.id));
  if (!product) return res.status(404).json({ error: "not found" });
  res.json(product);
});

app.get("/healthz", (req, res) => res.send("ok"));

app.listen(PORT, () => console.log(`catalog-api listening on :${PORT}`));
