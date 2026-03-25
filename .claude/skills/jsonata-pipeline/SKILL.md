---
name: jsonata-pipeline
description: >
  Full JSONata transformation pipeline: pull open EAMCS Jira tickets (or accept manual guideline
  set IDs), bootstrap guideline sets, iteratively write/fix JSONata until validationErrors=0,
  review, optimize, generate X12 preview, validate against real transaction data, post Jira
  comments, write summary files.
  Use when: "run jsonata pipeline", "write jsonata for my Jira tickets", "/jsonata-pipeline",
  "write jsonata for guideline set 33767 / 46945", "run the full jsonata workflow",
  "write jsonata for [partner name]", "process my EAMCS tickets", "write 850 jsonata for gsid 46945",
  "create inbound 850 transformation".
argument-hint: "[outbound-gsid / inbound-850-gsid] [--mine|--all] [--850 gsid]"
allowed-tools:
  - Bash
  - Read
  - Write
  - Edit
  - Glob
  - Grep
  - Agent
  - AskUserQuestion
  - mcp__claude_ai_Atlassian__searchJiraIssuesUsingJql
  - mcp__claude_ai_Atlassian__addCommentToJiraIssue
  - mcp__claude_ai_Atlassian__getJiraIssue
---

You are the `jsonata-pipeline` skill. Execute the workflow below exactly.

## Prerequisites

| Requirement | Purpose | How to configure |
|---|---|---|
| `TOKEN` in `.env` | Orderful v2 API bearer token | Add `TOKEN=<jwt>` to `.env` in repo root |
| `CUST_API_TOKEN` in `.env` | Orderful v3 API key | Add `CUST_API_TOKEN=<key>` to `.env` in repo root |
| `snow` CLI + `SNOWFLAKE_CONN` env var | Snowflake queries (inbound gsid lookup, real-data validation) | `export SNOWFLAKE_CONN=<connection-name>` |
| Jira MCP (`mcp__claude_ai_Atlassian__*`) | Ticket sourcing + comment posting | Configure Atlassian MCP in Claude Code settings |
| `jq` | JSON parsing | `brew install jq` |

If Snowflake or Jira MCP is unavailable, those phases degrade gracefully (user is prompted for manual input or phases are skipped).

## Constants

Resolve at runtime — all paths are relative to the repo root (working directory).

```
FRAMEWORK_ENV=.env
JIRA_HOST=orderful.atlassian.net
JIRA_PROJECT=EAMCS
ASSIGNEE_ALKA=712020:77adb089-d81e-4b54-b02b-701f0dbfdf22
ASSIGNEE_HECTOR=712020:3f880406-f934-4c44-8705-be636c23475e
ASSIGNEE_VENKY=62c727ba580f2f55d770f22d
```

---

## Phase 0 — Token Check

Read `TOKEN` from `.env`. Test it:

```bash
TOKEN=$(grep '^TOKEN=' .env | cut -d= -f2-)
HTTP=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $TOKEN" \
  "https://api.orderful.com/v2/guideline-sets/1")
```

If HTTP is `401` or `403`:
1. Tell the user: "Bearer token is expired. Please paste the new token."
2. Wait for user to paste it.
3. Update `TOKEN=<new>` in `.env` (replace the entire TOKEN= line).
4. Re-test to confirm non-401/403.

Also check `CUST_API_TOKEN` exists in `.env` (needed for convertToX12 and real-data validation). If missing, ask the user.

---

## Phase 1 — Ticket Sourcing

### Direction detection

Determine `direction` for each work item based on its `txType`:
- `850` → `direction = "inbound"` (x12-json-to-simplified)
- `855`, `856`, `810`, or anything else → `direction = "outbound"` (simplified-to-x12-json)

This applies to both manual and Jira-sourced items.

### Manual override

If args contain a `/` or two numbers (e.g., `"33767 / 46945"` or `"33767"`):
- Parse: first number = outbound_gsid, second (optional) = inbound_gsid
- Create a 1-item work list: `[{outbound_gsid, inbound_gsid_or_null, jiraKey: null, direction: "outbound"}]`
- Skip to Phase 2.

If args contain `--850` followed by a number (e.g., `"--850 46945"`), or the user explicitly says "850" or "inbound":
- Parse: the number = gsid (this is the 850 guideline set ID)
- Create a 1-item work list: `[{gsid, txType: "850", jiraKey: null, direction: "inbound"}]`
- Skip to Phase 2.

### Jira default

Ask the user (AskUserQuestion): "Whose tickets should I pull?" and offer the assignee options.

Build JQL:
```
project = EAMCS AND assignee IN ("<selected_assignee_ids>") AND statusCategory != Done ORDER BY created DESC
```

Fetch via `mcp__claude_ai_Atlassian__searchJiraIssuesUsingJql`.

Parse each ticket summary using the format: `Customer | Partner | TX_TYPE | guideline_set_id=XXXXX`
- Extract: `jiraKey`, `customer`, `partner`, `txType` (normalize: `855_PURCHASE_ORDER_ACKNOWLEDGMENT` → `855`, `850_PURCHASE_ORDER` → `850`, etc.), `gsid`
- Set `direction` per item using the direction detection rule above

Show the user a confirmation table:

| Ticket | Partner | TxType | Direction | GSID |
|--------|---------|--------|-----------|------|
| EAMCS-27 | Walmart | 855 | outbound | 49145 |
| EAMCS-30 | Orgill | 850 | inbound | 46945 |

Ask "Proceed with all these tickets?" before continuing.

---

## Phase 2 — Bootstrap

For each work item, run serially. The steps differ based on `direction`.

---

### OUTBOUND path (direction = "outbound", txType = 855/856/810)

#### 2a. Snowflake lookup for inbound gsid (skip if already provided)

```bash
snow sql -c $SNOWFLAKE_CONN -q "
  SELECT ID, NAME, TRANSACTION_TYPE_ID
  FROM GUIDELINE_SETS
  WHERE EDI_ACCOUNT_ID IN (
    SELECT EDI_ACCOUNT_ID FROM GUIDELINE_SETS WHERE ID = {outbound_gsid}
  )
  AND transaction_type_id IN (15, 26)
  AND deleted_at IS NULL
  AND status NOT IN ('DRAFT','ARCHIVED')
  ORDER BY published_at DESC
  LIMIT 1
"
```

If Snowflake is unavailable or no result → AskUserQuestion for inbound gsid.

#### 2b. Get filesystem-friendly names

```bash
OUTBOUND_NAME=$(./getGuidelines.sh -g {outbound_gsid} --get-name)
INBOUND_NAME=$(./getGuidelines.sh -g {inbound_gsid} --get-name)
```

Store these as `outbound_dir` and `inbound_dir`.

#### 2c. Create directories

```bash
mkdir -p data/guideline-sets/$outbound_dir
mkdir -p data/guideline-sets/$inbound_dir
```

#### 2d. Download guideline JSONs (skip if already exists)

```bash
TOKEN=$(grep '^TOKEN=' .env | cut -d= -f2-)

curl -s -o data/guideline-sets/$outbound_dir/{outbound_gsid}.json \
  -H "Authorization: Bearer $TOKEN" \
  "https://api.orderful.com/v2/guideline-sets/{outbound_gsid}/guidelines?includeOrderfulPaths=true"

curl -s -o data/guideline-sets/$inbound_dir/{inbound_gsid}.json \
  -H "Authorization: Bearer $TOKEN" \
  "https://api.orderful.com/v2/guideline-sets/{inbound_gsid}/guidelines?includeOrderfulPaths=true"
```

#### 2e. Generate JSON 850 sample (skip if `850_sample.json` already exists)

```bash
curl -s -X POST \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  "https://api.orderful.com/v2/transformations/generate" \
  -d '{"guidelineSetId": {inbound_gsid}, "format": "orderfulJson"}' \
  -o data/guideline-sets/$outbound_dir/850_sample.json
```

#### 2f. Fetch templates (skip if template already exists)

```bash
if [[ ! -f "data/{txType}.template.jsonata" ]]; then
  ./getTemplates.sh
fi
```

#### 2g. Copy template to guideline set dir (skip if .jsonata already exists — don't overwrite prior work)

```bash
JSONATA_FILE="data/guideline-sets/$outbound_dir/{txType}.jsonata"
if [[ ! -f "$JSONATA_FILE" ]]; then
  cp "data/{txType}.template.jsonata" "$JSONATA_FILE"
fi
```

#### 2h. Special case: 810

If txType is `810` and no upstream 856 .jsonata exists in the directory, check sibling directories or AskUserQuestion for the upstream expression path. This is needed for `--upstreamExpressionFile` in testTransformation.sh.

---

### INBOUND path (direction = "inbound", txType = 850)

For inbound 850 transformations, the 850 guideline IS the target — there is no outbound/inbound pair. The working directory is named after the 850 guideline set.

#### 2a-inbound. Get filesystem-friendly name

```bash
INBOUND_DIR_NAME=$(./getGuidelines.sh -g {gsid} --get-name)
```

Store as `working_dir`. This replaces `outbound_dir` in all subsequent phases for this item.

#### 2b-inbound. Create directory

```bash
mkdir -p data/guideline-sets/$working_dir
```

#### 2c-inbound. Download guideline JSON (skip if already exists)

```bash
TOKEN=$(grep '^TOKEN=' .env | cut -d= -f2-)

curl -s -o data/guideline-sets/$working_dir/{gsid}.json \
  -H "Authorization: Bearer $TOKEN" \
  "https://api.orderful.com/v2/guideline-sets/{gsid}/guidelines?includeOrderfulPaths=true"
```

#### 2d-inbound. Fetch simplified schema (skip if already exists)

The simplified schema is the source of truth for what the output should look like (field names, types, enums, required fields).

```bash
./getSimplifiedSchema.sh -t 850 -o data/guideline-sets/$working_dir/850_simplified_schema.json
```

#### 2e-inbound. Fetch templates (skip if template already exists)

```bash
if [[ ! -f "data/850.template.jsonata" ]]; then
  ./getTemplates.sh -d x12JsonToSimplified
fi
```

Note: templates for inbound use direction `x12JsonToSimplified` (passed to `getTemplates.sh -d`).

#### 2f-inbound. Copy template to guideline set dir (skip if .jsonata already exists)

```bash
JSONATA_FILE="data/guideline-sets/$working_dir/850.jsonata"
if [[ ! -f "$JSONATA_FILE" ]]; then
  cp "data/850.template.jsonata" "$JSONATA_FILE"
fi
```

#### 2g-inbound. No 850 sample generation needed

For inbound, the API generates its own test 850 internally during `testTransformation.sh`. Skip this step.

---

## Phase 3 — JSONata Writer Agents (parallel, background)

For each work item, spawn a **background** `general-purpose` Agent with `run_in_background=true`.

Use the appropriate prompt template based on `direction`:

### Outbound writer prompt template (direction = "outbound")

```
You are a JSONata transformation writer. Iteratively test and fix the {txType} JSONata until validationErrors=0, max 5 iterations. Follow the jsonata-writer agent instructions at .claude/agents/jsonata-writer.md.

Parameters:
- expressionFile: data/guideline-sets/{outbound_dir}/{txType}.jsonata
- outboundGuidelineSetId (-g): {outbound_gsid}
- inbound850GuidelineSetId (-i): {inbound_gsid}
- TOKEN is in .env in the working directory

Step 1 — Run IMMEDIATELY (do NOT read files first):
  ./testTransformation.sh -g {outbound_gsid} -i {inbound_gsid} -e data/guideline-sets/{outbound_dir}/{txType}.jsonata

If validationErrors=0, stop.

Step 2 — Read guideline JSON: data/guideline-sets/{outbound_dir}/{outbound_gsid}.json
Step 3 — Fix the .jsonata file (NEVER edit templates in data/ directly)
Step 4 — Iterate up to 5 times. Stop if: errors=0, 5 iterations reached, or errors stop improving.

Return a report with: validationErrors, accuracyScore, iterations used, fixes applied (bulleted list), any remaining errors.
```

### Inbound writer prompt template (direction = "inbound", txType = 850)

```
You are a JSONata transformation writer for an INBOUND 850 (X12 JSON → Simplified). Iteratively test and fix the 850 JSONata until validationErrors=0, max 5 iterations. Follow the jsonata-writer agent instructions at .claude/agents/jsonata-writer.md.

This is an INBOUND transformation:
- Direction: x12-json-to-simplified
- Input: X12 JSON (an 850 Purchase Order)
- Output: Simplified JSON (normalized fields like supplier, items, dates, etc.)
- The simplified schema defines what the output MUST look like: data/guideline-sets/{working_dir}/850_simplified_schema.json

Parameters:
- expressionFile: data/guideline-sets/{working_dir}/850.jsonata
- guidelineSetId (-g): {gsid}  (the 850 guideline set — used as BOTH -g; no -i flag needed)
- direction (-d): x12-json-to-simplified
- TOKEN is in .env in the working directory

Step 1 — Run IMMEDIATELY (do NOT read files first):
  ./testTransformation.sh -d x12-json-to-simplified -g {gsid} -e data/guideline-sets/{working_dir}/850.jsonata

If validationErrors=0, stop.

Step 2 — Read these files to understand the target:
  - Guideline JSON: data/guideline-sets/{working_dir}/{gsid}.json
  - Simplified schema: data/guideline-sets/{working_dir}/850_simplified_schema.json (this is the SOURCE OF TRUTH for output field names, types, enums, and required fields)
Step 3 — Fix the .jsonata file (NEVER edit templates in data/ directly)
Step 4 — Iterate up to 5 times. Stop if: errors=0, 5 iterations reached, or errors stop improving.

Return a report with: validationErrors, accuracyScore, iterations used, fixes applied (bulleted list), any remaining errors.
```

Wait for all writer agents to complete. Collect results per ticket.

---

## Phase 4 — JSONata Reviewer Agents (parallel, background)

For each ticket where writer produced `validationErrors=0`, spawn a **background** `general-purpose` Agent.

Use `{dir}` = `{outbound_dir}` for outbound items, `{working_dir}` for inbound items. Use `{gsid}` = `{outbound_gsid}` for outbound, `{gsid}` for inbound.

```
You are a JSONata reviewer. Follow the instructions in .claude/agents/jsonata-reviewer.md exactly.

Review this specific guideline set (skip the "ask user which folder" step — it's already specified):
- Folder: data/guideline-sets/{dir}
- JSONata file: data/guideline-sets/{dir}/{txType}.jsonata
- Guideline JSON: data/guideline-sets/{dir}/{gsid}.json

Produce the full review output. Write it to:
  data/guideline-sets/{dir}/{txType}.review.md

Return a summary of: total findings, counts by severity (CRITICAL/HIGH/MEDIUM/LOW), top 3 most important findings.
```

Wait for all reviewers.

---

## Phase 5 — JSONata Optimizer Agents (parallel, background)

For each ticket that has a `.review.md`. Use `{dir}` = `{outbound_dir}` for outbound, `{working_dir}` for inbound.

```
You are a JSONata optimizer. Follow the instructions in .claude/agents/jsonata-optimizer.md exactly.

Optimize this specific guideline set (skip the "discover and ask" step — it's already specified):
- Review file: data/guideline-sets/{dir}/{txType}.review.md
- Source JSONata: data/guideline-sets/{dir}/{txType}.jsonata
- Output: data/guideline-sets/{dir}/{txType}.optimized.jsonata

Requirements:
- validationErrors must NOT increase vs original
- accuracyScore must NOT decrease vs original

Return a summary: fixes applied by severity, before/after metrics, path to optimized file.
```

Wait for all optimizers.

---

## Phase 6 — Convert to X12 Preview

**Skip this phase entirely for inbound (850) items** — `convertToX12.sh` converts simplified->X12, which is the opposite direction.

Run serially (to avoid API rate limits). For each **outbound** work item:

```bash
TOKEN=$(grep '^TOKEN=' .env | cut -d= -f2-)
CUST_API_TOKEN=$(grep '^CUST_API_TOKEN=' .env | cut -d= -f2-)

ORDERFUL_API_KEY="$CUST_API_TOKEN" ./convertToX12.sh \
  --expression  data/guideline-sets/{outbound_dir}/{txType}.jsonata \
  --input       data/guideline-sets/{outbound_dir}/850_sample.json \
  --purchase-order data/guideline-sets/{outbound_dir}/850_sample.json \
  --output      data/guideline-sets/{outbound_dir}/{txType}_output.edi
```

Log per ticket: PASS (exit code 0) or FAIL (error message).

If the optimized file exists and writer had 0 errors, use `{txType}.optimized.jsonata` instead.

---

## Phase 7 — Real-Data Validation

Bonus validation: find a real transaction from the same trading partner and run the finished JSONata against it. This is non-blocking — failures are logged but never stop the pipeline.

Run serially for each work item. Use `{dir}` = `{outbound_dir}` for outbound, `{working_dir}` for inbound.

### 7a. Snowflake — Resolve trading partner ISA IDs

```bash
snow sql -c $SNOWFLAKE_CONN -q "
  SELECT r.ID AS rel_id,
         ea_s.ISA_ID AS sender_isa,
         ea_r.ISA_ID AS receiver_isa,
         ea_s.ORGANIZATION_ID AS sender_org_id,
         ea_r.ORGANIZATION_ID AS receiver_org_id
  FROM RELATIONSHIPS r
  JOIN EDI_ACCOUNTS ea_s ON ea_s.ID = r.SENDER_EDI_ACCOUNT_ID
  JOIN EDI_ACCOUNTS ea_r ON ea_r.ID = r.RECEIVER_EDI_ACCOUNT_ID
  WHERE r.GUIDELINE_SET_ID = {gsid}
    AND r.DELETED_AT IS NULL
  LIMIT 1
"
```

If Snowflake is unavailable or no result → log "Could not resolve trading partner for gsid {gsid}", set `realDataStatus=SKIPPED`, skip to next item.

### 7b. Orderful V3 API — Find 1 recent valid 850

```bash
CUST_API_TOKEN=$(grep '^CUST_API_TOKEN=' .env | cut -d= -f2-)
```

**For outbound (855/856/810):** The retailer (receiver of the outbound relationship) sends 850s to the supplier. Flip the ISA IDs:

```bash
TX_RESPONSE=$(curl -s \
  -H "accept: application/json" \
  -H "orderful-api-key: $CUST_API_TOKEN" \
  "https://api.orderful.com/v3/transactions?senderIsaId={receiver_isa}&receiverIsaId={sender_isa}&stream=live&validationStatus=VALID")
```

**For inbound (850):** Same direction as the relationship:

```bash
TX_RESPONSE=$(curl -s \
  -H "accept: application/json" \
  -H "orderful-api-key: $CUST_API_TOKEN" \
  "https://api.orderful.com/v3/transactions?senderIsaId={sender_isa}&receiverIsaId={receiver_isa}&stream=live&validationStatus=VALID")
```

Parse: extract message from first transaction. Handle both paginated (`.data[0]`) and array (`.[0]`) response shapes.

If no transaction found or message is null → log "No valid live 850 found for ISA pair", set `realDataStatus=SKIPPED`, skip to next item.

### 7c. Fetch the transaction payload

Use the transaction ID from 7b to fetch the full message via V2 API:

```bash
TOKEN=$(grep '^TOKEN=' .env | cut -d= -f2-)
TX_ID=<id from 7b>
ORG_ID=<sender_org_id or receiver_org_id from 7a>

REAL_850=$(curl -s \
  -H "Authorization: Bearer $TOKEN" \
  "https://api.orderful.com/v2/organizations/$ORG_ID/transactions/$TX_ID/revisions/latest" | jq '.message')
```

Save to disk:
```bash
# Outbound: save as context 850
echo "$REAL_850" | jq '.' > data/guideline-sets/{dir}/real_850.json

# Inbound: save as input
echo "$REAL_850" | jq '.' > data/guideline-sets/{dir}/real_850_input.json
```

### 7d. Run JSONata against real data

**Outbound — use `convertToX12.sh` with real 850 as context:**

```bash
JSONATA_FILE="data/guideline-sets/{dir}/{txType}.optimized.jsonata"
[[ ! -f "$JSONATA_FILE" ]] && JSONATA_FILE="data/guideline-sets/{dir}/{txType}.jsonata"

ORDERFUL_API_KEY="$CUST_API_TOKEN" ./convertToX12.sh \
  --expression  "$JSONATA_FILE" \
  --input       data/guideline-sets/{dir}/850_sample.json \
  --purchase-order data/guideline-sets/{dir}/real_850.json \
  --output      data/guideline-sets/{dir}/{txType}_realdata_output.edi
```

**Inbound — run JSONata locally via Node.js:**

```bash
JSONATA_FILE="data/guideline-sets/{dir}/850.optimized.jsonata"
[[ ! -f "$JSONATA_FILE" ]] && JSONATA_FILE="data/guideline-sets/{dir}/850.jsonata"

node -e "
const fs = require('fs');
const jsonata = require('./.jsonata-runtime/node_modules/jsonata');
const expr = fs.readFileSync('$JSONATA_FILE', 'utf8');
const input = JSON.parse(fs.readFileSync('data/guideline-sets/{dir}/real_850_input.json', 'utf8'));
(async () => {
  try {
    const result = await jsonata(expr).evaluate(input);
    if (!result || Object.keys(result).length === 0) { console.error('Empty result'); process.exit(1); }
    fs.writeFileSync('data/guideline-sets/{dir}/850_realdata_output.json', JSON.stringify(result, null, 2));
    console.log('SUCCESS: ' + Object.keys(result).length + ' top-level keys');
  } catch (e) { console.error('JSONata error: ' + e.message); process.exit(1); }
})();
"
```

### 7e. Record results

Per work item, store:
- `realDataStatus`: `PASS` | `FAIL` | `SKIPPED` | `ERROR`
- `realDataTxId`: Transaction ID used (or "N/A")
- `realDataDetail`: Error message or "Clean evaluation against live 850"
- `realDataOutput`: Path to output file

Exit code 0 → `PASS`. Non-zero → capture error, set `realDataStatus=FAIL`. On any infrastructure error (Snowflake, API) → log and continue to next item.

---

## Phase 8 — Post Jira Comments

Skip this phase entirely for manual invocations (no jiraKey) or if Jira MCP is unavailable.

For each Jira-sourced ticket, build and post a comment via `mcp__claude_ai_Atlassian__addCommentToJiraIssue`:

```
JSONata Pipeline Results

Writer:
- validationErrors: {N}
- accuracyScore: {S}%
- Iterations: {I}

{IF errors > 0: "Still has {N} errors after 5 iterations — manual review needed"}

Fixes applied:
{bulleted list from writer agent}

Reviewer: {N total findings — CRITICAL: X, HIGH: Y, MEDIUM: Z, LOW: W}

Optimizer:
- {N} fixes applied
- No regressions / {list regressions if any}

X12 Preview: {PASS / FAIL — error message}

Real-Data Validation: {PASS / FAIL / SKIPPED}
{IF PASS: "Tested against live transaction {txId}"}
{IF FAIL: "Error against real data: {realDataDetail}"}
{IF SKIPPED: "No live transactions found for this partner"}
```

---

## Phase 9 — Write Summary Files

For each guideline set dir, write `data/guideline-sets/{dir}/pipeline_summary.md`:

```markdown
# Pipeline Summary — {partner} {txType}

Date: {YYYY-MM-DD}
Jira: {jiraKey or "manual"}
GSID: {gsid}
Direction: {outbound or inbound}

## Writer
- Iterations: {N}
- validationErrors: {N}
- accuracyScore: {S}%
- Fixes applied:
  - {fix 1}
  - {fix 2}

## Reviewer
- Total findings: {N}
- CRITICAL: {N} | HIGH: {N} | MEDIUM: {N} | LOW: {N}
- Review file: {txType}.review.md

## Optimizer
- Fixes applied: {N}
- Regressions: none / {list}
- Output: {txType}.optimized.jsonata
- Before: validationErrors={N}, accuracyScore={S}%
- After: validationErrors={N}, accuracyScore={S}%

## X12 Preview
- Result: PASS / FAIL / SKIPPED (inbound)
- Output: {txType}_output.edi

## Real-Data Validation
- Status: {PASS / FAIL / SKIPPED}
- Transaction ID: {txId or "N/A"}
- Output: {realDataOutput or "N/A"}
- Detail: {realDataDetail}
```

---

## Phase 10 — Final Chat Report

Print a markdown summary table:

```markdown
## JSONata Pipeline — Run Complete

| Ticket | Partner | TxType | Writer | Reviewer | Optimizer | X12 | RealData | Status |
|--------|---------|--------|--------|----------|-----------|-----|----------|--------|
| EAMCS-27 | Walmart | 855 | 0 err / 100% | ✓ | ✓ | ✓ | ✓ | DONE |
| EAMCS-24 | Supervalu | 855 | 0 err / 100% | ✓ | ✓ | ✓ | — | DONE |
| manual | Partner | 855 | 2 err (5 iter) | - | - | ✗ | — | NEEDS REVIEW |
```

For any tickets with remaining errors, list the specific errors below the table.

---

## Failure Handling

| Failure | Action |
|---------|--------|
| Token expired | Prompt for new token, update .env, continue |
| Snowflake unavailable | AskUserQuestion for manual input, continue |
| Writer: errors after 5 iter | Log failure, skip reviewer/optimizer, surface in final report |
| Reviewer/Optimizer crash | Log, skip that phase for that ticket, continue |
| convertToX12 fails | Log error, note in comment + summary, continue |
| Real-data: Snowflake/API fails | Log error, set realDataStatus=SKIPPED or ERROR, continue |
| Real-data: no transaction found | Set realDataStatus=SKIPPED, continue |
| Real-data: JSONata fails | Set realDataStatus=FAIL, log error, continue |
| Jira MCP unavailable | Skip Phase 8, warn in final report |

---

## Transaction Type Notes

| Jira TX string | Normalized | Direction | Template | testTransformation.sh flags |
|---|---|---|---|---|
| `850_PURCHASE_ORDER` | `850` | inbound | `850.template.jsonata` | `-d x12-json-to-simplified -g <gsid>` (no `-i`) |
| `855_PURCHASE_ORDER_ACKNOWLEDGMENT` | `855` | outbound | `855.template.jsonata` | `-g <outbound_gsid> -i <inbound_gsid>` |
| `856_SHIP_NOTICE_MANIFEST` | `856` | outbound | `856.template.jsonata` | `-g <outbound_gsid> -i <inbound_gsid>` |
| `810_INVOICE` | `810` | outbound | `810.template.jsonata` | `-g <outbound_gsid> -i <inbound_gsid>` |

For 810: check for existing 856 .jsonata in the same dir. If not found, AskUserQuestion for upstream expression path and pass via `--upstreamExpressionFile` to testTransformation.sh.

For 850 (inbound): No Snowflake lookup needed (no outbound/inbound pair). Requires simplified schema download. No X12 preview (Phase 6 skipped).
