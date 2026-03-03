---
name: guidelines-lookup
description: Look up guideline details for JSONata transformations
---

# Guidelines Lookup

How to query and navigate guideline data for JSONata transformation work.

---

## Guideline JSON Structure

Each entry in the guideline JSON array has:

```json
{
  "path": "transactionSets.*.BAK.*.BAK02",
  "orderfulPath": "...acknowledgmentTypeCode",
  "nodeType": "element",
  "use": "mandatory",
  "parameters": {
    "codes": [{"value": "AC", "description": "..."}],
    "conditionalUse": { "if": {...}, "then": "mandatory", "else": "optional" },
    "maxUse": 1,
    "maxLoop": 100000
  },
  "notes": "Partner-specific instructions"
}
```

Key fields:

- `path` — EDI segment path (e.g., `transactionSets.*.BAK.*.BAK02`)
- `orderfulPath` — Orderful JSON field name (matches validation error paths)
- `nodeType` — `element`, `segment`, or `loop`
- `use` — `mandatory`, `optional`, or `conditional`
- `parameters.codes` — Valid code values for the field
- `parameters.conditionalUse` — Rules for when conditional fields become mandatory
- `notes` — Partner-specific requirements and instructions

**Pay attention to `notes` fields** — they often specify:

- Where to source data from (e.g., "Use PO date from 850 BEG05")
- Business rules for conditional fields
- Partner-specific value expectations

---

## Querying via API

Use the `getGuidelines.sh` script:

```bash
# Get all guideline details
./getGuidelines.sh \
  -g <GUIDELINE_SET_ID>

# Filter by path using Orderful segment notation
./getGuidelines.sh \
  -g <GUIDELINE_SET_ID> \
  -f <ORDERFUL_PATH>
```

When filtering with `-f`, use Orderful JSON field names:

```bash
./getGuidelines.sh -g 110503 -f transactionSets.*.beginningSegmentForPurchaseOrderAcknowledgment
```

**CRITICAL: If the guideline API returns an error (authorization error, connection error, etc.), STOP immediately and report the error to the user.** Do NOT continue with workarounds, guessing, trial-and-error, or assumptions about allowed codes.

---

## Reading Local Guideline JSON Files

Each guideline set directory contains the full guideline data as a JSON file (e.g., `data/guideline-sets/855_to_<partner>/<guideline_set_id>.json`).

The guideline JSON is a flat array — do **not** read it top-to-bottom. Use targeted searches instead.

This avoids making many individual `getGuidelines.sh` API calls. Use `getGuidelines.sh` for targeted lookups when you need to re-check a specific field.

---

## Common Lookup Patterns

**Look up allowed codes for a specific field**

The JSONata outputs Orderful JSON, so use the output field name (matching `orderfulPath`) as your primary lookup key:

```
Grep: "acknowledgmentTypeCode" in the guideline file → find the entry → read parameters.codes
```

**Find all conditional rules**

```
Grep: "conditionalUse" in the guideline file → review each entry
```

**Find all mandatory elements**

```
Grep: "\"use\": \"mandatory\"" in the guideline file
```

**Find all optional elements**

```
Grep: "\"use\": \"optional\"" in the guideline file → filter to nodeType = "element"
```

**Find loop/segment definitions**

```
Grep: "\"nodeType\": \"loop\"" or "\"nodeType\": \"segment\"" in the guideline file
```

---

## Matching Validation Errors to Guidelines

Validation errors use Orderful JSON field names in their paths:

- `transactionSets.0.beginningSegmentForPurchaseOrderAcknowledgment.0.acknowledgmentTypeCode: "AP" is not a valid input`

The guideline JSON `orderfulPath` uses the same field names (with `*` instead of indices):

- BAK02 → `transactionSets.*.beginningSegmentForPurchaseOrderAcknowledgment.*.acknowledgmentTypeCode`
- PO106 → `transactionSets.*.PO1_loop.*.baselineItemData.*.productServiceIDQualifier`

This provides a direct match for cross-referencing guideline rules against validation errors.

---

## Environment

- `TOKEN` — Required for all `getGuidelines.sh` API calls
- `API_URL` — Optional, defaults to `https://api.orderful.com`