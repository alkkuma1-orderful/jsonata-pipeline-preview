#!/bin/bash
#
# CLI for JSONata Generator workflow
#
# RECOMMENDED: Use the shell script launcher instead of calling this directly:
#   ./start.sh
#
# The shell script (start.sh) implements a two-stage pattern:
#   Stage 1: Updates git repos (shell script - rarely changes)
#   Stage 2: Runs this CLI with fresh code (after git pull)
#
# This ensures you always run the latest version of the CLI code.
#
# This script:
# 1. Verifies prerequisites (API connectivity check)
# 2. Prompts for TOKEN if not set (or uses --token in non-interactive mode)
# 3. Cleans up old JSONata templates and guideline sets (with prompt in interactive mode)
# 4. Fetches latest JSONata templates from the API to data/ folder
# 5. Downloads guideline sets (JSON + PDF)
# 6. Prompts user to continue with /jsonatagod:write-jsonata (or auto-continues in non-interactive mode)
#
# Usage:
#   # Via shell script (recommended - ensures fresh code)
#   ./start.sh
#
#   # Direct invocation
#   ./cli.sh
#
#   # Non-interactive mode
#   ./cli.sh \
#     --non-interactive \
#     --token "your-token" \
#     --guideline-sets 110503,109909
#
#   # X12-JSON-to-Simplified mode (850 transformation development)
#   ./cli.sh -d x12-json-to-simplified --850-guideline-set 109909
#
# Options:
#   --direction, -d <dir>    Transformation direction: simplified-to-x12-json or x12-json-to-simplified (default: simplified-to-x12-json)
#   --guideline-sets <ids>   Comma-separated guideline set IDs to download (optional)
#   --upstream-expression <path>  Path to an upstream JSONata expression file (optional, e.g., 856 for 810 testing)
#   --token <token>          Bearer token for API authentication (required in non-interactive mode)
#   --non-interactive        Run without prompts (requires --token if not in env)
#   --help, -h               Show usage information
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Configuration constants
DATA_DIR="$SCRIPT_DIR/data"
GUIDELINE_SETS_DIR="$DATA_DIR/guideline-sets"

# Default values
DIRECTION=""
INBOUND_850_GUIDELINE_SET_ID=""
INBOUND_850_NAME_PREFIX=""
OUTBOUND_GUIDELINE_SET_ID=""
OUTBOUND_NAME_PREFIX=""
UPSTREAM_EXPRESSION_FILE=""
TOKEN_ARG=""
NON_INTERACTIVE=false

# Parse arguments
print_usage() {
    cat << EOF

Usage:
  ./cli.sh [options]

Options:
  --direction, -d <dir>            Transformation direction: simplified-to-x12-json or x12-json-to-simplified (default: simplified-to-x12-json)
  --850-guideline-set <id>         The 850 (Purchase Order) guideline set ID (required for generating sample 850)
  --outbound-guideline-set <id>    The outbound guideline set ID (855, 856, etc.) - not needed for x12-json-to-simplified
  --upstream-expression <path>      Path to an upstream JSONata expression file (optional, e.g., 856 for 810 testing)
  --token <token>                  Bearer token for API authentication (required in non-interactive mode if not in env)
  --non-interactive                Run without prompts - useful for CI/CD pipelines
  --help, -h                       Show this help message

Environment Variables:
  TOKEN            Bearer token for API authentication
  API_URL          API base URL (default: https://api.orderful.com)

Examples:
  # Recommended: Use the shell script launcher (ensures fresh code)
  $ ./start.sh

  # Simplified-to-X12-JSON mode (default):
  $ ./start.sh \\
      --850-guideline-set 109909 \\
      --outbound-guideline-set 110503

  # X12-JSON-to-Simplified mode (850 transformation development):
  $ ./start.sh -d x12-json-to-simplified --850-guideline-set 109909

  # Non-interactive simplified-to-x12-json mode for CI/CD:
  $ ./start.sh \\
      --non-interactive \\
      --token "your-token" \\
      --850-guideline-set 109909 \\
      --outbound-guideline-set 110503

  # Testing with an upstream expression (e.g., 856 for 810 testing)
  $ ./start.sh \\
      --850-guideline-set 109909 \\
      --outbound-guideline-set 110536 \\
      --upstream-expression ./data/guideline-sets/856_to_orgill_orgillinc_v1.0/856.jsonata

  # Direct invocation
  $ ./cli.sh

Workflow:
  The start.sh script uses a two-stage pattern:
  Stage 1 (shell): Updates git repos first
  Stage 2 (shell): Runs this CLI with fresh code

  This ensures you always run the latest version after git pull.

EOF
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --direction|-d)
            DIRECTION="$2"
            shift 2
            ;;
        --850-guideline-set)
            INBOUND_850_GUIDELINE_SET_ID="$2"
            shift 2
            ;;
        --outbound-guideline-set)
            OUTBOUND_GUIDELINE_SET_ID="$2"
            shift 2
            ;;
        --upstream-expression|--asn-expression)
            UPSTREAM_EXPRESSION_FILE="$2"
            shift 2
            ;;
        --token)
            TOKEN_ARG="$2"
            shift 2
            ;;
        --non-interactive)
            NON_INTERACTIVE=true
            shift
            ;;
        --help|-h)
            print_usage
            exit 0
            ;;
        *)
            shift
            ;;
    esac
done

# Prompt for direction if not provided
if [[ -z "$DIRECTION" ]]; then
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        DIRECTION="simplified-to-x12-json"
    else
        echo ""
        echo "> Select transformation direction:"
        echo "  1) simplified-to-x12-json    - Simplified -> X12 JSON (855/856/810) (default)"
        echo "  2) x12-json-to-simplified    - X12 JSON (850) -> Simplified"
        echo ""
        read -rp "> Direction (1/2): " dir_choice
        case "$dir_choice" in
            2|x12-json-to-simplified)
                DIRECTION="x12-json-to-simplified"
                ;;
            *)
                DIRECTION="simplified-to-x12-json"
                ;;
        esac
        echo -e "  ${GREEN}✓${NC} Direction: $DIRECTION"
    fi
fi

# Validate direction value
if [[ "$DIRECTION" != "simplified-to-x12-json" && "$DIRECTION" != "x12-json-to-simplified" ]]; then
    echo -e "${RED}Error: --direction (-d) must be 'simplified-to-x12-json' or 'x12-json-to-simplified'${NC}"
    print_usage
    exit 1
fi

# Apply CLI arg for token if provided and export for child processes
if [[ -n "$TOKEN_ARG" ]]; then
    TOKEN="$TOKEN_ARG"
elif [[ -n "$TOKEN" ]]; then
    : # TOKEN already set from env
fi
# Strip "Bearer " prefix if provided (avoid "Bearer Bearer <token>" in headers)
TOKEN="${TOKEN#Bearer }"
export TOKEN

# ============================================
# Core Functions
# ============================================

ensure_token() {
    # Priority: CLI arg > env var > prompt (interactive only)
    if [[ -n "$TOKEN" ]]; then
        return 0
    fi

    # In non-interactive mode, TOKEN is required
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        echo -e "${RED}Error: TOKEN is required in non-interactive mode.${NC}"
        echo "Set via environment variable or --token flag."
        exit 1
    fi

    # Interactive mode: prompt user
    echo "> TOKEN not found in environment"
    echo "> You can set it in .env file or provide it now"
    echo ""
    read -rp "> Enter TOKEN (or press Enter to skip): " TOKEN

    if [[ -n "$TOKEN" ]]; then
        export TOKEN
        echo -e "  ${GREEN}✓${NC} TOKEN set for this session"
        echo ""
        echo "  Tip: Add TOKEN to your .env file to avoid entering it each time"
    else
        echo -e "  ${YELLOW}Warning: Skipping TOKEN - API calls may fail${NC}"
    fi
}

verify_prerequisites() {
    echo ""
    echo "> Step 1: Verifying prerequisites..."

    local all_good=true

    # Check jq (required for JSON parsing)
    if command -v jq >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} jq is installed"
    else
        echo -e "  ${RED}Error: jq not found (required for JSON parsing)${NC}"
        echo "     -> Install with: brew install jq"
        all_good=false
    fi

    # Check claude CLI
    if command -v claude >/dev/null 2>&1; then
        echo -e "  ${GREEN}✓${NC} Claude CLI is installed"
    else
        echo -e "  ${YELLOW}Warning: Claude CLI not found${NC}"
        echo "     -> Install from: https://docs.anthropic.com/en/docs/claude-code"
        all_good=false
    fi

    # Check TOKEN
    if [[ -z "$TOKEN" ]]; then
        echo -e "  ${YELLOW}Warning: TOKEN not available${NC}"
        echo "     -> Set TOKEN in your .env file or use --token flag"
        all_good=false
    else
        echo -e "  ${GREEN}✓${NC} TOKEN is set"
    fi

    # Check API availability
    echo "  -> Testing API connectivity ($API_URL)..."
    local http_code
    http_code=$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "$API_URL/v2/health/check" 2>/dev/null || echo "000")

    if [[ "$http_code" != "000" && "$http_code" -lt 500 ]]; then
        echo -e "  ${GREEN}✓${NC} Platform API is reachable"
    else
        echo -e "  ${YELLOW}Warning: Platform API is not reachable${NC}"
        if [[ "$API_URL" == *"localhost"* ]]; then
            echo "     -> Ensure platform-api is running: npm run start:platform"
        else
            echo "     -> Check your network connection and API_URL setting"
        fi
        all_good=false
    fi

    if [[ "$all_good" == "false" ]]; then
        echo ""
        echo -e "  ${YELLOW}Warning: Some prerequisites are missing${NC}"
        echo "     You can still use the templates, but API calls will fail"
    fi

    # Return status for later use
    if [[ "$all_good" == "true" ]]; then
        return 0
    else
        return 1
    fi
}

cleanup_old_files() {
    echo ""
    echo "> Step 3: Checking for old files..."

    local has_old_files=false
    local jsonata_count=0
    local guideline_count=0
    local review_count=0

    # Check for old JSONata templates
    if [[ -d "$DATA_DIR" ]]; then
        jsonata_count=$(find "$DATA_DIR" -maxdepth 1 -name "*.jsonata" 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$jsonata_count" -gt 0 ]]; then
            has_old_files=true
        fi
    fi

    # Check for old review files
    if [[ -d "$GUIDELINE_SETS_DIR" ]]; then
        review_count=$(find "$GUIDELINE_SETS_DIR" -name "*.review.md" 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$review_count" -gt 0 ]]; then
            has_old_files=true
        fi
    fi

    # Check for old guideline sets (each subdirectory is a guideline set)
    if [[ -d "$GUIDELINE_SETS_DIR" ]]; then
        guideline_count=$(find "$GUIDELINE_SETS_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$guideline_count" -gt 0 ]]; then
            has_old_files=true
        fi
    fi

    if [[ "$has_old_files" == "false" ]]; then
        echo -e "  ${GREEN}✓${NC} No old files to clean up"
        return
    fi

    echo "  -> Found old files:"
    if [[ "$jsonata_count" -gt 0 ]]; then
        echo "    - $jsonata_count JSONata template(s)"
    fi
    if [[ "$guideline_count" -gt 0 ]]; then
        echo "    - $guideline_count guideline set(s)"
    fi
    if [[ "$review_count" -gt 0 ]]; then
        echo "    - $review_count review file(s)"
    fi

    local should_cleanup=false

    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        echo "  -> Auto-cleanup disabled (non-interactive mode)"
        should_cleanup=false
    else
        echo ""
        read -rp "> Remove old files? (Y/N): " answer
        if [[ "$(echo "$answer" | tr '[:upper:]' '[:lower:]')" == "y" ]]; then
            should_cleanup=true
        fi
    fi

    if [[ "$should_cleanup" == "false" ]]; then
        echo -e "  ${YELLOW}Warning: Skipping cleanup - old files will be overwritten${NC}"
        return
    fi

    # Perform cleanup
    echo "  -> Cleaning up old files..."

    # Remove old JSONata templates
    if [[ "$jsonata_count" -gt 0 && -d "$DATA_DIR" ]]; then
        find "$DATA_DIR" -maxdepth 1 -name "*.jsonata" -delete 2>/dev/null || true
        echo -e "    ${GREEN}✓${NC} Removed $jsonata_count JSONata template(s)"
    fi

    # Remove old review files
    if [[ "$review_count" -gt 0 && -d "$GUIDELINE_SETS_DIR" ]]; then
        find "$GUIDELINE_SETS_DIR" -name "*.review.md" -delete 2>/dev/null || true
        echo -e "    ${GREEN}✓${NC} Removed $review_count review file(s)"
    fi

    # Remove old guideline sets
    if [[ "$guideline_count" -gt 0 && -d "$GUIDELINE_SETS_DIR" ]]; then
        rm -rf "${GUIDELINE_SETS_DIR:?}"/* 2>/dev/null || true
        echo -e "    ${GREEN}✓${NC} Removed $guideline_count guideline set(s)"
    fi

    echo -e "  ${GREEN}✓${NC} Cleanup complete"
}

fetch_templates() {
    echo ""
    echo "> Step 4: Fetching JSONata templates from API (direction: $DIRECTION)..."

    if [[ -z "$TOKEN" ]]; then
        echo -e "${RED}Error: TOKEN not set, cannot fetch templates${NC}"
        exit 1
    fi

    # Map cli direction to API direction
    local api_direction=""
    if [[ "$DIRECTION" == "simplified-to-x12-json" ]]; then
        api_direction="simplifiedToX12Json"
    elif [[ "$DIRECTION" == "x12-json-to-simplified" ]]; then
        api_direction="x12JsonToSimplified"
    fi

    if ! "$SCRIPT_DIR/getTemplates.sh" \
        -u "$API_URL" \
        -k "$TOKEN" \
        -o "$DATA_DIR" \
        ${api_direction:+-d "$api_direction"}; then
        echo -e "${RED}Error: Failed to fetch templates from API. Cannot proceed without templates.${NC}"
        exit 1
    fi
}

prompt_for_guideline_sets() {
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        return
    fi

    echo ""
    echo "> Download Guideline Sets"
    echo "> ========================"
    echo "> Direction: $DIRECTION"
    echo ""

    # First, ask for the 850 guideline set ID
    if [[ -z "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
        echo "> Enter the 850 (Purchase Order) guideline set ID."
        echo "> This is used to generate sample inbound 850 transactions."
        echo "> Example: 109909"
        echo ""
        read -rp "> 850 Guideline set ID: " input_850

        if [[ -z "$input_850" ]]; then
            echo -e "  ${YELLOW}Warning: No 850 guideline set ID provided${NC}"
            echo "  -> You will need to provide this later for testing transformations"
        else
            INBOUND_850_GUIDELINE_SET_ID="$input_850"
            echo -e "  ${GREEN}✓${NC} 850 guideline set ID: $INBOUND_850_GUIDELINE_SET_ID"
        fi
        echo ""
    fi

    # Then, ask for the outbound guideline set ID (skip for x12-json-to-simplified)
    if [[ "$DIRECTION" == "simplified-to-x12-json" && -z "$OUTBOUND_GUIDELINE_SET_ID" ]]; then
        echo "> Now enter the outbound guideline set ID."
        echo "> This is the outbound transaction type (855, 856, 810)"
        echo "> Example: 110503"
        echo ""
        read -rp "> Outbound guideline set ID: " input_outbound

        if [[ -z "$input_outbound" ]]; then
            echo -e "  ${YELLOW}Warning: No outbound guideline set ID provided${NC}"
        else
            OUTBOUND_GUIDELINE_SET_ID="$input_outbound"
            echo -e "  ${GREEN}✓${NC} Outbound guideline set ID: $OUTBOUND_GUIDELINE_SET_ID"
        fi
    fi
}

# Downloads a guideline set (JSON + PDF) by ID.
# Usage: download_guideline_set <id> <label> <fallback_prefix>
#   id:              guideline set ID
#   label:           human-readable label for log messages (e.g. "outbound", "850")
#   fallback_prefix: prefix used if name lookup fails (e.g. "outbound", "850")
# Outputs the resolved name_prefix to stdout (capture with $()).
download_guideline_set() {
    local id="$1"
    local label="$2"
    local fallback_prefix="$3"

    echo ""
    echo "> Downloading $label guideline set..."

    # Ensure guideline-sets directory exists
    mkdir -p "$GUIDELINE_SETS_DIR"

    if [[ -z "$TOKEN" ]]; then
        echo -e "  ${YELLOW}Warning: TOKEN not set, skipping $label guideline download${NC}"
        return
    fi

    # Get filesystem-friendly name from guideline set metadata
    echo "  -> Fetching guideline set metadata..."
    local name_prefix
    name_prefix=$("$SCRIPT_DIR/getGuidelines.sh" \
        -g "$id" \
        -u "$API_URL" \
        -k "$TOKEN" \
        --get-name 2>/dev/null) || name_prefix=""

    if [[ -z "$name_prefix" ]]; then
        echo -e "  ${YELLOW}Warning: Could not fetch guideline set name, using '${fallback_prefix}_$id' as prefix${NC}"
        name_prefix="${fallback_prefix}_$id"
    else
        echo -e "  ${GREEN}✓${NC} Guideline set name: $name_prefix"
    fi

    local guideline_dir="$GUIDELINE_SETS_DIR/$name_prefix"
    mkdir -p "$guideline_dir"

    # Download JSON
    echo "  -> Downloading guideline $id JSON..."
    local http_code

    http_code=$(curl -s -o "$guideline_dir/$id.json" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 10 \
        "$API_URL/v2/guideline-sets/$id/guidelines?includeOrderfulPaths=true" 2>/dev/null || echo "000")

    if [[ "$http_code" == "200" ]]; then
        if [[ -f "$guideline_dir/$id.json" ]] && jq -e '. | length' "$guideline_dir/$id.json" > /dev/null 2>&1; then
            local guideline_count
            guideline_count=$(jq '. | length' "$guideline_dir/$id.json" 2>/dev/null || echo "0")
            echo -e "    ${GREEN}✓${NC} JSON saved ($guideline_count guidelines)"
        else
            echo -e "    ${YELLOW}Warning: Invalid JSON response for guideline $id${NC}"
            rm -f "$guideline_dir/$id.json"
        fi
    elif [[ "$http_code" == "401" || "$http_code" == "403" ]]; then
        echo -e "  ${YELLOW}Warning: Authentication failed for guideline $id: Check TOKEN${NC}"
        rm -f "$guideline_dir/$id.json"
    elif [[ "$http_code" == "404" ]]; then
        echo -e "  ${YELLOW}Warning: Guideline set $id not found: Verify the guideline set ID${NC}"
        rm -f "$guideline_dir/$id.json"
    else
        echo -e "  ${YELLOW}Warning: Failed to download $label guideline $id JSON (HTTP $http_code)${NC}"
        rm -f "$guideline_dir/$id.json"
    fi

    # Download PDF
    echo "  -> Downloading guideline $id PDF..."
    http_code=$(curl -s -o "$guideline_dir/$id.pdf" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 15 \
        "$API_URL/v2/guideline-sets/$id/download" 2>/dev/null || echo "000")

    if [[ "$http_code" == "200" && -f "$guideline_dir/$id.pdf" ]]; then
        local pdf_size
        pdf_size=$(du -k "$guideline_dir/$id.pdf" | cut -f1)
        if [[ "$pdf_size" -gt 0 ]]; then
            echo -e "    ${GREEN}✓${NC} PDF saved (${pdf_size} KB)"
        else
            echo -e "    ${YELLOW}Warning: Downloaded PDF file is empty${NC}"
            rm -f "$guideline_dir/$id.pdf"
        fi
    else
        echo -e "  ${YELLOW}Warning: Failed to download $label guideline $id PDF (HTTP $http_code)${NC}"
        rm -f "$guideline_dir/$id.pdf"
    fi

    local label_capitalized
    label_capitalized="$(echo "$label" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')"
    echo -e "  ${GREEN}✓${NC} $label_capitalized guideline set downloaded to: $name_prefix/"

    # Return the resolved name prefix via a global variable
    # (bash functions can't return strings, and stdout is used for logging)
    _DOWNLOAD_NAME_PREFIX="$name_prefix"
}

generate_850_sample() {
    if [[ -z "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
        return
    fi

    echo ""
    echo "> Generating 850 sample transaction..."

    # Determine output path based on the name prefix from download_guideline_set
    local output_path="$GUIDELINE_SETS_DIR/${INBOUND_850_NAME_PREFIX:-850_$INBOUND_850_GUIDELINE_SET_ID}/850_sample.edi"

    if "$SCRIPT_DIR/generate850.sh" \
        -g "$INBOUND_850_GUIDELINE_SET_ID" \
        -u "$API_URL" \
        -k "$TOKEN" \
        -o "$output_path"; then
        echo -e "  ${GREEN}✓${NC} 850 sample generation complete"
    else
        echo -e "  ${RED}Error: Failed to generate 850 sample${NC}"
        exit 1
    fi
}

# Copies the matching JSONata template into a guideline set directory.
# The transaction type is extracted from the directory name prefix (e.g. "855" from "855_to_orgill_orgillinc_v1.0").
# Usage: copy_template_to_guideline_dir <name_prefix>
copy_template_to_guideline_dir() {
    local name_prefix="$1"
    if [[ -z "$name_prefix" ]]; then
        return
    fi

    # Extract transaction type from the name prefix (first segment before '_')
    local txn_type="${name_prefix%%_*}"
    local template_file="$DATA_DIR/${txn_type}.template.jsonata"
    local target_dir="$GUIDELINE_SETS_DIR/$name_prefix"

    if [[ ! -f "$template_file" ]]; then
        echo -e "  ${YELLOW}Warning: No template found for transaction type $txn_type ($template_file)${NC}"
        return
    fi

    if [[ ! -d "$target_dir" ]]; then
        echo -e "  ${YELLOW}Warning: Guideline set directory not found ($target_dir)${NC}"
        return
    fi

    cp "$template_file" "$target_dir/${txn_type}.jsonata"
    echo -e "  ${GREEN}✓${NC} Copied ${txn_type}.template.jsonata as ${txn_type}.jsonata to $name_prefix/"
}

display_usage_instructions() {
    echo ""
    echo "> Step 6: Usage Instructions"
    echo "> ========================="
    echo ""

    echo "Available templates in data/ (direction: $DIRECTION):"
    for f in "$DATA_DIR"/*.jsonata; do
        if [[ -f "$f" ]]; then
            echo "  - $(basename "$f")"
        fi
    done

    # Check if any guideline sets were downloaded
    if [[ -d "$GUIDELINE_SETS_DIR" ]]; then
        local guideline_dirs
        guideline_dirs=$(find "$GUIDELINE_SETS_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
        if [[ -n "$guideline_dirs" ]]; then
            echo ""
            echo "Downloaded guideline sets:"
            for dir in $guideline_dirs; do
                echo "  - $(basename "$dir")"
            done
        fi
    fi
}

prompt_to_continue() {
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        echo ""
        echo -e "> ${GREEN}Running in non-interactive mode - continuing automatically${NC}"
        return 0
    fi

    echo ""
    echo "> ========================================"
    echo "> Bootstrap Complete - Review Point"
    echo "> ========================================"
    echo ""

    # Show what was fetched
    echo "> All files have been fetched:"
    echo "  - JSONata templates fetched to data/ (direction: $DIRECTION)"

    if [[ -d "$GUIDELINE_SETS_DIR" ]]; then
        local guideline_count
        guideline_count=$(find "$GUIDELINE_SETS_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$guideline_count" -gt 0 ]]; then
            echo "  - Downloaded $guideline_count guideline set(s) with PDFs"
        fi
    fi

    echo "  - API connectivity verified"
    echo ""
    echo "> Take this opportunity to:"
    echo "  - Review guideline PDFs (data/guideline-sets/<id>/<id>.pdf)"
    echo "  - Check guideline JSON files (data/guideline-sets/<id>/<id>.json)"
    echo "  - Examine JSONata template files"
    echo ""

    read -rp "> Ready to proceed with JSONata writing workflow? (Y/N): " answer

    if [[ "$(echo "$answer" | tr '[:upper:]' '[:lower:]')" != "y" ]]; then
        echo ""
        echo "> Bootstrap completed. Files are ready for when you return."
        echo "> Run this script again when ready to continue."
        exit 0
    fi

    return 0
}

# ============================================
# Main Function
# ============================================

main() {
    echo "> JSONata Generator Bootstrap"
    echo "> ============================="
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        echo "> Mode: Non-interactive"
    fi
    echo ""

    # Step 1: Verify prerequisites (initial check - TOKEN may be missing)
    local prerequisites_ok=true
    verify_prerequisites || prerequisites_ok=false

    # Step 2: Ensure TOKEN is available (prompt if needed)
    ensure_token

    # Re-evaluate prerequisites if TOKEN was the only issue
    if [[ "$prerequisites_ok" == "false" && -n "$TOKEN" ]]; then
        echo ""
        echo "> Re-checking prerequisites..."
        prerequisites_ok=true
        verify_prerequisites || prerequisites_ok=false
    fi

    # Step 3: Cleanup old files
    cleanup_old_files

    # Step 4: Fetch templates from API
    fetch_templates

    if [[ "$prerequisites_ok" == "false" && "$NON_INTERACTIVE" == "true" ]]; then
        echo -e "${RED}Error: Prerequisites not met in non-interactive mode.${NC}"
        echo "Ensure TOKEN is set and API is running."
        exit 1
    fi

    if [[ "$prerequisites_ok" == "false" && "$NON_INTERACTIVE" == "false" ]]; then
        echo ""
        echo -e "> ${YELLOW}Warning: Prerequisites not met. Fix issues above before continuing.${NC}"
        exit 1
    fi

    # Step 5: Parse and download guideline sets
    # prompt_for_guideline_sets skips outbound prompt when direction=inbound
    if [[ -z "$OUTBOUND_GUIDELINE_SET_ID" && -z "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
        prompt_for_guideline_sets
    fi

    # Download 850 guideline set
    if [[ -n "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
        download_guideline_set "$INBOUND_850_GUIDELINE_SET_ID" "850" "850"
        INBOUND_850_NAME_PREFIX="$_DOWNLOAD_NAME_PREFIX"
    fi

    # Download outbound guideline set
    if [[ -n "$OUTBOUND_GUIDELINE_SET_ID" ]]; then
        download_guideline_set "$OUTBOUND_GUIDELINE_SET_ID" "outbound" "outbound"
        OUTBOUND_NAME_PREFIX="$_DOWNLOAD_NAME_PREFIX"
    fi

    # Validate upstream expression file if provided
    if [[ -n "$UPSTREAM_EXPRESSION_FILE" ]]; then
        if [[ ! "$UPSTREAM_EXPRESSION_FILE" = /* ]]; then
            UPSTREAM_EXPRESSION_FILE="$(pwd)/$UPSTREAM_EXPRESSION_FILE"
        fi
        if [[ -f "$UPSTREAM_EXPRESSION_FILE" ]]; then
            echo -e "  ${GREEN}✓${NC} Upstream expression file: $UPSTREAM_EXPRESSION_FILE"
        else
            echo -e "${RED}Error: Upstream expression file not found: $UPSTREAM_EXPRESSION_FILE${NC}"
            exit 1
        fi
    fi

    # Copy matching JSONata templates into guideline set folders
    copy_template_to_guideline_dir "$INBOUND_850_NAME_PREFIX"
    copy_template_to_guideline_dir "$OUTBOUND_NAME_PREFIX"

    # Generate 850 sample transaction
    if [[ -n "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
        generate_850_sample
    fi

    # For x12-json-to-simplified: download the simplified schema definition
    # This schema is the source of truth for allowed fields, types, and enum values
    if [[ "$DIRECTION" == "x12-json-to-simplified" && -n "$INBOUND_850_GUIDELINE_SET_ID" && -n "$INBOUND_850_NAME_PREFIX" ]]; then
        echo ""
        echo "> Downloading simplified schema definition..."
        # Derive transaction type from the name prefix (e.g., "850" from "850_from_orgill_orgillinc_v1.0")
        local txn_type="${INBOUND_850_NAME_PREFIX%%_*}"
        local schema_output="$GUIDELINE_SETS_DIR/$INBOUND_850_NAME_PREFIX/${txn_type}_simplified_schema.json"
        if ! "$SCRIPT_DIR/getSimplifiedSchema.sh" \
            -t "$txn_type" \
            -u "$API_URL" \
            -k "$TOKEN" \
            -o "$schema_output"; then
            echo -e "${RED}Error: Failed to download simplified schema. Cannot proceed without schema definition.${NC}"
            exit 1
        fi
        echo -e "  ${GREEN}✓${NC} Simplified schema saved to $INBOUND_850_NAME_PREFIX/${txn_type}_simplified_schema.json"
    fi

    # Step 6: Display usage
    display_usage_instructions

    echo -e "> ${GREEN}Bootstrap complete!${NC}"

    # Prompt to continue with workflow
    prompt_to_continue

    echo ""
    echo "> Launching Claude with JSONata writing workflow..."
    echo ""

    # Build the prompt with directory context
    local prompt="Use the jsonata-writer subagent to fix the jsonata, then use the jsonata-reviewer to review the output, then use the jsonata-optimizer to optimize it. Finally, use the /summarize-jsonata skill to create summary tables and a schema gaps CSV."

    prompt+=" The JSONata templates are in: $DATA_DIR/"
    if [[ -n "$OUTBOUND_NAME_PREFIX" ]]; then
        prompt+=" The outbound guideline set is in: $GUIDELINE_SETS_DIR/$OUTBOUND_NAME_PREFIX/"
    fi
    if [[ -n "$UPSTREAM_EXPRESSION_FILE" ]]; then
        prompt+=" The upstream expression file is: $UPSTREAM_EXPRESSION_FILE"
    fi

    exec claude "$prompt"
}

# Execute main
main
