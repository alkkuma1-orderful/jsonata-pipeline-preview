---
name: review-jsonata
description: Review JSONata transformation
---

# JSONata Review Criteria

Review dimensions for evaluating a JSONata transformation against partner guideline constraints, EDI structural requirements, and coding patterns. Dimensions are ordered by priority — start with the ones most likely to cause immediate failures.

This is **transaction type agnostic** — it applies to any X12 transaction type (810, 855, 856, etc.).

---

## 1. No Hardcoded Values

**Goal**: No field value should be a hardcoded constant that cannot be derived from the allowed data sources.

**Allowed data sources**:

1. Simplified input payload (main JSONata input)
2. Source transaction context (`$context.purchaseOrder` / `$purchaseOrder`)
3. Sender/receiver context (`$context.sender` / `$context.receiver`)

**What to check**:

Scan every string literal in the JSONata. For each, determine:

- Is it a **structural constant** (e.g., `"00"` for purposeCode, `"F"` for itemDescriptionTypeCode)? These are OK if the
  guideline specifies them as the only allowed value.
- Is it a **lookup table value** used for mapping? These are OK.
- Is it a **data value** that should come from input? Flag it.
- Is it a **fallback** for a missing field? It should use `$error("Input Error: ...")` instead.

**Red flags**:

- Date strings like `"20240101"` as fallbacks
- Hardcoded product IDs, names, or descriptions
- Fixed prices, quantities, or monetary amounts
- Hardcoded free-text strings for notes, descriptions, or message fields (e.g., `"Line item rejected"`,
  `"Order rejected"`) — these should be derived from input or throw `$error("Input Error: ...")`
- `"EA"` as a unit-of-measure fallback is borderline acceptable but note it

---

## 2. No Input Mutation

**Goal**: The transformation must never manipulate, truncate, trim, or otherwise alter input values in ways that could change their meaning. Input data should be passed through faithfully. If the input does not conform to expectations (e.g., too long, unexpected format), the transformation should throw `$error("Input Error: ...")` rather than silently mutating the value.

**What to check**:

Scan the JSONata for any operations that modify input values before mapping them to the output:

- **Truncation** — `$substring(value, 0, N)` or similar length-limiting operations that silently cut off data
- **Trimming** — `$trim(value)` that removes whitespace which may be semantically significant
- **String replacement** — `$replace()` that strips or substitutes characters from input data

**Exceptions**:

- Formatting conversions required by the EDI standard (e.g., date format conversion from ISO to `YYYYMMDD`) are acceptable
- Padding operations required by the guideline (e.g., zero-padding a code to a fixed length) are acceptable
- Code normalization for lookup table matching (e.g., `$uppercase()` on a qualifier before lookup) is acceptable **only if** the output uses the lookup result, not the mutated input
- `$replace()` for escaping characters in JSON strings is acceptable

**Severity**: CRITICAL if truncation or mutation could cause data loss or misrepresentation. HIGH if the mutation is cosmetic but not required by the guideline.

---

## 3. Input Validation

**Goal**: The transformation should throw `$error("Input Error: ...")` when the input is incompatible with the
guideline, rather than silently producing invalid output.

- Any mandatory field that comes solely from input (not derivable from source transaction) should have a validation
  check
- Fields guarded by `$exists()` that silently produce `undefined` for mandatory elements — these should throw errors
  instead

---

## 4. Unmapped Optional Fields

**Goal**: Identify optional fields defined in the guideline that are not mapped in the JSONata, but could be populated
from available data sources.

**How to check**:

1. Filter the guideline JSON for entries with `"use": "optional"` (and `nodeType = "element"`)
2. For each optional element, check whether the JSONata produces a value for that field's `orderfulPath`
3. For unmapped optional fields, assess whether the field **could** be populated from the input payload, source transaction context, or sender/receiver context
4. Flag fields that have a plausible data source but are not mapped

**What to report**:

- The guideline `path` and `orderfulPath`
- The segment it belongs to
- The likely data source, if one exists
- Whether the field has `notes` in the guideline that suggest the partner expects it

**Severity**: MEDIUM if the guideline includes partner notes or the field has a clear data source. LOW if no partner notes and no obvious data source.

---

## 5. Simplified Schema Compliance (X12 JSON → Simplified only)

**Goal**: Every output field name, type, and enum value in the JSONata must exist in the simplified schema definition (`<txn_type>_simplified_schema.json`).

**How to check**:

1. Read the `<txn_type>_simplified_schema.json` file from the guideline set directory
2. For each output field in the JSONata, verify:
   - The field name exists in the schema's `properties`
   - The field type matches (string, number, array, object)
   - Any string value mapped to an enum field is listed in the schema's `enum` array
3. For each lookup table that maps X12 codes to simplified values:
   - Verify every **output value** in the lookup is a valid enum entry in the schema
   - Flag any invented/hallucinated values not in the schema's enum list

**Severity**: CRITICAL — hallucinated enum values will pass Zod validation only when the input doesn't exercise those paths, but will fail in production.

---

## 6. Guideline Code Compliance (Simplified → X12 JSON only)

**Goal**: Every hardcoded EDI code in the JSONata must be in the guideline's `parameters.codes` list for that element.

**How to check**:

For each code value that appears as a string literal (e.g., `"AP"`, `"00"`, `"IA"`, `"068"`, `"VP"`):

1. Identify which output field the code maps to
2. Find that field's `orderfulPath` in the guideline JSON
3. Verify the value appears in `parameters.codes`

---

## 7. Unmapped Codes / Qualifiers

**Goal**: Every code or qualifier value that can appear in the input must have a corresponding entry in the JSONata's
lookup tables. Incomplete lookup tables cause silent `undefined` values.

**What to check**:

1. **Lookup table completeness** — For each lookup table (e.g., `$statusLookup`, `$productIdQualifierLookup`), identify all possible input values that could be keyed against it
2. **Guideline codes coverage** — For elements mapped via a lookup, verify every code in `parameters.codes` has an entry — or the transform handles the unmapped case
3. **Qualifier passthrough gaps** — For qualifier remapping, verify every inbound qualifier has a mapping to a valid outbound qualifier
4. **Silent undefined paths** — A missing lookup entry returns `undefined`. If that field is mandatory, it will be silently dropped

**Common patterns to inspect**:

- `$lookupTable[inputValue]` — returns `undefined` if `inputValue` is not a key
- `$lookup($table, $key)` — same risk
- Qualifier remapping tables where the inbound uses one code but the table only keys on another

**Severity**: CRITICAL if a mandatory field is silently dropped. HIGH if an optional but common field drops. MEDIUM for rare/edge-case input values.

---

## 8. Conditional Field Requirements

**Goal**: Fields with `conditionalUse` rules must be present when their conditions are met.

**How to check**:

1. Search the guideline JSON for entries with `"conditionalUse"` in their parameters
2. For each, understand the condition (which field triggers it, what values)
3. Verify the JSONata produces the field when the condition is met

Mentally trace a scenario that triggers each condition and confirm the JSONata produces the required output.

---

## 9. Singleton Array Coercion

**Goal**: Every field that the X12 schema requires to be an array must **always** be an array, even when containing a
single element.

**Known risk patterns**:

- **`[...][$exists($)]` pattern** — If only one element passes the filter, JSONata may return a scalar instead of a one-element array
- **Path expressions returning single matches** — `$array[predicate]` returns a scalar when exactly one element matches. Use `$array[predicate][]` to guarantee array
- **Single-element array literals** — `[item]` when `item` is itself an array will flatten. Use `[...][]` to force array

**Good**:

```jsonata
$textItems := [
  $statusNote.description ? {"textualData": $statusNote.description},
  $statusNote.text ? $statusNote.text[].{"textualData": $}
][$exists($)][];
```

**Bad**:

```jsonata
$textItems := [
  $statusNote.description ? {"textualData": $statusNote.description},
  $statusNote.text ? $statusNote.text.{"textualData": $}
][$exists($)];
```

---

## 10. Empty Loop Handling

**Goal**: When there are no items to populate a loop, it must be `undefined` (not `[]`). When items exist, every item
must produce an entry.

```jsonata
/* BAD: Returns empty array when no items */
$result := lineItems.( ... );  /* Could be [] */

/* GOOD: Returns undefined when no items */
$result := $exists(lineItems) and $count(lineItems) > 0
  ? lineItems.( ... )
  : undefined;
```

---

## 11. Coding Patterns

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
- [ ] **Segment filtering** uses `$check_<scope>("SEGMENT")` pattern consistently

---

## 12. Data Coercion & Constraint Safety

**Goal**: The JSONata produces valid output even when input contains unexpected data types (e.g., generated samples with lorem ipsum text in numeric fields, too many segments, invalid qualifier codes).

**What to flag:**

| Anti-pattern | Severity | Fix |
|---|---|---|
| Bare `$number($inputField)` on any input-sourced value | HIGH | Use `$safeDecimal()` or type-check first |
| Numeric comparison via `$number(a) = $number(b)` | MEDIUM | Use direct equality `a = b` |
| Output field not defined in guideline (e.g., `description`, `hashTotal`, `requestReferenceNumber`) | HIGH | Remove from output |
| `$allowedRefCodes` (or similar) includes codes not in guideline `validInputs` | CRITICAL | Restrict to guideline-allowed codes only |
| Array output can exceed guideline `maxUse` without limiting | HIGH | Add `[$arr[0..N-1]]` cap |
| String field without `$substring` truncation when guideline has `maxLength` | MEDIUM | Add `$truncate($val, maxLen)` |
| Missing `$safeDecimal` / `$truncate` utility functions | LOW | Add utilities after `$removeEmpty` |
| Context-sourced mandatory field without fallback (e.g., `$sender.isaIdQualifier` used directly) | CRITICAL | Add ternary fallback: `$val ? $val : "ZZ"` |
| Field output inside loop that guideline doesn't define for that loop (e.g., DTM in ACK_loop) | HIGH | Remove from loop output |
| ISA `interchangeControlStandardsIdentifier` present when guideline uses `repetitionSeparator` | HIGH | Remove — 4010+ guidelines don't use this field |

**How to check:** Read the guideline JSON for the current guideline set. For each output field in the JSONata:

1. Verify the field path exists in the guideline — flag any output field that doesn't
2. If the guideline specifies `validInputs` for a qualifier/code field, verify the JSONata filters to only those values
3. If the guideline specifies `maxLength`, verify truncation is applied
4. If the field type is numeric (N, R, decimal), verify safe coercion is used (not bare `$number()`)
5. If the guideline specifies `maxUse` for a segment/loop, verify the output is capped
6. For ISA/GS header fields sourced from `$context.sender`/`$context.receiver`, verify fallback values exist for when context is undefined
7. For each loop (ACK_loop, N1_loop, etc.), verify all output children are defined in the guideline for that specific loop path

---

## Severity Levels

- **CRITICAL** — Will cause guideline validation errors. Wrong codes, missing mandatory fields, structural errors.
- **HIGH** — Will cause failures in specific scenarios. Array coercion, missing fallbacks, conditional field gaps.
- **MEDIUM** — Potential issues under edge cases. Missing error handling, incomplete input validation.
- **LOW** — Code quality and pattern violations. Naming, structure, comments.

---

