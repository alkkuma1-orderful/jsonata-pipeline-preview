---
name: summarize-jsonata
description: Summarize JSONata writer, reviewer, and optimizer results for human review
---

# JSONata Summary & Schema Gaps

## Objective

After the writer, reviewer, and optimizer stages have completed, produce:

1. **Summary tables** — Markdown tables summarizing what was fixed in each stage
2. **Schema gaps CSV** — A semicolon-delimited CSV file identifying gaps between the guideline and the template

---

## Prerequisites

This skill runs after the following agents have completed:

- **jsonata-writer**
- **jsonata-reviewer**
- **jsonata-optimizer**

You need:

1. The agent results from writer and optimizer (fix descriptions)
2. The `.review.md` file (severity ratings, findings)
3. The guideline JSON file (`<id>.json` in the guideline set directory)
4. The simplified schema file (`<txn_type>_simplified_schema.json`, X12 JSON → Simplified only)

---

## Step 1 — Create Summary Tables

### Writer Stage Table

Summarize all fixes applied by the writer agent:

| Location | Issue Description | Fix Description |
|---|---|---|
| BAK01 (BAK segment) | Missing mandatory field | Added `transactionSetPurposeCode: "00"` |
| ... | ... | ... |

### Optimizer Stage Table

Summarize all fixes applied (and skipped) by the optimizer agent. Include the severity from the review:

| Location | Issue Description (Severity) | Fix Description |
|---|---|---|
| ACK03/PO103 UOM lookup | **CRITICAL** — UOM lookup has 90+ codes but guideline only allows CA, EA | Added post-lookup validation |
| ... | ... | ... |

Present both tables to the user.

---

## Step 2 — Generate Schema Gaps CSV

Identify gaps between the guideline and the template by cross-referencing:

1. The guideline JSON (`<id>.json`) — for all defined elements, their `use` (mandatory/optional/conditional), and `parameters.codes`
2. The `.jsonata` file (or `.optimized.jsonata`) — for what the template actually produces
3. The `.review.md` — for known issues that represent schema gaps

### Gap Categories

Classify each gap using one of these `Requirement` values:

- **Mandatory Path** — A mandatory guideline element that the template does not map or validate
- **Mandatory Code not supported** — A code in `parameters.codes` for a mandatory element that has no valid mapping in the output schema (X12 JSON schema for outbound, simplified schema for inbound)
- **Optional Path Missing** — An optional/conditional segment or element defined in the guideline but not implemented in the template
- **Code List Partially Supported** — A code list where some but not all guideline codes have valid mappings in the output schema

### CSV Format

Write a semicolon-delimited CSV file to the guideline set directory:

```
<guideline-set-dir>/<transactionType>.schema-gaps.csv
```

Columns (semicolon-separated, ensure semicolons are handled appropriately in output so they do not break the delimiter):

```
Org Name;Txn Type;GuidelineId;Path;QualifierField;Unmapped Code(s);Requirement;Notes
```

Column definitions:

| Column | Description |
|---|---|
| **Org Name** | The partner/organization name derived from the guideline set directory name |
| **Txn Type** | The transaction type (e.g., 855, 856, 810) |
| **GuidelineId** | The guideline set ID (from the JSON filename) |
| **Path** | The `orderfulPath` from the guideline JSON, with array indices replaced by `[]` |
| **QualifierField** | The qualifier field name if the gap is about a specific qualifier (leave empty otherwise) |
| **Unmapped Code(s)** | Comma-separated list of codes that are missing or not allowed |
| **Requirement** | One of the gap categories above |
| **Notes** | Prefixed with `M -` (mandatory) or `O -` (optional), followed by a description |

### How to Identify Gaps

1. **Collect writer-reported gaps** — The jsonata-writer outputs a schema gaps table after completing iterations. Use this as the primary source.
2. **Missing codes** — For each element with `parameters.codes` in the guideline, check if all codes have a valid mapping in the output schema. Flag codes that cannot be mapped.
3. **Extra codes** — Check if the template's lookup tables contain codes not in the guideline's `parameters.codes` or not in the output schema's allowed values. Flag these.
4. **Missing segments** — Check if any segments defined in the guideline (especially conditional ones) are not implemented in the template.
5. **Missing validation** — For mandatory elements, check if the template validates their presence. Flag elements that could silently produce `undefined`.
6. **Check `SCHEMA GAP` comments** — Scan the JSONata file for `/* SCHEMA GAP: ... */` comments left by the writer as additional gap sources.

### Deriving Org Name

Extract the organization name from the guideline set directory name. The directory follows the pattern `<txnType>_to_<org>_<version>`.

---

## Step 3 — Present Results

1. Display the writer and optimizer summary tables
2. Report the schema gaps CSV file path and a count summary:

```
Summary: X schema gaps identified

| Category | Count |
|---|---|
| Mandatory Code not supported | N |
| Mandatory x12 Path | N |
| Optional Path Missing | N |
```