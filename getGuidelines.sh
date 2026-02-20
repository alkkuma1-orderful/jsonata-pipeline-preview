#!/bin/bash
#
# Fetches guideline details from a guideline set.
#
# Usage:
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     --guidelineSetId <id>
#
# Options:
#   --guidelineSetId, -g    ID of the guideline set to fetch (required)
#   --filter, -f            Filter by orderfulPath (optional, supports partial matching)
#   --apiUrl, -u            API base URL (default: https://api.orderful.com)
#   --token, -k             Bearer token for authentication (default: from TOKEN env var)
#   --output, -o            Output file path (optional, prints to console if not specified)
#   --pretty, -p            Pretty print output (default: true)
#   --download-pdf, -d      Download guideline PDF to specified path (optional)
#   --get-name              Get filesystem-friendly name from guideline set metadata
#
# Environment variables:
#   TOKEN          Bearer token for authentication
#   API_URL        API base URL (overridden by --apiUrl)
#
# Examples:
#   # Get all guidelines for a guideline set
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     -g 110503
#
#   # Filter by orderfulPath (e.g., find acknowledgmentTypeCode)
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     -g 110503 \
#     -f acknowledgmentTypeCode
#
#   # Save to file
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     -g 110503 \
#     -o guidelines.json
#
#   # Download guideline PDF
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     -g 110503 \
#     -d ./data/guideline-110503.pdf
#
#   # Get filesystem-friendly name for directory prefix
#   ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \
#     -g 110503 \
#     --get-name
#   # Output: 855_to_orgill_orgillinc_v1.0
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Default values
GUIDELINE_SET_ID=""
FILTER=""
TOKEN="${TOKEN:-}"
OUTPUT_FILE=""
PRETTY=true
DOWNLOAD_PDF=""
GET_NAME=false

# Print usage
print_usage() {
    cat << EOF

Usage:
  ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \\
    --guidelineSetId <id>

Options:
  --guidelineSetId, -g    ID of the guideline set to fetch (required)
  --filter, -f            Filter by orderfulPath (optional, supports partial matching)
  --apiUrl, -u            API base URL (default: https://api.orderful.com)
  --token, -k             Bearer token for authentication (default: from TOKEN env var)
  --output, -o            Output file path for JSON (optional, prints to console if not specified)
  --pretty, -p            Pretty print output (default: true)
  --download-pdf, -d      Download guideline PDF to specified path (optional)
  --get-name              Get filesystem-friendly name from guideline set metadata

Examples:
  # Get all guidelines
  ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \\
    -g 110503

  # Filter by orderfulPath
  ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \\
    -g 110503 \\
    -f acknowledgmentTypeCode

  # Download guideline PDF
  ./apps/platform-api/scripts/jsonataGenerator/getGuidelines.sh \\
    -g 110503 \\
    -d ./data/guideline-110503.pdf
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --guidelineSetId|-g)
            GUIDELINE_SET_ID="$2"
            shift 2
            ;;
        --filter|-f)
            FILTER="$2"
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
        --pretty|-p)
            PRETTY="$2"
            shift 2
            ;;
        --download-pdf|-d)
            DOWNLOAD_PDF="$2"
            shift 2
            ;;
        --get-name)
            GET_NAME=true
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

# Convert name to filesystem-friendly format
# Input:  "855 to Orgill (ORGILLINC) (v1.0) (6/13/2024)"
# Output: "855_to_orgill_orgillinc_v1.0"
convert_to_filesystem_name() {
    local name="$1"

    # Remove date patterns like (6/13/2024) or (12/31/2025)
    name=$(echo "$name" | sed -E 's/\([0-9]{1,2}\/[0-9]{1,2}\/[0-9]{4}\)//g')

    # Convert to lowercase
    name=$(echo "$name" | tr '[:upper:]' '[:lower:]')

    # Replace spaces with underscores
    name=$(echo "$name" | tr ' ' '_')

    # Remove parentheses but keep content
    name=$(echo "$name" | tr -d '()')

    # Replace multiple underscores with single underscore
    while [[ "$name" == *__* ]]; do
        name="${name//__/_}"
    done

    # Remove trailing underscores
    name="${name%%_}"

    # Remove leading underscores
    name="${name##_}"

    echo "$name"
}

# Get guideline set metadata and return filesystem-friendly name
get_guideline_set_name() {
    local temp_file
    temp_file=$(mktemp)
    trap 'rm -f $temp_file' RETURN

    local http_code
    http_code=$(curl -s -o "$temp_file" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 10 \
        "$API_URL/v2/guideline-sets/$GUIDELINE_SET_ID" 2>/dev/null || echo "000")

    if [[ "$http_code" != "200" ]]; then
        echo -e "${RED}> API Error: $http_code${NC}" >&2
        if [[ -f "$temp_file" ]]; then
            echo "> Response:" >&2
            cat "$temp_file" >&2
        fi
        return 1
    fi

    local name
    name=$(jq -r '.name // empty' "$temp_file")

    if [[ -z "$name" ]]; then
        echo -e "${RED}> Error: Could not extract name from guideline set metadata${NC}" >&2
        return 1
    fi

    # Convert to filesystem-friendly format
    local fs_name
    fs_name=$(convert_to_filesystem_name "$name")

    echo "$fs_name"
}

# Download PDF function
download_guideline_pdf() {
    echo "> Downloading guideline PDF for guideline set: $GUIDELINE_SET_ID"
    echo "> API URL: $API_URL"

    local http_code
    http_code=$(curl -s -o "$DOWNLOAD_PDF" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 15 \
        "$API_URL/v2/guideline-sets/$GUIDELINE_SET_ID/download" 2>/dev/null || echo "000")

    if [[ "$http_code" == "200" && -f "$DOWNLOAD_PDF" ]]; then
        local pdf_size
        pdf_size=$(du -k "$DOWNLOAD_PDF" | cut -f1)
        if [[ "$pdf_size" -gt 0 ]]; then
            echo "> PDF saved to: $DOWNLOAD_PDF"
            echo -e "  ${GREEN}✓${NC} ${pdf_size} KB"
        else
            echo -e "${RED}Error: Downloaded PDF file is empty${NC}"
            rm -f "$DOWNLOAD_PDF"
            exit 1
        fi
    else
        echo -e "${RED}Error: Failed to download PDF (HTTP $http_code)${NC}"
        rm -f "$DOWNLOAD_PDF"
        exit 1
    fi
}

# Main function
main() {
    # If get-name requested, fetch metadata and return filesystem-friendly name
    if [[ "$GET_NAME" == "true" ]]; then
        get_guideline_set_name
        return
    fi

    # If PDF download requested, do that and exit
    if [[ -n "$DOWNLOAD_PDF" ]]; then
        download_guideline_pdf
        return
    fi

    # Otherwise, fetch guidelines JSON
    echo "> Fetching guidelines for guideline set: $GUIDELINE_SET_ID"
    echo "> API URL: $API_URL"

    if [[ -n "$FILTER" ]]; then
        echo "> Filtering by orderfulPath containing: \"$FILTER\""
    fi

    # Fetch guidelines
    local temp_file
    temp_file=$(mktemp)
    trap 'rm -f $temp_file' EXIT

    # Build URL (always include orderful paths for X12-to-JSON path mapping)
    local guidelines_url="$API_URL/v2/guideline-sets/$GUIDELINE_SET_ID/guidelines?includeOrderfulPaths=true"

    local http_code
    http_code=$(curl -s -o "$temp_file" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 10 \
        "$guidelines_url" 2>/dev/null || echo "000")

    if [[ "$http_code" != "200" ]]; then
        echo -e "${RED}> API Error: $http_code${NC}"
        if [[ -f "$temp_file" ]]; then
            echo "> Response:"
            cat "$temp_file"
        fi
        exit 1
    fi

    local guidelines
    guidelines=$(cat "$temp_file")

    # Apply filter if provided
    local result
    if [[ -n "$FILTER" ]]; then
        result=$(echo "$guidelines" | jq --arg filter "$FILTER" '[.[] | select(((.orderfulPath // .path) // "") | contains($filter))]')
        local count
        count=$(echo "$result" | jq '. | length')
        echo "> Found $count matching guidelines"
    else
        result="$guidelines"
        local count
        count=$(echo "$result" | jq '. | length')
        echo "> Found $count total guidelines"
    fi

    # Format output
    local output
    if [[ "$PRETTY" == "true" ]]; then
        output=$(echo "$result" | jq '.')
    else
        output=$(echo "$result" | jq -c '.')
    fi

    if [[ -n "$OUTPUT_FILE" ]]; then
        echo "$output" > "$OUTPUT_FILE"
        echo "> Guidelines written to: $OUTPUT_FILE"
    else
        echo ""
        echo "> Guidelines:"
        echo "$output"
    fi
}

main

# Don't print "Done" when using --get-name (output should be clean for parsing)
if [[ "$GET_NAME" != "true" ]]; then
    echo ""
    echo "> Done."
fi
