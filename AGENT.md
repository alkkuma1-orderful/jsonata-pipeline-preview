# JSONata Transformation Testing & Fixing Workflow

## Prerequisites - Bootstrap

**IMPORTANT**: This workflow assumes bootstrap has been completed. Bootstrap is run automatically before reaching this point, but if you're starting fresh:

```bash
./start.sh
```

Bootstrap fetches all required files (templates, guideline sets) and pauses for your review before proceeding to this workflow.

**This document assumes:**

- JSONata templates are in the `data/` folder
- Guideline sets are in `data/guideline-sets/<name>/` as `<id>.json` and `<id>.pdf` (if downloaded during bootstrap)
  - Directory names are human-readable, e.g., `data/guideline-sets/850_from_orgill_orgillinc_v1.0/` for 850 (inbound), `data/guideline-sets/855_to_orgill_orgillinc_v1.0/` for 855 (outbound)
- API is running and TOKEN is set (required for all API calls: guideline fetching, testing transformations, and 850 generation)

See [cli.sh](cli.sh) for implementation details.

---

## Objective

Iteratively test and fix a JSONata transformation until it passes all guideline validations (error count = 0), with a maximum of 5 iterations.

---

## Prerequisites: Gather Required Information

Before starting, you need:

1. **JSONata Expression File Path** - The JSONata file to test (e.g., `./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata`)
2. **Outbound Guideline Set ID** (`-g`) - The guideline set ID to validate the output against
3. **Inbound 850 Guideline Set ID** (`-i`) - The guideline set ID for generating the inbound 850 purchase order

If any of these are not specified by the user, use AskUserQuestion to gather them.

---

## Context

### What is being tested

The workflow tests a JSONata transformation by:

1. Generating a sample 850 Purchase Order from the inbound guideline set
2. Transforming it to a simplified Purchase Order format
3. Running the JSONata expression against multiple test blueprints (scenarios)
4. Validating the output against schema and guideline rules

### Test Blueprints

The system automatically tests against multiple scenarios (blueprints):

- **810 (Invoice)**: standard, comprehensive, partial, credit memo, price change, allowances and charges
- **855 (PO Acknowledgment)**: accepted, rejected, backorder, partial, mixed, price change, quantity change, split shipment
- **856 (ASN)**: (blueprints to be added)

Each blueprint represents a different business scenario with specific data patterns.

### Input Context

The JSONata transformation receives:

1. **Main input**: Rendered from a blueprint template - contains scenario-specific data (inspect via `renderedBlueprint` in test results)
2. **Context object**:
   ```json
   {
     "purchaseOrder": <850_data>,
     "sender": { "isaId": "...", "isaIdQualifier": "..." },
     "receiver": { "isaId": "...", "isaIdQualifier": "..." },
     "stream": "test"
   }
   ```
   Where `<850_data>` is the generated 850 Purchase Order in Orderful JSON format

---

## Workflow Steps

**IMPORTANT: This workflow requires API access to function correctly. If any core API calls fail (authentication errors, connection errors, etc.), STOP immediately and inform the user. Do NOT attempt workarounds or continue without proper API access.**

### Step 1: Run the JSONata test

Execute the test command:

```bash
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e <PATH_TO_JSONATA_FILE>
```

Example:

```bash
./testTransformation.sh \
  -g 110503 \
  -i 109909 \
  -e ./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata
```

The command outputs JSON directly containing the results and summary.

### Step 2: Analyze the results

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
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted" },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": { "isaId": "...", "isaIdQualifier": "..." }, "receiver": { "isaId": "...", "isaIdQualifier": "..." }, "stream": "test" },
          "transformedBlueprint": { "interchangeControlHeader": ["..."], "transactionSets": ["..."] },
          "transformationSuccess": true,
          "transformationError": null,
          "schemaValidationSuccess": true,
          "schemaValidationErrors": [],
          "guidelineValidationSuccess": false,
          "guidelineValidationErrors": ["transactionSets.0.beginningSegmentForPurchaseOrderAcknowledgment.0.acknowledgmentTypeCode: \"AP\" is not a valid input", "transactionSets.0.referenceInformation.1.referenceIdentificationQualifier: \"CO\" is not a valid input"]
        },
        {
          "blueprintName": "855_backorder",
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted", "lineItems": ["..."] },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": {}, "receiver": {}, "stream": "test" },
          "transformedBlueprint": { "transactionSets": ["..."] },
          "transformationSuccess": true,
          "transformationError": null,
          "schemaValidationSuccess": false,
          "schemaValidationErrors": ["transactionSets.0.N9_loop.0.text: must be array"],
          "guidelineValidationSuccess": false,
          "guidelineValidationErrors": ["transactionSets.0.N9_loop.0.text: Segment must be an array", "transactionSets.0.PO1_loop.0.baselineItemData.0.unitPrice: Element is mandatory"]
        },
        {
          "blueprintName": "855_quantityChange",
          "renderedBlueprint": { "purchaseOrderNumber": "PO-12345", "status": "accepted", "lineItems": ["..."] },
          "transformationContext": { "purchaseOrder": { "transactionSets": ["..."] }, "sender": {}, "receiver": {}, "stream": "test" },
          "transformedBlueprint": null,
          "transformationSuccess": false,
          "transformationError": "Unexpected error: \"subtract\" not defined in [object Object] - 19:24",
          "schemaValidationSuccess": false,
          "schemaValidationErrors": [],
          "guidelineValidationSuccess": false,
          "guidelineValidationErrors": []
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

- If `validationErrors` is 0, STOP - the task is complete ✅
- If `accuracyScore` is 100%, all paths are correctly mapped
- If errors exist, continue to Step 3

**Understanding the accuracy score:**

- The accuracy score represents the percentage of guideline paths correctly implemented
- Formula: `(total_paths - error_paths) / total_paths * 100`
- **Can be negative** if errors affect more unique paths than total paths (due to how errors are counted across multiple blueprints)
- Focus on reducing `validationErrors` count rather than obsessing over the accuracy percentage
- As you fix errors, you'll see both `validationErrors` decrease and `accuracyScore` increase

### Step 3: Understand the errors

Each blueprint result includes debug data that is critical for diagnosing issues:

- **`renderedBlueprint`** - The actual input data the JSONata receives for this scenario. Use this to see exact values (e.g., what `vendorItemNumber` resolved to, whether `unitCostPrice` is present). This is the primary way to understand what each blueprint provides.
- **`transformationContext`** - The full context object passed to the JSONata expression, including the 850 purchase order JSON (`purchaseOrder`), `sender`, `receiver`, and `stream`. Use this to see the actual 850 structure, verify product qualifier mappings (e.g., whether PO106="VN" or "VP"), check what fields exist on PO1 loops, and understand why source PO1 matching may be failing.
- **`transformedBlueprint`** - The actual JSONata output. Use this to directly see what the transformation produced, making it trivial to spot structural issues (e.g., `text` being an object instead of array, `PO1_loop` being `[]` instead of omitted, wrong BAK02 code).

**Always examine these fields when debugging.** They provide the actual runtime data, which is far more reliable than reasoning about JSONata evaluation behavior from the expression alone. Common issues that are immediately visible in this data:

- Source PO1 matching failures (compare `renderedBlueprint` product IDs against `transformationContext` PO1 loops)
- Missing fields in the output (check `transformedBlueprint` directly)
- Qualifier mismatches (compare 850 qualifiers in `transformationContext` against the `$itemQualifierLookup` in the JSONata)

For each failed blueprint in the `results` array, examine three validation stages:

#### 1. Transformation Errors (`transformationSuccess: false`)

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

#### 2. Schema Validation Errors (`schemaValidationSuccess: false`)

These indicate the output structure doesn't match the X12 schema:

**Example errors:**

```json
"schemaValidationErrors": [
  "transactionSets.0.N9_loop.0.text: must be array"
]
```

**Common errors:**

- `must be array` - Field should be an array but is a single object/value
- `must be string` - Type mismatch
- Missing required segments at the schema level

#### 3. Guideline Validation Errors (`guidelineValidationSuccess: false`)

These indicate the output doesn't meet partner-specific guideline requirements:

**Example errors:**

```json
"guidelineValidationErrors": [
  "transactionSets.0.beginningSegmentForPurchaseOrderAcknowledgment.0.acknowledgmentTypeCode: \"AP\" is not a valid input",
  "transactionSets.0.referenceInformation.1.referenceIdentificationQualifier: \"CO\" is not a valid input",
  "transactionSets.0.PO1_loop.0.baselineItemData.0.unitPrice: Element is mandatory"
]
```

**Error format:** `"<orderfulPath>: <message>"`

**Common error types:**

- `"<value>" is not a valid input` - The value doesn't match allowed values in the guideline
- `Element is mandatory` - A required field is missing
- `Segment is mandatory` - A required segment is missing
- `Loop is mandatory` - A required loop is missing
- `Loop is mandatory due to a condition set` - A conditionally required loop is missing (check guideline `conditionalUse` rules)
- `Segment must be an array` - Field should be wrapped in an array
- `must NOT have fewer than X items` - Array needs more items

### Step 4: Get guideline details (if needed)

To understand guideline requirements, use the `getGuidelines.sh` script:

```bash
# Get all guideline details
./getGuidelines.sh \
  -g <GUIDELINE_SET_ID>

# Or filter by orderfulPath (e.g., acknowledgmentTypeCode, productServiceIDQualifier)
./getGuidelines.sh \
  -g <GUIDELINE_SET_ID> \
  -f <orderfulPath_field_name>
```

The guideline response contains validation rules with:

- `orderfulPath` - Orderful JSON path matching validation error paths (e.g., `transactionSets.*.beginningSegmentForPurchaseOrderAcknowledgment.*.acknowledgmentTypeCode`). Use this to cross-reference guideline rules with validation errors and for filtering with `-f`.
- `use` - Whether the element is mandatory, optional, or conditional
- `notes` - Partner-specific requirements and instructions
- `parameters.codes` - Valid code values for the field
- `parameters.conditionalUse` - Rules for when conditional fields become mandatory

**Pay attention to `notes` fields** - they often specify:

- Where to source data from (e.g., "Use PO date from 850 BEG05")
- Business rules for conditional fields
- Partner-specific value expectations

**CRITICAL: If the guideline API returns an error (authorization error, connection error, etc.), STOP immediately and report the error to the user.** Do NOT:

- Continue with workarounds or guessing
- Use trial-and-error to find valid values
- Make assumptions about allowed codes or conditional requirements
- Proceed with standard EDI conventions without guideline verification

Without guideline API access, you cannot accurately fix validation errors related to:

- Allowed values for codes/qualifiers
- Conditional field requirements (when fields are mandatory vs optional)
- Partner-specific business rules
- Required data sources and mappings

If the API fails, inform the user of the error and what's needed to proceed (e.g., valid TOKEN, API availability).

### Step 5: Fix the JSONata transformation

Create a new JSONata file specific to the guideline set being tested. Write the fixed transformation to:

```
./data/guideline-sets/<TYPE>_<GUIDELINE_SET_ID>/<TRANSACTION_TYPE>.jsonata
```

For example, if testing guideline set `110503` for an 855 transaction, write to the existing guideline set directory:
`./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata`

**Important**: Do NOT modify the original template files in `data/` (e.g., `data/855.template.jsonata`). These serve as base templates. Always create guideline-specific versions under the appropriate `guideline-sets/<type>_<id>/` directory.

When fixing:

1. **For transformation errors**: Fix JSONata syntax or logic issues
2. **For schema errors**: Ensure output structure matches X12 schema requirements
3. **For guideline errors**: Map required fields from input sources

---

## Critical Rules

### Rule 0: STOP on Script Failures

**If any shell script fails (connection error, timeout, etc.), STOP the workflow immediately and report the error to the user.**

Shell scripts that interact with APIs (all require TOKEN):

- `testTransformation.sh` - Tests JSONata transformations
- `getGuidelines.sh` - Fetches guideline details
- `generate850.sh` - Generates sample 850 transactions

**NEVER:**

- Continue with workarounds, guesses, or assumptions
- Use trial-and-error to infer valid values
- Make fixes based on "standard EDI conventions" without guideline verification
- Proceed with the workflow when missing critical information

**Instead:**

- Report the exact error from the shell script to the user
- Explain what information is missing and why it's needed
- Specify what the user needs to provide (e.g., valid TOKEN, API availability)
- Wait for the user to resolve the issue before continuing

The guideline data is essential for understanding:

- Allowed values for codes and qualifiers
- Conditional field requirements
- Partner-specific business rules
- Required data sources and mappings

Without it, you cannot accurately fix validation errors.

### Rule 1: No Hardcoded Values

**NEVER hardcode values** for fields that cannot be derived from:

1. The simplified input payload (the main input from the blueprint)
2. The 850 purchase order context (available via `$context.purchaseOrder`)
3. The sender/receiver context (available via `$context.sender`, `$context.receiver`)

If a mandatory field has no source data available, **throw a JSONata error**:

```jsonata
$error("Input Error: <field_name> cannot be derived - no source data available")
```

**Example - BAK04 (PO Date) is mandatory:**

❌ **WRONG** - Hardcoding a fallback value:

```jsonata
"date": purchaseOrderDate ? purchaseOrderDate : $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder[0].date ? $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder.date : "20240101"
```

✅ **CORRECT** - Derive from source or throw error:

```jsonata
"date": purchaseOrderDate ? purchaseOrderDate : $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder[0].date ? $context.purchaseOrder.transactionSets[0].beginningSegmentForPurchaseOrder.date : $error("Input Error: date cannot be derived - BEG05 not found in 850")
```

This ensures data integrity and makes missing data issues visible rather than masking them with arbitrary values.

### Rule 2: Validate Input Against Business Context

**Validate that the input is logically compatible with the guidelines.** If the input requests something the guideline does not support, **throw an Input Error early** rather than attempting to map invalid data.

Examples:

- If the guideline only supports "Accepted" acknowledgments but input contains rejected items → throw Input Error
- If the input structure conflicts with the guideline's allowed segments/loops → throw Input Error

```jsonata
$error("Input Error: <description> - guideline does not support <unsupported action/value>")
```

This prevents producing invalid EDI output and surfaces business logic mismatches early in the transformation process.

---

## Common Error Fixes

| Error Type                                 | Example                                             | Fix Approach                                                                                                                          |
| ------------------------------------------ | --------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `"<value>" is not a valid input`           | `"AP" is not a valid input`                         | Check guidelines for allowed values via API. Update JSONata to map correct codes from input or throw error if unavailable.            |
| `Element is mandatory`                     | `unitPrice: Element is mandatory`                   | Map the required field from input or 850 context. If no source exists, throw Input Error. NEVER hardcode.                             |
| `Segment is mandatory`                     | `N1 segment is mandatory`                           | Ensure the segment is included in output. Map from appropriate source.                                                                |
| `Loop is mandatory due to a condition set` | `N9_loop: Loop is mandatory due to a condition set` | Check guideline `conditionalUse` rules to understand when the loop becomes mandatory (e.g., N9_loop required when BAK02=RJ/RD).       |
| `must be array`                            | `text: must be array`                               | Wrap the value in an array: `"text": [value]` instead of `"text": value`. In JSONata, use `$append([], value)` to guarantee an array. |
| `Segment must be an array`                 | `N9_loop.0.text: Segment must be an array`          | Same as above - ensure proper array wrapping in JSONata.                                                                              |
| `must NOT have fewer than X items`         | `items must NOT have fewer than 1 items`            | Ensure array has minimum items. Check input has required data.                                                                        |
| `"<function>" not defined`                 | `"subtract" not defined - 19:24`                    | Use correct JSONata function with `$` prefix (e.g., `$subtract`). Check line number in error.                                         |
| Null reference                             | `Cannot read property 'x' of undefined`             | Add null checks: `field ? field.subfield : null` or use optional chaining.                                                            |

---

## Data Sources Priority

When fixing, use data from these sources in order of preference:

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

### Step 6: Iterate

Return to **Step 1** and run the test again.

**Stop conditions:**

- ✅ **Success**: `validationErrors` in summary = 0
- ⛔ **Max iterations**: 5 attempts have been made

---

## Tracking Progress

After each iteration, note:

1. Current iteration number (1-5)
2. Previous `validationErrors` count
3. Current `validationErrors` count
4. Previous `accuracyScore`
5. Current `accuracyScore`
6. What was fixed

If errors decrease but don't reach 0, continue iterating.
If errors increase or stay the same after a fix attempt, reconsider the fix approach.

---

## Debugging Tips

### Understanding the 850 Input

Each inbound guideline set directory contains a `850_sample.edi` file (e.g., `data/guideline-sets/850_from_orgill_orgillinc_v1.0/850_sample.edi`). **Read this file before starting fixes** to understand:

- What product qualifiers the 850 uses (e.g., `VN` vs `VP` for vendor items)
- What reference qualifiers appear (e.g., `REF*IA`, `REF*CO`)
- The segment structure and available data fields

Specific values like dates and IDs are randomized (generated with faker), but the structure, qualifiers, and segment usage are functionally equivalent to what the test endpoint generates. This is critical for debugging source PO1 matching issues.

### Reading Guideline JSON Files (Recommended First Step)

Each guideline set directory contains the full guideline data as a JSON file (e.g., `data/guideline-sets/855_to_orgill_orgillinc_v1.0/110503.json`). **Read this file before running the first test** to get a complete picture of all constraints at once:

- Allowed codes for each element (e.g., BAK02 allowed values, PO106 qualifiers)
- Mandatory vs conditional vs optional fields
- Conditional use rules (e.g., "PO1_loop mandatory when BAK02=AC/AD/RD")
- Relational conditions between elements
- `orderfulPath` for each guideline entry, which directly maps to validation error paths

This avoids making many individual `getGuidelines.sh` API calls during the fix cycle. Use `getGuidelines.sh` for targeted lookups when you need to re-check a specific field mid-iteration.

### Using Blueprint Debug Data (Recommended)

The test results include `renderedBlueprint`, `transformationContext`, and `transformedBlueprint` for each blueprint. **Always use these to understand data shapes.** Key debugging patterns:

1. **"Element is mandatory" errors** → Check `transformedBlueprint` to confirm the field is actually missing (not just null). Then check `transformationContext.purchaseOrder` to see if the source data exists in the 850.

2. **Source PO1 matching failures** → Compare `renderedBlueprint.lineItems[].productIds` against `transformationContext.purchaseOrder.transactionSets[0].PO1_loop[].baselineItemData` to see if the product IDs actually match. Common issue: the 850 may use different qualifier codes (e.g., `VN` vs `VP`) than the `$itemQualifierLookup` expects, causing the augmented `$betterLineItems` to have wrong or missing named fields.

3. **"not a valid input" errors** → Check `transformedBlueprint` to see the actual value being produced, then cross-reference with the guideline JSON to see what values are allowed.

4. **Array wrapping issues** → Check `transformedBlueprint` to see if a field is an object when it should be an array (JSONata can collapse single-element arrays).

### Querying Guideline Details via API

The guideline JSON includes an `orderfulPath` field using Orderful JSON field names, matching the paths in validation errors:

- BAK02 → `transactionSets.*.beginningSegmentForPurchaseOrderAcknowledgment.*.acknowledgmentTypeCode`
- PO106 → `transactionSets.*.PO1_loop.*.baselineItemData.*.productServiceIDQualifier`

Validation errors report paths using the same Orderful JSON field names (e.g., `transactionSets.0.beginningSegmentForPurchaseOrderAcknowledgment.0.acknowledgmentTypeCode: "AP" is not a valid input`), so `orderfulPath` provides a direct match for cross-referencing guideline rules.

When filtering with `getGuidelines.sh -f`, use Orderful JSON field names:

```bash
# Filter by Orderful JSON field name
./getGuidelines.sh -g 110503 -f acknowledgmentTypeCode
./getGuidelines.sh -g 110503 -f productServiceIDQualifier
```

---

## Important References

### Files

- **JSONata Expression**: Guideline-specific file (e.g., `./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata`)
- **Test Blueprints**: Inspectable via `renderedBlueprint` in test results (not available as raw files in workspace)

### Shell Scripts

All API interactions should be done through these shell scripts:

- **[testTransformation.sh](testTransformation.sh)** - Tests JSONata transformations (requires TOKEN)
- **[getGuidelines.sh](getGuidelines.sh)** - Fetches guideline details (requires TOKEN)
- **[generate850.sh](generate850.sh)** - Generates sample 850 transactions (requires TOKEN)

### Environment Variables

- `TOKEN` - Required for all API calls (guideline fetching, testing transformations, and 850 generation)
- `API_URL` - Optional, defaults to `https://api.orderful.com`

---

## Example Complete Workflow

```bash
# Step 0: Read the 850 sample to understand input structure and qualifiers
# cat data/guideline-sets/850_from_orgill_orgillinc_v1.0/850_sample.edi

# Iteration 1: Initial test
./testTransformation.sh \
  -g 110503 -i 109909 \
  -e ./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata

# Output JSON shows summary:
#   "accuracyScore": 90.48, "successBlueprints": 0, "failedBlueprints": 8, "validationErrors": 42

# Errors found:
# - "AP" is not a valid input (acknowledgmentTypeCode)
# - "CO" is not a valid input (referenceIdentificationQualifier)
# - text: must be array
# - unitPrice: Element is mandatory

# Fix 1: Check guidelines for valid acknowledgmentTypeCode values
./getGuidelines.sh \
  -g 110503 \
  -f acknowledgmentTypeCode

# Response shows allowed codes: AC, AD, AK, RD, RJ
# Update JSONata to map correct codes based on status

# Fix 2: Check REF qualifier - only "IA" allowed
# Fix 3: Wrap text segment in array using $append([], value)
# Fix 4: Add unitPrice mapping from input or 850 context

# Iteration 2: Test again
./testTransformation.sh \
  -g 110503 -i 109909 \
  -e ./data/guideline-sets/855_to_orgill_orgillinc_v1.0/855.jsonata

# Output JSON shows summary:
#   "accuracyScore": 98.81, "successBlueprints": 7, "failedBlueprints": 1, "validationErrors": 1

# Progress! Errors reduced from 42 to 1.
# Continue fixing remaining errors...

# ... repeat until validationErrors: 0, accuracyScore: 100%
```