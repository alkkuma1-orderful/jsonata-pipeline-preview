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

The 850 OrderfulJSON is the sole data source.
