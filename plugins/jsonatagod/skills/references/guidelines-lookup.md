# Guidelines lookup guides

Each entry in the guideline JSON array has:

```json
{
  "path": "transactionSets.*.BAK.*.BAK02",     // EDI segment path
  "orderfulPath": "...acknowledgmentTypeCode",  // Orderful JSON field name
  "nodeType": "element",                        // element | segment | loop
  "use": "mandatory",                           // mandatory | optional | conditional
  "parameters": {
    "codes": [{"value": "AC", "description": "..."}],  // Allowed values
    "conditionalUse": { "if": {...}, "then": "mandatory", "else": "optional" },
    "maxUse": 1,
    "maxLoop": 100000
  },
  "notes": "Partner-specific instructions"
}
```

The guideline JSON is a flat array — do **not** read it top-to-bottom. Use targeted searches instead.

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

**Find all optional elements** (for dimension 11)

```
Grep: "\"use\": \"optional\"" in the guideline file → filter to nodeType = "element"
```

**Find loop/segment definitions** (for dimension 3 — array coercion)

```
Grep: "\"nodeType\": \"loop\"" or "\"nodeType\": \"segment\"" in the guideline file
```

**General tip**: Guideline files can be large. Always grep for the specific field or property you need rather than reading the whole file. When reviewing the JSONata, identify the output field name and grep for it against the guideline's `orderfulPath` to find the corresponding constraints.
