// customer-api — stands in for a wide (~250 field) customer record API.
// Only four fields (chargeType, networkType, customerCategory,
// customerSubcategory) are needed to derive a customer type; everything else
// is PII-style filler that must never reach the agent/LLM.
const express = require("express");
const app = express();
const PORT = process.env.PORT || 4005;

const customers = {
  "0400000001": { chargeType: "prepaid", networkType: "CGO", customerCategory: "consumer", customerSubcategory: "standard" },
  "0400000002": { chargeType: "postpaid", networkType: "CGO", customerCategory: "consumer", customerSubcategory: "standard" },
  "0400000003": { chargeType: "prepaid", networkType: "GSM", customerCategory: "business", customerSubcategory: "sme" },
  "0400000004": { chargeType: "postpaid", networkType: "GSM", customerCategory: "business", customerSubcategory: "enterprise" },
};

function record(msisdn, core) {
  const rec = { msisdn, ...core };
  for (let i = 0; i < 245; i++) rec[`attr_${String(i).padStart(3, "0")}`] = `SECRET-PII-${msisdn}-${i}`;
  rec.fullName = "Jane Citizen";
  rec.email = "jane@example.com";
  return rec;
}

app.get("/customers/:msisdn", (req, res) => {
  const core = customers[req.params.msisdn];
  if (!core) return res.status(404).json({ error: "customer not found" });
  res.json(record(req.params.msisdn, core));
});

app.get("/healthz", (req, res) => res.send("ok"));
app.listen(PORT, () => console.log(`customer-api listening on :${PORT}`));
