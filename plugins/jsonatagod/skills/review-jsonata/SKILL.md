---
name: review-jsonata
description: Review JSONata transformation
disable-model-invocation: true
context: fork
---

# JSONata Transformation Review Workflow

## Objective

Systematically review a generated JSONata transformation for correctness against partner guideline constraints, EDI structural requirements, and codebase coding patterns. Produce a list of findings ranked by severity.

This workflow is **transaction type agnostic** — it applies to any X12 transaction type (810 Invoice, 855 PO Acknowledgment, 856 Ship Notice, etc.). Each review dimension describes a general principle and, where helpful, provides type-specific examples.

---

## Prerequisites

Before reviewing, read these files **in order** (each informs the next):

1. **Guideline JSON** — `data/guideline-sets/<outbound_dir>/<id>.json`
    - This is the source of truth for allowed values, mandatory fields, and conditional rules
2. **The JSONata file under review**
3. **The base template it was derived from** — `data/<type>.template.jsonata`
    - Diff mentally against the template to understand what was changed and whether anything was missed

If the user does not specify which files to review, use AskUserQuestion to gather:
- The JSONata file path
- The outbound guideline set directory (or ID)
- The inbound guideline set directory (if applicable — e.g., 850 for 855/856 responses)

---

## Review Process

Work through each review dimension below. For each, read the relevant section of the JSONata and cross-reference against the guideline JSON. Record every finding.

The dimensions are ordered by priority — start with the ones most likely to cause immediate failures.

---

### 1. Guideline Code Compliance

**Goal**: Every hardcoded EDI code in the JSONata must be in the guideline's `parameters.codes` list for that element.

**How to check**:

For each code value that appears as a string literal in the JSONata (e.g., `"AP"`, `"00"`, `"IA"`, `"068"`, `"VP"`):

1. Identify which output field the code maps to (the Orderful JSON field name produced by the JSONata)
2. Grep for that field name against `orderfulPath` in the guideline JSON to find the entry
3. Read `parameters.codes` and verify the value appears in the allowed list

**How to search**: Grep the guideline JSON for the Orderful output field name (e.g., `"acknowledgmentTypeCode"`) — this matches the `orderfulPath` field and is faster than navigating the EDI `path` hierarchy.

---

### 2. Conditional Field Requirements

**Goal**: Fields with `conditionalUse` rules must be present when their conditions are met.

**How to check**:

1. Search the guideline JSON for entries with `"conditionalUse"` in their parameters
2. For each, understand the condition (which field triggers it, what values)
3. Verify the JSONata produces the field when the condition is met

**Verification approach**: For each conditional rule, mentally trace a scenario that triggers it and confirm the JSONata produces the required output.

---

### 3. Singleton Array Coercion

**Goal**: Every field that the X12 schema requires to be an array must **always** be an array, even when containing a single element.

**How to check**:

Search the JSONata for any expression assigned to a field that the guideline defines as a repeating segment (`nodeType = "segment"` with `maxUse > 1`, or `nodeType = "loop"`). Then verify the expression guarantees an array.

**Known risk patterns (all transaction types)**:

- **Any `[...][$exists($)]` pattern** — If only one element passes the filter, JSONata may return a scalar instead of a one-element array.
- **Path expressions returning single matches** — `$array[predicate]` returns a scalar when exactly one element matches. Use `$array[predicate][]` to guarantee array.
- **Single-element array literals** — `[item]` when `item` is itself an array will flatten. Use `[...][]` to force array.

**What "good" looks like**:

```jsonata
/* [] suffix guarantees array */
$textItems := [
  $statusNote.description ? {"textualData": $statusNote.description},
  $statusNote.text ? $statusNote.text[].{"textualData": $}
][$exists($)][];
```

**What "bad" looks like**:

```jsonata
/* May collapse to scalar when only one item matches */
$textItems := [
  $statusNote.description ? {"textualData": $statusNote.description},
  $statusNote.text ? $statusNote.text.{"textualData": $}
][$exists($)];
```

---

### 4. Empty Loop Handling

**Goal**: When there are no items to populate a loop, it must be `undefined` (not `[]`). When items exist, every item must produce an entry (no items silently filtered out).

**General pattern**:
```jsonata
/* BAD: Returns empty array when no items */
$result := lineItems.( ... );  /* Could be [] */

/* GOOD: Returns undefined when no items */
$result := $exists(lineItems) and $count(lineItems) > 0
  ? lineItems.( ... )
  : undefined;
```

---

### 5. Source Transaction Matching & Fallback Chain

**Goal**: The transformation must reliably match simplified input line items to their corresponding source transaction (typically 850 PO) line items, even when product IDs are randomized by the test framework.

**Applies to**: Any transaction type that references a source purchase order (855, 810, 856).

**What to check**:

1. **A matching function exists with a priority chain** — Should try multiple product ID types (vendor number, buyer number, GTIN variants) then fall back to line ID matching
2. **Fallback to `assignedIdentification` match** — After product ID matching, there should be a second attempt matching by `purchaseOrderLineId` to `baselineItemData[0].assignedIdentification`
3. **Positional fallback** — As a last resort, use positional index (requires `#$itemIdx` in the iteration for 855; varies by type)
4. **Index variable is present** — The line item iteration must include a position variable (e.g., `lineItems@$curItem#$itemIdx`) to enable positional fallback

**Why this matters**: The test framework generates source transactions with randomized product IDs. Blueprint input also has its own randomized IDs. Without a fallback chain, matching fails silently, causing:
- Source fields (price, quantity, product IDs) to be `undefined`
- Mandatory fields to be missing
- Status/change detection to produce incorrect results

---

### 6. Unmapped Codes / Qualifiers

**Goal**: Every code or qualifier value that can appear in the input must have a corresponding entry in the JSONata's lookup tables. Incomplete lookup tables cause silent `undefined` values for otherwise valid input, leading to missing fields or schema errors.

**What to check**:

1. **Lookup table completeness** — For each lookup table in the JSONata (e.g., `$statusLookup`, `$productIdQualifierLookup`, `$changeReasonLookup`), identify all possible input values that could be keyed against it
2. **Guideline codes coverage** — For elements mapped via a lookup (not hardcoded), verify that every code in the guideline's `parameters.codes` has an entry in the corresponding lookup table — or that the transform explicitly handles the unmapped case
3. **Qualifier passthrough gaps** — For elements where the JSONata maps inbound qualifiers to outbound qualifiers, verify that every qualifier in the inbound guideline's allowed codes has a mapping to a valid outbound qualifier
4. **Silent undefined paths** — A missing lookup entry returns `undefined`. If that field is mandatory, it will be silently dropped. Confirm either the lookup is exhaustive or there is a fallback / `$error()` call

**Common patterns to inspect**:

- `$lookupTable[inputValue]` — returns `undefined` if `inputValue` is not a key
- `$lookup($table, $key)` — same risk
- Qualifier remapping tables (e.g., `$productIdQualifierLookup`) where the inbound uses `VN` but the table only keys on `VP`

**What to report**:

For each gap found, note:
- The lookup table name and location (line number)
- The missing key(s) — derive from the guideline's `parameters.codes` or observed input values
- The impact: which output field goes missing, and whether it is mandatory or optional

**Severity guidance**:

- **CRITICAL** — A mandatory field is silently dropped because an input code has no lookup entry
- **HIGH** — An optional but commonly-used field is silently dropped; or a qualifier mismatch produces wrong output codes
- **MEDIUM** — Lookup is incomplete for rare or edge-case input values
- **LOW** — Lookup lacks entries for codes the guideline allows but the partner never sends in practice

**Example findings**:

| Severity | Finding | Recommendation |
|----------|---------|----------------|
| CRITICAL | `$statusLookup` has no entry for `"IA"` (Item Accepted) — `acknowledgmentTypeCode` becomes `undefined` for accepted lines | Add `"IA": "AC"` to `$statusLookup` |
| HIGH | `$productIdQualifierLookup` maps `"VN"` but 850 sample uses `"VP"` — product IDs silently drop for those lines | Add `"VP": "VN"` or audit inbound 850 qualifier list against the table |

---

### 7. Inbound Transaction Qualifier Alignment

**Goal**: Product ID qualifier lookups and source transaction augmentation must handle the qualifiers actually present in the inbound transaction (typically an 850).

**Applies to**: Any transaction type that references a source purchase order.

**How to check**:

1. Read the inbound transaction sample EDI and note which product qualifiers appear (e.g., `VN`, `VP`, `UP`, `BP`)
2. Verify the qualifier lookup tables (`$productIdQualifierLookup`, `$productIdLookup`, `$itemQualifierLookup`) include mappings for all of them
3. Check that the output product ID qualifiers are in the **outbound** guideline's allowed codes — the inbound transaction may use `VP`, but the outbound guideline may only allow `VN`

**Common mismatch**: The inbound 850 uses `VN` for vendor items, but the template defaults to outputting `VP`. If the outbound guideline only allows `VN`, this is a validation error.

---

### 8. No Hardcoded Values

**Goal**: No field value should be a hardcoded constant that cannot be derived from the allowed data sources.

**Allowed data sources**:
1. Simplified input payload (main JSONata input)
2. Source transaction context (`$context.purchaseOrder` / `$purchaseOrder`)
3. Sender/receiver context (`$context.sender` / `$context.receiver`)

**What to check**:

Scan every string literal in the JSONata. For each, determine:
- Is it a **structural constant** (e.g., `"00"` for purposeCode, `"F"` for itemDescriptionTypeCode)? These are OK if the guideline specifies them as the only allowed value.
- Is it a **lookup table value** used for mapping? These are OK.
- Is it a **data value** that should come from input? Flag it.
- Is it a **fallback** for a missing field? It should use `$error("Input Error: ...")` instead.

**Red flags (all types)**:
- Date strings like `"20240101"` as fallbacks
- Hardcoded product IDs, names, or descriptions
- Fixed prices, quantities, or monetary amounts
- `"EA"` as a unit-of-measure fallback is borderline acceptable but note it

---

### 9. Input Validation

**Goal**: The transformation should throw `$error("Input Error: ...")` when the input is incompatible with the guideline, rather than silently producing invalid output.

**General**:
- Any mandatory field that comes solely from input (not derivable from source transaction) should have a validation check
- Fields guarded by `$exists()` that silently produce `undefined` for mandatory elements — these should throw errors instead

---

### 10. Coding Patterns

**Goal**: The JSONata follows established codebase patterns for readability and correctness.

**Checklist**:

- [ ] **File structure**: Four sections in order — Configuration, Helpers, Business Logic, Main Mapping
- [ ] **Naming**: Lookup tables use `$<domain>Lookup`, builders use `$build<Name>`, helpers use `$<verbPhrase>`
- [ ] **Null checks use `$exists()`** — Not truthy evaluation (`$x ? ...` vs `$exists($x) ? ...`)
- [ ] **Empty results return `undefined`** — Not `[]` or `{}` (empty arrays trigger "must have items" schema errors)
- [ ] **Builder functions accept explicit parameters** — Not relying on outer scope variables
- [ ] **Comments explain "why"** — Lookup table purposes, fallback reasoning, priority orders
- [ ] **Conditional field inclusion** uses the `$exists($source) ? "value"` pattern for omitting keys
- [ ] **Error messages** start with `"Input Error:"` and include context
- [ ] **Segment filtering** uses `$check_<scope>("SEGMENT")` pattern consistently (e.g., `$check_h("BIG")`, `$check_IT1("PID")`, `$check_item("LIN")`)

---

### 11. Unmapped Optional Fields

**Goal**: Identify optional fields defined in the guideline that are not mapped in the JSONata, but could be populated from available data sources. These represent missed opportunities to produce a richer, more complete EDI output.

**How to check**:

1. Filter the guideline JSON for entries with `"use": "optional"` (and `nodeType = "element"`)
2. For each optional element, check whether the JSONata produces a value for that field's `orderfulPath`
3. For unmapped optional fields, assess whether the field **could** be populated from:
    - The simplified input payload (check if a corresponding field exists in the input schema)
    - The source transaction context (`$context.purchaseOrder`) — e.g., dates, references, descriptions carried forward from the 850
    - Sender/receiver context (`$context.sender` / `$context.receiver`)
4. Flag fields that have a plausible data source but are not mapped

**What to report**:

For each unmapped optional field, note:
- The guideline `path` and `orderfulPath`
- The segment it belongs to (to help locate where in the JSONata it should be added)
- The likely data source, if one exists
- Whether the field has `notes` in the guideline that suggest the partner expects or prefers it

**Severity guidance**:

- **MEDIUM** — The guideline includes `notes` indicating the partner wants this field, or the field has a clear data source and is commonly used in EDI (e.g., ship dates, carrier codes, reference numbers)
- **LOW** — The field is optional with no partner notes and no obvious data source, but is worth noting for completeness

**Why this matters**: Guideline optional fields often carry implicit partner expectations. Partners may mark fields as "optional" per the X12 spec but still expect them in practice. Missing commonly-used optional fields can lead to partner rejections or manual follow-ups, even though they pass strict guideline validation.

**Example findings**:

| Severity | Field | Notes |
|----------|-------|-------|
| MEDIUM | `REF` segment with qualifier `BM` (Bill of Lading) — `transactionSets.*.2.*.REF` | Guideline notes say "Preferred when available"; input `shipment.billOfLading` could populate this |
| LOW | `PER` segment (Admin Contact) — `transactionSets.*.2.*.PER` | No partner notes; could be populated from `$context.sender` contact info |

---

## Output Format

Present findings as a table sorted by severity:

| # | Severity | Location | Finding | Recommendation |
|---|----------|----------|---------|----------------|
| 1 | CRITICAL | `$buildBAKSegment` (line ~228) | BAK02 always returns "AP" which is not in guideline codes [AC,AD,AK,RD,RJ] | Replace with status-based logic computing correct BAK02 |
| 2 | CRITICAL | `$allowedRefQualifiers` (line 8) | Includes "CO" but guideline REF01 only allows "IA" | Change to `["IA"]` |
| 3 | HIGH | `$buildN9Loop` (line ~398) | `text` field may collapse to scalar due to singleton coercion | Use `$append([], [...])` pattern |
| ... | ... | ... | ... | ... |

**Severity levels**:

- **CRITICAL** — Will cause guideline validation errors. Wrong codes, missing mandatory fields, structural errors.
- **HIGH** — Will cause failures in specific scenarios. Array coercion, missing fallbacks, conditional field gaps.
- **MEDIUM** — Potential issues under edge cases. Missing error handling, incomplete input validation.
- **LOW** — Code quality and pattern violations. Naming, structure, comments.

## Writing the Review to a File

After presenting the findings, write the full review to a file using the Write tool:

- **Path**: place the file alongside the JSONata under review, using the pattern `<jsonata-filename>.review.md`
  - Example: if reviewing `data/partners/acme/855.jsonata`, write to `data/partners/acme/855.review.md`
- **Content**: the complete findings table plus a brief summary section at the top with the total finding counts by severity
- **Summary section format**:

```markdown
# Review: <jsonata-filename>

**Date**: <today's date>
**Guideline**: <outbound guideline set directory or ID>

| Severity | Count |
|----------|-------|
| CRITICAL | N |
| HIGH     | N |
| MEDIUM   | N |
| LOW      | N |

---

<findings table>
```

---

## Quick Reference: Efficient Guideline Lookup

See [references/guidelines-lookup.md](../references/guidelines-lookup.md).
