#!/bin/bash
#
# Generates a sample 850 (Purchase Order) transaction from a guideline set.
#
# Usage:
#   ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \
#     --guidelineSetId <id>
#
# Options:
#   --guidelineSetId, -g    ID of the 850 guideline set (required)
#   --apiUrl, -u            API base URL (default: https://api.orderful.com)
#   --token, -k             Bearer token for authentication (default: from TOKEN env var)
#   --output, -o            Output file path (optional, defaults to data/guideline-sets/850_<id>/850_sample.edi)
#
# Environment variables:
#   TOKEN          Bearer token for authentication
#   API_URL        API base URL (overridden by --apiUrl)
#
# Examples:
#   # Generate 850 sample for a guideline set
#   ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \
#     -g 109909
#
#   # Save to custom location
#   ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \
#     -g 109909 \
#     -o ./my-850-sample.edi
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

DATA_DIR="$SCRIPT_DIR/data"
GUIDELINE_SETS_DIR="$DATA_DIR/guideline-sets"

# Default values
GUIDELINE_SET_ID=""
TOKEN="${TOKEN:-}"
OUTPUT_FILE=""

# Print usage
print_usage() {
    cat << EOF

Usage:
  ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \\
    --guidelineSetId <id>

Options:
  --guidelineSetId, -g    ID of the 850 guideline set (required)
  --apiUrl, -u            API base URL (default: https://api.orderful.com)
  --token, -k             Bearer token for authentication (default: from TOKEN env var)
  --output, -o            Output file path (optional, defaults to data/guideline-sets/850_<id>/850_sample.edi)

Examples:
  # Generate 850 sample for a guideline set
  ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \\
    -g 109909

  # Save to custom location
  ./apps/platform-api/scripts/jsonataGenerator/generate850.sh \\
    -g 109909 \\
    -o ./my-850-sample.edi
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --guidelineSetId|-g)
            GUIDELINE_SET_ID="$2"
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

if [[ -z "$TOKEN" ]]; then
    echo -e "${RED}Error: Bearer token is required. Set TOKEN env var or use --token (-k)${NC}"
    exit 1
fi

# Set default output file if not specified
if [[ -z "$OUTPUT_FILE" ]]; then
    OUTPUT_FILE="$GUIDELINE_SETS_DIR/850_$GUIDELINE_SET_ID/850_sample.edi"
fi

# Ensure output directory exists
OUTPUT_DIR=$(dirname "$OUTPUT_FILE")
mkdir -p "$OUTPUT_DIR"

# Main function
main() {
    echo "> Generating 850 sample for guideline set: $GUIDELINE_SET_ID"
    echo "> API URL: $API_URL"

    # Create JSON payload
    local payload
    payload=$(jq -n \
        --argjson gsId "$GUIDELINE_SET_ID" \
        '{guidelineSetId: $gsId, format: "x12", useHandlebars: true}')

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
        "$API_URL/v2/transformations/generate" 2>/dev/null || echo "000")

    if [[ "$http_code" != "200" && "$http_code" != "201" ]]; then
        echo -e "${RED}> API Error: $http_code${NC}"
        if [[ -f "$temp_file" ]]; then
            echo "> Response:"
            jq '.' "$temp_file" 2>/dev/null || cat "$temp_file"
        fi
        exit 1
    fi

    # Extract EDI content from response
    local edi_content
    edi_content=$(jq -r '.edi // empty' "$temp_file")

    if [[ -z "$edi_content" || "$edi_content" == "null" ]]; then
        echo -e "${RED}Error: No EDI content in response${NC}"
        echo "> Response:"
        jq '.' "$temp_file" 2>/dev/null || cat "$temp_file"
        exit 1
    fi

    # Save EDI content to file
    echo "$edi_content" > "$OUTPUT_FILE"

    local file_size
    file_size=$(du -k "$OUTPUT_FILE" | cut -f1)
    echo -e "  ${GREEN}✓${NC} 850 sample saved to: $OUTPUT_FILE (${file_size} KB)"
}

main

echo ""
echo "> Done."
