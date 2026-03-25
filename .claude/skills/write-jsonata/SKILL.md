---
name: write-jsonata
description: Use this skill when the user want to write or fix a JSONata transformation
---

# JSONata Writing Criteria

Rules and constraints for writing or fixing JSONata transformations.

---

## Output Location

Write the JSONata file specific to the guideline set being tested:

```
./data/guideline-sets/<DIRECTORY_NAME>/<TRANSACTION_TYPE>.jsonata
```

Simplified → X12 JSON example: `./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata`
X12 JSON → Simplified example: `./data/guideline-sets/850_from_orgill_orgillinc_v1.0/850.jsonata`

**Do NOT modify** the original template files in `data/` (e.g., `data/855.template.jsonata`). These serve as base templates. Always create guideline-specific versions under the appropriate `guideline-sets/` directory.

---

## Fixing by Error Type

Filter `validationErrors` by `source` to diagnose:

### Simplified → X12 JSON

1. **Transformation errors** (`transformationSuccess: false`): Fix JSONata syntax or logic issues
2. **Schema errors** (`source: "schema"`): Ensure output structure matches X12 schema requirements
3. **Guideline errors** (`source: "guideline"`): Map required fields from input sources

### X12 JSON → Simplified

1. **Transformation errors** (`transformationSuccess: false`): Fix JSONata syntax or logic issues
2. **Schema errors** (`source: "schema"`): Use the error messages to identify and fix structural issues in the output
3. **Completeness errors** (`source: "completeness"`): Input values not found in the output — trace each `inputValue` back to the JSONata and add/fix the mapping

---

## Rule 0: STOP on Script Failures

**If any shell script fails (connection error, timeout, etc.), STOP immediately and report the error to the user.**

**NEVER:**

- Continue with workarounds, guesses, or assumptions
- Use trial-and-error to infer valid values
- Make fixes based on "standard EDI conventions" without guideline verification
- Proceed when missing critical information

**Instead:**

- Report the exact error to the user
- Explain what information is missing and why it's needed
- Wait for the user to resolve the issue before continuing

---

## Rule 1: No Hardcoded Values

**NEVER hardcode values** for fields that cannot be derived from the available data sources.

**Simplified → X12 JSON** sources:

1. The simplified input payload (the main input from the blueprint)
2. The 850 purchase order context (available via `$context.purchaseOrder`)
3. The sender/receiver context (available via `$context.sender`, `$context.receiver`)

**X12 JSON → Simplified** sources:

1. The 850 OrderfulJSON (the main input — raw `OrderfulX12JsonTransactionMessage`)

There is no `$context.purchaseOrder` for X12 JSON → Simplified — the 850 IS the input. Data flows from X12 segments/elements into simplified fields.

If a mandatory field has no source data available, **throw a JSONata error**:

```jsonata
$error("Input Error: <field_name> cannot be derived - no source data available")
```

**Example - BAK04 (PO Date) is mandatory:**

Wrong - Hardcoding a fallback value:

```jsonata
"date": purchaseOrderDate ? purchaseOrderDate : $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder[0].date ? $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder.date : "20240101"
```

Correct - Derive from source or throw error:

```jsonata
"date": purchaseOrderDate ? purchaseOrderDate : $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder[0].date ? $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder.date : $error("Input Error: date cannot be derived - BEG05 not found in 850")
```

**This rule applies to free-text fields too** — notes, descriptions, rejection reasons, and message text (e.g., MSG01, N902) must never be hardcoded strings. These fields carry business meaning and must be derived from input data:

Wrong - Hardcoded fallback text:

```jsonata
"textualData": $exists(statusNote.description) ? statusNote.description : "Order rejected"
```

```jsonata
"textualData": $exists($rejAction.statusNote.description) ? $rejAction.statusNote.description : "Line item rejected"
```

Correct - Derive from input or throw error:

```jsonata
"textualData": $exists(statusNote.description) ? statusNote.description : $error("Input Error: rejection reason required - statusNote.description not found in input")
```

Even constructing text from input fields (e.g., `"Order " & status`) is a hardcoded template pattern — the text prefix `"Order "` is not derived from any data source.

---

## Rule 2: No Input Mutation

**NEVER manipulate, truncate, trim, or otherwise alter input values** in ways that could change their meaning. Input data should be passed through faithfully. If the input does not conform to expectations (e.g., too long, unexpected format), throw `$error("Input Error: ...")` rather than silently mutating the value.

**Prohibited operations on input data**:

- **Truncation** — `$substring(value, 0, N)` or similar length-limiting operations
- **Trimming** — `$trim(value)` that removes potentially significant whitespace
- **String replacement** — `$replace()` that strips or substitutes characters

Wrong - Truncating input to fit a field length:

```jsonata
"description": $substring(item.description, 0, 80)
```

Correct - Pass through or throw error:

```jsonata
"description": $length(item.description) > 80
  ? $error("Input Error: item description exceeds 80 characters")
  : item.description
```

**Exceptions**:

- Formatting conversions required by the EDI standard (e.g., date format from ISO to `YYYYMMDD`)
- Padding operations required by the guideline (e.g., zero-padding a code to a fixed length)
- Code normalization for lookup table matching (e.g., `$uppercase()` on a qualifier before lookup) — **only if** the output uses the lookup result, not the mutated input
- `$replace()` for escaping characters in JSON strings

---

## Rule 3: Validate Input Against Business Context

**Validate that the input is logically compatible with the guidelines.** If the input requests something the guideline does not support, **throw an Input Error early** rather than attempting to map invalid data.

Examples:

- If the guideline only supports "Accepted" acknowledgments but input contains rejected items -> throw Input Error
- If the input structure conflicts with the guideline's allowed segments/loops -> throw Input Error

```jsonata
$error("Input Error: <description> - guideline does not support <unsupported action/value>")
```

This prevents producing invalid EDI output and surfaces business logic mismatches early in the transformation process.

---

## Rule 4: Simplified Schema Compliance (X12 JSON → Simplified only)

**When writing X12 JSON → Simplified transformations, the simplified schema definition (`<txn_type>_simplified_schema.json`) is the authoritative source of truth for the output structure.**

The schema file is located at `./data/guideline-sets/<DIRECTORY_NAME>/<txn_type>_simplified_schema.json`. **Read this file before writing or fixing the JSONata.**

**NEVER:**

- Invent field names that do not exist in the schema
- Use enum values (codes, qualifiers, statuses) that are not defined in the schema's `enum` arrays
- Guess output structure based on guideline codes — the guideline defines the **input** (X12), the schema defines the **output** (Simplified)
- Assume that because a code exists in the X12 guideline, it has a corresponding value in the simplified schema

**ALWAYS:**

- Check the schema's `enum` constraints before writing lookup tables — only map to values the schema allows
- Check the schema's `properties` to confirm field names exist before mapping to them
- Check `required` arrays to know which fields are mandatory in the output
- If an X12 input code has no valid mapping in the simplified schema's enum values, **report it as a schema gap** (do not invent a mapping)
- If a field exists in the guideline but has no corresponding property in the simplified schema, **report it as a schema gap**

**Example — wrong (hallucinated enum value):**

The guideline has code `"RL"` (Rail) for `transportationMethodTypeCode`, but the simplified schema's enum only allows `["truck", "air", "ocean", "parcel", "intermodal"]`:

```jsonata
/* WRONG: "rail" is not in the schema enum */
"RL": "rail"
```

```jsonata
/* CORRECT: Skip unmapped code and report as schema gap */
/* No mapping for RL — report as schema gap */
```

**Schema gaps** are codes or fields that exist in the X12 guideline but cannot be represented in the simplified schema. These should NOT be silently mapped to invented values.

**Tracking schema gaps during writing:**

When you encounter a gap, add a comment in the JSONata at the relevant lookup table or mapping site:

```jsonata
/* SCHEMA GAP: <guideline_path> — code "<CODE>" (<description>) has no simplified schema mapping */
```

After completing all iterations, output a schema gaps summary table:

| Guideline Path | Field/Code | Gap Type | Description |
|---|---|---|---|
| `transactionSets.*.TD5.*.transportationMethodTypeCode` | `RL` (Rail) | Unmapped Code | Simplified schema enum does not include a value for rail transport |
| `transactionSets.*.N1_loop.*.N1.*.entityIdentifierCode` | `ST` (Ship To) | Unmapped Code | No corresponding party type in simplified schema |
| `transactionSets.*.REF.*.referenceIdentificationQualifier` | `CO` (Customer Order) | Unmapped Code | No corresponding reference type in simplified schema |
| `transactionSets.*.DTM` | entire segment | Unmapped Path | No corresponding date field in simplified schema |

This table is consumed by the `/summarize-jsonata` skill to produce the final schema gaps CSV.

---

## Data Sources Priority

### Simplified → X12 JSON

When writing or fixing, use data from these sources in order of preference:

1. **Simplified input payload** (main input) - scenario-specific data like:
    - Line items with quantities, prices, statuses
    - Acknowledgment codes
    - Dates and reference numbers specific to this transaction

2. **850 Purchase Order context** (`$context.purchaseOrder`) - original order data:
    - PO number, dates (BEG segment)
    - Currency code (CUR segment)
    - Ship-to/Bill-to addresses (N1 loops)
    - Line item details (PO1 loops)
    - Reference numbers (REF segments)
    - Terms and conditions

3. **Sender/Receiver context** (`$context.sender`, `$context.receiver`):
    - ISA ID and qualifiers for identification

### X12 JSON → Simplified

The 850 OrderfulJSON is the sole data source. The **simplified schema** (`<txn_type>_simplified_schema.json`) defines the allowed output structure, field names, types, and enum values.

---

## Rule 5: Data Safety & Guideline Constraints

The JSONata must produce valid output even when the input contains unexpected data types (e.g., generated samples with lorem ipsum text in numeric fields).

### 5a. Generic safety (always apply)

- **Numeric fields**: Never use bare `$number()` on input-sourced values. Use a safe coercion pattern:
  ```jsonata
  $safeDecimal := function($val) {
    $type($val) = "number" ? $string($val) :
    $type($val) = "string" and $match($val, /^-?[\d.]+$/) ? $val : "0"
  };
  ```
  Apply to: `quantity`, `unitPrice`, `hashTotal`, `groupControlNumber`, and any field the guideline marks as numeric (N, R, or decimal type).

- **Field length**: Use `$substring($string($val), 0, MAX)` for fields where the guideline specifies a max length. Common fields:
  - `assignedIdentification`: max 20
  - `groupControlNumber`: max 9
  - `transactionSetControlNumber`: max 9

- **Numeric comparison**: Never `$number(a) = $number(b)` — use direct equality `a = b`. JSONata handles mixed-type comparison safely.

- **Array max use**: When the guideline says `maxUse: N`, limit output arrays: `$exists($arr) ? [$arr[0..N-1]] : undefined`

### 5b. Guideline-aware constraints (read from guideline JSON)

Before writing the JSONata, scan the guideline JSON for these constraints and bake them in:

- **Allowed qualifier codes**: For each REF/DTM/N9/ACK segment, check what codes the guideline allows. Build `$allowedXxxCodes` arrays from the guideline's `validInputs` and filter output to only those codes.
  - Example: If guideline only allows `["CO", "IA"]` for REF01, set `$allowedRefCodes := ["CO", "IA"]`

- **Max use counts**: For segments like REF, DTM, N9 text, check `maxUse` in the guideline and enforce in output.

- **Undefined properties**: Only output fields that exist in the guideline. If a field like `hashTotal`, `requestReferenceNumber`, or `description` isn't defined for a segment in the guideline JSON, don't include it in the output.

### 5c. Required utility functions

Every JSONata MUST include these utility functions (add after `$removeEmpty` if the template doesn't already have them):

```jsonata
/* Utility: Safe decimal coercion — returns valid numeric string or "0" */
$safeDecimal := function($val) {
  $type($val) = "number" ? $string($val) :
  $type($val) = "string" and $match($val, /^-?[\d.]+$/) ? $val : "0"
};

/* Utility: Truncate string to max length */
$truncate := function($val, $max) { $substring($string($val), 0, $max) };
```

### 5d. Context field fallbacks

ISA and GS header fields often depend on `$context.sender` and `$context.receiver` which may be undefined during UI testing. Every context-sourced mandatory field MUST have a fallback:

- `$sender.isaIdQualifier` → fallback `"ZZ"`
- `$sender.isaId` → fallback `"SENDER"` (also used for GS02 `applicationSendersCode`)
- `$receiver.isaIdQualifier` → fallback `"ZZ"`
- `$receiver.isaId` → fallback `"RECEIVER"` (also used for GS03 `applicationReceiversCode`)

Pattern: `$sender.isaIdQualifier ? $sender.isaIdQualifier : "ZZ"`

This ensures the JSONata produces structurally valid ISA/GS headers even when tested in the platform UI without sender/receiver context.

### 5e. Loop structure compliance

Before outputting fields inside a loop (ACK_loop, N1_loop, PO1_loop, etc.), verify the guideline defines those fields for that specific loop. Common issues:

- **ACK_loop**: Template may output `dateTimeReference` (DTM) and product ID pairs (ACK07-28) inside ACK_loop, but many guidelines only define ACK01-ACK05. Check the guideline for `transactionSets.*.PO1_loop.*.ACK_loop` children — only output what's defined there.
- **ISA header**: Template may include `interchangeControlStandardsIdentifier` (pre-4010 ISA11), but 4010+ guidelines use `repetitionSeparator` instead. Check the guideline for `interchangeControlHeader` children — remove fields not present.
- **Substitute item product IDs in ACK**: Only include ACK07+ positions if the guideline defines them.

**Rule**: If a field path doesn't exist in the guideline JSON, don't output it — even if the template includes it.
