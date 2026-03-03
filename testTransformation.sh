#!/bin/bash
#
# Tests a JSONata transformation against guideline validation.
#
# Usage:
#   ./apps/platform-api/scripts/jsonataGenerator/testTransformation.sh \
#     --guidelineSetId <id> \
#     --inbound850GuidelineSetId <id> \
#     --expressionFile <path-to-jsonata-file>
#
# Options:
#   --guidelineSetId, -g              ID of the guideline set to validate against (required)
#   --inbound850GuidelineSetId, -i    ID of the guideline set for generating inbound 850 (required)
#   --expressionFile, -e              Path to the JSONata expression file (required)
#   --upstreamExpressionFile, -a       Path to an upstream JSONata expression file (optional, e.g., 856 for 810 testing)
#   --apiUrl, -u                      API base URL (default: https://api.orderful.com)
#   --token, -k                       Bearer token for authentication (default: from TOKEN env var)
#   --output, -o                      Output file path (optional, prints to console if not specified)
#
# Environment variables:
#   TOKEN          Bearer token for authentication
#   API_URL        API base URL (overridden by --apiUrl)
#
# Example:
#   ./apps/platform-api/scripts/jsonataGenerator/testTransformation.sh \
#     -g 12345 \
#     -i 67890 \
#     -e ./apps/platform-api/scripts/jsonataGenerator/data/sample.jsonata
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Default values
GUIDELINE_SET_ID=""
INBOUND_850_GUIDELINE_SET_ID=""
EXPRESSION_FILE=""
UPSTREAM_EXPRESSION_FILE=""
TOKEN="${TOKEN:-}"
OUTPUT_FILE=""

# Print usage
print_usage() {
    cat << EOF

Usage:
  ./apps/platform-api/scripts/jsonataGenerator/testTransformation.sh \\
    --guidelineSetId <id> \\
    --inbound850GuidelineSetId <id> \\
    --expressionFile <path-to-jsonata-file>

Options:
  --guidelineSetId, -g              ID of the guideline set to validate against (required)
  --inbound850GuidelineSetId, -i    ID of the guideline set for generating inbound 850 (required)
  --expressionFile, -e              Path to the JSONata expression file (required)
  --upstreamExpressionFile, -a      Path to an upstream JSONata expression file (optional, e.g., 856 for 810 testing)
  --apiUrl, -u                      API base URL (default: https://api.orderful.com)
  --token, -k                       Bearer token for authentication (default: from TOKEN env var)
  --output, -o                      Output file path (optional, prints to console if not specified)

Example:
  ./testTransformation.sh \\
    -g 12345 \\
    -i 67890 \\
    -e ./data/guideline-sets/855_to_partner/855.jsonata
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --guidelineSetId|-g)
            GUIDELINE_SET_ID="$2"
            shift 2
            ;;
        --inbound850GuidelineSetId|-i)
            INBOUND_850_GUIDELINE_SET_ID="$2"
            shift 2
            ;;
        --expressionFile|-e)
            EXPRESSION_FILE="$2"
            shift 2
            ;;
        --upstreamExpressionFile|-a)
            UPSTREAM_EXPRESSION_FILE="$2"
            shift 2
            ;;
        --apiUrl|-u)
            API_URL="$2"
            shift 2
            ;;
        --token|-k)
            TOKEN="$2"
            shift 2
            ;;
        --output|-o)
            OUTPUT_FILE="$2"
            shift 2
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

# Validate required arguments
if [[ -z "$GUIDELINE_SET_ID" ]]; then
    echo -e "${RED}Error: --guidelineSetId (-g) is required${NC}"
    print_usage
    exit 1
fi

if [[ -z "$INBOUND_850_GUIDELINE_SET_ID" ]]; then
    echo -e "${RED}Error: --inbound850GuidelineSetId (-i) is required${NC}"
    print_usage
    exit 1
fi

if [[ -z "$EXPRESSION_FILE" ]]; then
    echo -e "${RED}Error: --expressionFile (-e) is required${NC}"
    print_usage
    exit 1
fi

if [[ -z "$TOKEN" ]]; then
    echo -e "${RED}Error: Bearer token is required. Set TOKEN env var or use --token (-k)${NC}"
    exit 1
fi

# Resolve expression file path
if [[ ! "$EXPRESSION_FILE" = /* ]]; then
    # Relative path - resolve from current directory
    EXPRESSION_FILE="$(pwd)/$EXPRESSION_FILE"
fi

if [[ ! -f "$EXPRESSION_FILE" ]]; then
    echo -e "${RED}Error: Expression file not found: $EXPRESSION_FILE${NC}"
    exit 1
fi

# Resolve upstream expression file path (optional)
if [[ -n "$UPSTREAM_EXPRESSION_FILE" ]]; then
    if [[ ! "$UPSTREAM_EXPRESSION_FILE" = /* ]]; then
        UPSTREAM_EXPRESSION_FILE="$(pwd)/$UPSTREAM_EXPRESSION_FILE"
    fi

    if [[ ! -f "$UPSTREAM_EXPRESSION_FILE" ]]; then
        echo -e "${RED}Error: Upstream expression file not found: $UPSTREAM_EXPRESSION_FILE${NC}"
        exit 1
    fi
fi

# Main function
main() {
    local expression
    expression=$(cat "$EXPRESSION_FILE")

    # Create JSON payload
    local payload
    if [[ -n "$UPSTREAM_EXPRESSION_FILE" ]]; then
        local upstream_expression
        upstream_expression=$(cat "$UPSTREAM_EXPRESSION_FILE")
        payload=$(jq -n \
            --arg expr "$expression" \
            --arg upstreamExpr "$upstream_expression" \
            --argjson gsId "$GUIDELINE_SET_ID" \
            --argjson i850Id "$INBOUND_850_GUIDELINE_SET_ID" \
            '{expression: $expr, guidelineSetId: $gsId, inbound850GuidelineSetId: $i850Id, upstreamExpressions: {"856_SHIP_NOTICE_MANIFEST": $upstreamExpr}}')
    else
        payload=$(jq -n \
            --arg expr "$expression" \
            --argjson gsId "$GUIDELINE_SET_ID" \
            --argjson i850Id "$INBOUND_850_GUIDELINE_SET_ID" \
            '{expression: $expr, guidelineSetId: $gsId, inbound850GuidelineSetId: $i850Id}')
    fi

    # Make API request
    local temp_file
    temp_file=$(mktemp)
    trap 'rm -f $temp_file' EXIT

    local http_code
    http_code=$(curl -s -o "$temp_file" -w "%{http_code}" \
        -X POST \
        -H "Content-Type: application/json" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 30 \
        -d "$payload" \
        "$API_URL/v2/transformations/test" 2>/dev/null || echo "000")

    if [[ "$http_code" != "200" && "$http_code" != "201" ]]; then
        jq '.' "$temp_file" 2>/dev/null || cat "$temp_file"
        exit 1
    fi

    if [[ -n "$OUTPUT_FILE" ]]; then
        jq '.' "$temp_file" > "$OUTPUT_FILE"
    else
        jq '.' "$temp_file"
    fi
}

main
