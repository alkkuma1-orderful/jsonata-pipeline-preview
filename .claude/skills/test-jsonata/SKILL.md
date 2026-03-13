---
name: test-jsonata
description: Run and analyze JSONata transformation tests
---

# JSONata Transformation Testing

## Objective

Run a JSONata transformation test and analyze the results to identify validation errors.

---

## Prerequisites: Gather Required Information

Before starting, determine the **direction** of the transformation:

- **Simplified → X12 JSON** (default): Simplified input → X12 (e.g., 855, 810)
- **X12 JSON → Simplified**: X12 JSON → Simplified output (e.g., 850 → Simplified PurchaseOrder)

### Simplified → X12 JSON prerequisites

1. **JSONata Expression File Path** (`-e`) - The JSONata file to test (e.g., `./data/guideline-sets/855_to_<partner>/855.jsonata`)
2. **Outbound Guideline Set ID** (`-g`) - The guideline set ID to validate the output against
3. **Inbound 850 Guideline Set ID** (`-i`) - The guideline set ID for generating the inbound 850 purchase order
4. **Upstream Expression File Path** (`-a`, optional) - Path to an upstream JSONata expression file that provides additional transformation context (see transaction-type instruction files for specific upstream dependencies)

### X12 JSON → Simplified prerequisites

1. **JSONata Expression File Path** (`-e`) - The JSONata file to test (e.g., `./data/guideline-sets/850_from_<partner>/850.jsonata`)
2. **850 Guideline Set ID** (`-g`) - The 850 guideline set ID (used for both generation and validation)

No `-i` flag needed — the CLI reuses `-g` for both purposes.

If any of the required items are not specified by the user, use AskUserQuestion to gather them.

### Upstream expression file

If an upstream expression file path is provided (by the user or inherited from a parent workflow), pass it via the `-a` flag in **all** test runs. If no upstream expression path is provided, proceed without `-a`. Do not silently drop it.

---

## Context

### What is being tested

#### Simplified → X12 JSON

The workflow tests a JSONata transformation by:

1. Generating a sample 850 Purchase Order from the inbound guideline set
2. Transforming it to a simplified Purchase Order format
3. Running the JSONata expression against multiple test blueprints (scenarios)
4. Validating the output against schema and guideline rules

#### X12 JSON → Simplified

1. Generates a sample 850 from the guideline set
2. Runs the JSONata expression against the 850 input (1 blueprint)
3. Validates the simplified output against schema and completeness checks

### Test Blueprints

The system automatically tests against multiple scenarios (blueprints). Each blueprint represents a different business scenario with specific data patterns. Blueprint names follow the convention `<txnType>_<scenario>`.

For details on what each blueprint tests for a specific transaction type, see the transaction-type instructions file (e.g., `810.test.md`).

### Input Context

#### Simplified → X12 JSON

The JSONata transformation receives:

1. **Main input**: Rendered from a blueprint template - contains scenario-specific data (inspect via `renderedBlueprint` in test results)
2. **Context object**:
   ```json
   {
     "purchaseOrder": <850_data>,
     "sender": { "isaId": "...", "isaIdQualifier": "..." },
     "receiver": { "isaId": "...", "isaIdQualifier": "..." },
     "stream": "test",
     "<upstreamKey>": [<upstream_x12_json>]
   }
   ```
   Where `<850_data>` is the generated 850 Purchase Order in Orderful JSON format.
   Upstream context is **only present when the `-a` flag is provided**. It contains the X12 JSON output from applying the upstream expression to a rendered upstream blueprint. The specific context key depends on the upstream transaction type — see the transaction-type instruction file for details.

#### X12 JSON → Simplified

The JSONata transformation receives the **850 OrderfulJSON directly as the main input** — there is no `$context.purchaseOrder` wrapping.

---

## Step 1: Run the JSONata test

**IMPORTANT: This workflow requires API access to function correctly. If any core API calls fail (authentication errors, connection errors, etc.), STOP immediately and inform the user. Do NOT attempt workarounds or continue without proper API access.**

### Simplified → X12 JSON

```bash
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e <PATH_TO_JSONATA_FILE> \
  [-a <PATH_TO_UPSTREAM_EXPRESSION_FILE>]
```

Example (no upstream dependency):

```bash
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e ./data/guideline-sets/<855_DIRECTORY>/855.jsonata
```

Example (with upstream expression):

```bash
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e ./data/guideline-sets/<DIRECTORY>/txnType.jsonata \
  -a ./data/guideline-sets/<UPSTREAM_DIRECTORY>/upstreamTxnType.jsonata
```

The `-a` flag is optional. When provided, the server renders an upstream blueprint, applies the upstream expression to produce X12 JSON, and includes it in the transformation context. The specific context key depends on the upstream transaction type. Without `-a`, blueprints render without upstream context data.

### X12 JSON → Simplified

```bash
./testTransformation.sh \
  -d x12-json-to-simplified \
  -g <850_GUIDELINE_SET_ID> \
  -e <PATH_TO_850_JSONATA_FILE>
```

No `-i` flag needed. The `-a` (upstream) flag is not applicable for X12 JSON → Simplified.

The command outputs JSON directly containing the results and summary.

## Step 2: Analyze the results

The command outputs JSON results directly:

```json
{
  "guidelineSetId": 110503,
  "results": [
    {
      "transactionType": "855_PURCHASE_ORDER_ACKNOWLEDGMENT",
      "blueprintResults": [
        {
          "blueprintName": "855_accepted",
          "isSkipped": false,
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted" },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": { "isaId": "...", "isaIdQualifier": "..." }, "receiver": { "isaId": "...", "isaIdQualifier": "..." }, "stream": "test" },
          "transformedBlueprint": { "interchangeControlHeader": ["..."], "transactionSets": ["..."] },
          "transformationSuccess": true,
          "transformationError": null,
          "validationErrors": [
            { "path": "transactionSets.0.beginningSegmentForPurchaseOrderAcknowledgment.0.acknowledgmentTypeCode", "message": "\"AP\" is not a valid input", "source": "guideline" },
            { "path": "transactionSets.0.referenceInformation.1.referenceIdentificationQualifier", "message": "\"CO\" is not a valid input", "source": "guideline" }
          ]
        },
        {
          "blueprintName": "855_backorder",
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted", "lineItems": ["..."] },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": {}, "receiver": {}, "stream": "test" },
          "transformedBlueprint": { "transactionSets": ["..."] },
          "transformationSuccess": true,
          "transformationError": null,
          "validationErrors": [
            { "path": "transactionSets.0.N9_loop.0.text", "message": "must be array", "source": "schema" },
            { "path": "transactionSets.0.N9_loop.0.text", "message": "Segment must be an array", "source": "guideline" },
            { "path": "transactionSets.0.PO1_loop.0.baselineItemData.0.unitPrice", "message": "Element is mandatory", "source": "guideline" }
          ]
        },
        {
          "blueprintName": "855_quantityChange",
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted", "lineItems": ["..."] },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": {}, "receiver": {}, "stream": "test" },
          "transformedBlueprint": null,
          "transformationSuccess": false,
          "transformationError": "Unexpected error: \"subtract\" not defined in [object Object] - 19:24",
          "validationErrors": []
        }
      ]
    }
  ],
  "summary": {
    "accuracyScore": 42.5,
    "successBlueprints": 3,
    "failedBlueprints": 5,
    "skippedBlueprints": 0,
    "validationErrors": 18
  }
}
```

**Check the summary:**

- If `validationErrors` is 0, the test passes
- If `accuracyScore` is 100%, all paths are correctly mapped
- If errors exist, analyze errors for diagnosis

**Understanding the accuracy score:**

For **Simplified → X12 JSON**:
- The accuracy score represents the percentage of guideline paths correctly implemented
- Formula: `(total_paths - error_paths) / total_paths * 100`
- **Can be negative** if errors affect more unique paths than total paths (due to how errors are counted across multiple blueprints)

For **X12 JSON → Simplified**:
- Percentage of eligible input values found in the output (completeness)
- Measures how much of the 850 input data was successfully mapped to the simplified output

In both cases, focus on reducing `validationErrors` count. As you fix errors, both metrics improve.

## Step 3: Understand the errors

**Only work with blueprints where `isSkipped` is `false`.** Skipped blueprints are intentionally excluded from the test run and their results are not meaningful — focus all analysis and fixes on the active blueprints.

Each blueprint result includes debug data that is critical for diagnosing issues:

- **`renderedBlueprint`** - The actual input data the JSONata receives for this scenario. Use this to see exact values (e.g., what `vendorItemNumber` resolved to, whether `unitCostPrice` is present). This is the primary way to understand what each blueprint provides.
- **`transformationContext`** - The full context object passed to the JSONata expression, including the 850 purchase order JSON (`purchaseOrder`), `sender`, `receiver`, and `stream`. Use this to see the actual 850 structure, verify product qualifier mappings (e.g., whether PO106="VN" or "VP"), check what fields exist on PO1 loops, and understand why source PO1 matching may be failing.
- **`transformedBlueprint`** - The actual JSONata output. Use this to directly see what the transformation produced, making it trivial to spot structural issues (e.g., `text` being an object instead of array, `PO1_loop` being `[]` instead of omitted, wrong BAK02 code).

**Always examine these fields when debugging.** They provide the actual runtime data, which is far more reliable than reasoning about JSONata evaluation behavior from the expression alone. Common issues that are immediately visible in this data:

- Source PO1 matching failures (compare `renderedBlueprint` product IDs against `transformationContext` PO1 loops)
- Missing fields in the output (check `transformedBlueprint` directly)
- Qualifier mismatches (compare 850 qualifiers in `transformationContext` against the `$itemQualifierLookup` in the JSONata)

For each failed blueprint in the `results` array, examine three validation stages:

### 1. Transformation Errors (`transformationSuccess: false`)

These indicate the JSONata expression itself failed during execution:

**Example error:**

```
"transformationError": "Unexpected error: \"subtract\" not defined in [object Object] - 19:24"
```

**Common causes:**

- Undefined functions (e.g., using `subtract` instead of `$subtract`)
- Null reference errors (accessing properties on undefined values)
- JSONata syntax errors
- Type mismatches (e.g., trying to iterate over non-array)

**The error includes a line number** (e.g., `19:24`) pointing to the problematic expression in your JSONata file.

### 2. Validation Errors (`validationErrors` array)

Each error is a structured object with `path`, `message`, and `source`. Filter by `source` to understand the error type:

#### Schema errors (`source: "schema"`)

The output structure doesn't match the expected schema (X12 JSON Schema for Simplified → X12 JSON, Zod PurchaseOrderSchema for X12 JSON → Simplified).

**Common errors:**

- `must be array` - Field should be an array but is a single object/value
- `must be string` - Type mismatch
- Missing required segments at the schema level

#### Guideline errors (`source: "guideline"`)

Partner-specific guideline rule violations (Simplified → X12 JSON only).

**Common error types:**

- `"<value>" is not a valid input` - The value doesn't match allowed values in the guideline
- `Element is mandatory` - A required field is missing
- `Segment is mandatory` - A required segment is missing
- `Loop is mandatory` - A required loop is missing
- `Loop is mandatory due to a condition set` - A conditionally required loop is missing (check guideline `conditionalUse` rules)
- `Segment must be an array` - Field should be wrapped in an array
- `must NOT have fewer than X items` - Array needs more items

#### Completeness errors (`source: "completeness"`)

Input values not found in the transformation output (X12 JSON → Simplified only). These include extra fields: `fieldType` (value/code/date), `use` (mandatory/optional/conditional), and `inputValue`.

---

## Common Error Fixes

| Error Type                                 | Example                                             | Fix Approach                                                                                                                    |
| ------------------------------------------ | --------------------------------------------------- |---------------------------------------------------------------------------------------------------------------------------------|
| `"<value>" is not a valid input`           | `"AP" is not a valid input`                         | Check guidelines for allowed values via API. Update JSONata to map correct codes from input or throw error if unavailable.      |
| `Element is mandatory`                     | `unitPrice: Element is mandatory`                   | Map the required field from input or 850 context. If no source exists, throw Input Error. NEVER hardcode.                       |
| `Segment is mandatory`                     | `N1 segment is mandatory`                           | Ensure the segment is included in output. Map from appropriate source.                                                          |
| `Loop is mandatory due to a condition set` | `N9_loop: Loop is mandatory due to a condition set` | Check guideline `conditionalUse` rules to understand when the loop becomes mandatory (e.g., N9_loop required when BAK02=RJ/RD). |
| `must be array`                            | `text: must be array`                               | Wrap the value in an array: `"text": [value]` instead of `"text": value`. In JSONata, use `[...][]` to guarantee an array.      |
| `Segment must be an array`                 | `N9_loop.0.text: Segment must be an array`          | Same as above - ensure proper array wrapping in JSONata.                                                                        |
| `must NOT have fewer than X items`         | `items must NOT have fewer than 1 items`            | Ensure array has minimum items. Check input has required data.                                                                  |
| `"<function>" not defined`                 | `"subtract" not defined - 19:24`                    | Use correct JSONata function with `$` prefix (e.g., `$subtract`). Check line number in error.                                   |
| Null reference                             | `Cannot read property 'x' of undefined`             | Add null checks: `field ? field.subfield : null` or use optional chaining.                                                      |

---

## Debugging Tips

### Using Blueprint Debug Data (Recommended)

#### Simplified → X12 JSON

The test results include `renderedBlueprint`, `transformationContext`, and `transformedBlueprint` for each blueprint. **Always use these to understand data shapes.** Key debugging patterns:

1. **"Element is mandatory" errors** → Check `transformedBlueprint` to confirm the field is actually missing (not just null). Then check `transformationContext.purchaseOrder` to see if the source data exists in the 850.

2. **Source PO1 matching failures** → Compare `renderedBlueprint.lineItems[].productIds` against `transformationContext.purchaseOrder.transactionSets[0].PO1_loop[].baselineItemData` to see if the product IDs actually match. Common issue: the 850 may use different qualifier codes (e.g., `VN` vs `VP`) than the `$itemQualifierLookup` expects, causing the augmented `$betterLineItems` to have wrong or missing named fields.

3. **"not a valid input" errors** → Check `transformedBlueprint` to see the actual value being produced, then cross-reference with the guideline JSON to see what values are allowed.

4. **Array wrapping issues** → Check `transformedBlueprint` to see if a field is an object when it should be an array (JSONata can collapse single-element arrays).

#### X12 JSON → Simplified

For X12 JSON → Simplified, `transformationContext` is less relevant — the 850 IS the main input (visible in `renderedBlueprint`). Focus on comparing `renderedBlueprint` (input 850) against `transformedBlueprint` (output SimplifiedPO).

---

## Transaction-Type Specific Instructions

Some transaction types have additional testing context (blueprint descriptions, common error patterns, expected behaviors) documented in dedicated instruction files within this skill's directory:

- **810 Invoice**: [810.test.md](810.test.md)

When testing a specific transaction type, check the corresponding instruction file for blueprint-specific guidance and known patterns.

---

## Important References

### Shell Scripts

- **[testTransformation.sh](../../../testTransformation.sh)** - Tests JSONata transformations (requires TOKEN)

### Environment Variables

- `TOKEN` - Required for all API calls (guideline fetching, testing transformations, and 850 generation)
- `API_URL` - Optional, defaults to `https://api.orderful.com`
