#!/bin/bash
#
# Fetches a simplified schema definition from the Platform API.
#
# Downloads the JSON Schema definition for a simplified schema template
# (e.g., SIMPLIFIED_PO for 850 Purchase Orders) and saves it locally.
# This schema is the source of truth for allowed fields, types, and
# enum values when writing X12 JSON → Simplified transformations.
#
# Usage:
#   ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER
#
# Options:
#   --transactionType, -t   Transaction type to fetch schema for (e.g., 850_PURCHASE_ORDER)
#   --apiUrl, -u            API base URL (default: https://api.orderful.com)
#   --token, -k             Bearer token for authentication (default: from TOKEN env var)
#   --output, -o            Output file path (default: prints to stdout)
#   --help, -h              Show usage information
#
# Environment variables:
#   TOKEN          Bearer token for authentication
#   API_URL        API base URL (overridden by --apiUrl)
#
# Examples:
#   # Fetch simplified PO schema and save to file
#   ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER -o ./data/guideline-sets/850_from_partner/simplified_schema.json
#
#   # Fetch and print to stdout
#   ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER
#
#   # Fetch with explicit token
#   ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER -k "your-token"
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Default values
TOKEN="${TOKEN:-}"
TRANSACTION_TYPE=""
OUTPUT_FILE=""

# Print usage
print_usage() {
    cat << EOF

Usage:
  ./getSimplifiedSchema.sh [options]

Options:
  --transactionType, -t   Transaction type (e.g., 850_PURCHASE_ORDER, 855_PURCHASE_ORDER_ACKNOWLEDGMENT)
  --apiUrl, -u            API base URL (default: https://api.orderful.com)
  --token, -k             Bearer token for authentication (default: from TOKEN env var)
  --output, -o            Output file path (default: prints to stdout)
  --help, -h              Show usage information

Examples:
  # Fetch simplified PO schema and save to file
  ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER -o ./data/guideline-sets/850_from_partner/simplified_schema.json

  # Fetch and print to stdout
  ./getSimplifiedSchema.sh -t 850_PURCHASE_ORDER

  # Use short transaction type code
  ./getSimplifiedSchema.sh -t 850 -o ./output.json
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --transactionType|-t)
            TRANSACTION_TYPE="$2"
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

# Strip "Bearer " prefix if provided (avoid "Bearer Bearer <token>" in headers)
TOKEN="${TOKEN#Bearer }"

# Validate required arguments
if [[ -z "$TOKEN" ]]; then
    echo -e "${RED}Error: Bearer token is required. Set TOKEN env var or use --token (-k)${NC}"
    exit 1
fi

if [[ -z "$TRANSACTION_TYPE" ]]; then
    echo -e "${RED}Error: --transactionType (-t) is required${NC}"
    print_usage
    exit 1
fi

# Resolve short transaction type codes (e.g., "850" -> "850_PURCHASE_ORDER")
# Uses the /v2/transaction-types API to find the full name
if [[ "$TRANSACTION_TYPE" != *_* ]]; then
    echo "  -> Resolving transaction type code '$TRANSACTION_TYPE'..."
    resolve_file=$(mktemp)

    resolve_code=$(curl -s -o "$resolve_file" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 10 \
        "$API_URL/v2/transaction-types" 2>/dev/null || echo "000")

    if [[ "$resolve_code" == "200" ]]; then
        # Find the transaction type whose name starts with the short code followed by underscore
        resolved=$(jq -r --arg code "${TRANSACTION_TYPE}_" \
            '[.[] | select(.name | startswith($code))][0].name // empty' "$resolve_file")

        if [[ -n "$resolved" ]]; then
            echo -e "  ${GREEN}✓${NC} Resolved: $TRANSACTION_TYPE -> $resolved"
            TRANSACTION_TYPE="$resolved"
        else
            echo -e "${RED}Error: No transaction type found matching '${TRANSACTION_TYPE}_*'${NC}"
            rm -f "$resolve_file"
            exit 1
        fi
    else
        echo -e "${RED}Error: Failed to fetch transaction types for resolution (HTTP $resolve_code)${NC}"
        rm -f "$resolve_file"
        exit 1
    fi

    rm -f "$resolve_file"
fi

# Fetch simplified schema template from API
temp_file=$(mktemp)
trap 'rm -f $temp_file' EXIT

echo "  -> Fetching simplified schema for $TRANSACTION_TYPE..."

http_code=$(curl -s -o "$temp_file" -w "%{http_code}" \
    -H "Authorization: Bearer $TOKEN" \
    -H "X-ActingOrgId: 1" \
    --connect-timeout 10 \
    "$API_URL/v2/integration-schemas/templates?transactionType=${TRANSACTION_TYPE}" 2>/dev/null || echo "000")

if [[ "$http_code" == "401" || "$http_code" == "403" ]]; then
    echo -e "  ${RED}Error: Authentication failed (HTTP $http_code). Check TOKEN${NC}"
    exit 1
elif [[ "$http_code" == "404" ]]; then
    echo -e "  ${RED}Error: No simplified schema template found for $TRANSACTION_TYPE (HTTP 404)${NC}"
    exit 1
elif [[ "$http_code" != "200" ]]; then
    echo -e "  ${RED}Error: Failed to fetch simplified schema (HTTP $http_code)${NC}"
    if [[ -f "$temp_file" ]]; then
        jq '.' "$temp_file" 2>/dev/null || cat "$temp_file"
    fi
    exit 1
fi

# Extract the schema definition from the first template
template_count=$(jq '.templates | length' "$temp_file" 2>/dev/null || echo "0")

if [[ "$template_count" -eq 0 ]]; then
    echo -e "  ${RED}Error: No simplified schema templates found for $TRANSACTION_TYPE${NC}"
    exit 1
fi

# Extract template metadata for logging
template_id=$(jq -r '.templates[0].id // empty' "$temp_file")
template_name=$(jq -r '.templates[0].name // empty' "$temp_file")

if [[ -z "$template_id" ]]; then
    echo -e "  ${RED}Error: Could not extract template from response${NC}"
    exit 1
fi

echo -e "  ${GREEN}✓${NC} Found: $template_name ($template_id)"

# Extract the JSON Schema definition
definition=$(jq '.templates[0].definition' "$temp_file")

if [[ -z "$definition" || "$definition" == "null" ]]; then
    echo -e "  ${RED}Error: Template has no schema definition${NC}"
    exit 1
fi

# Output the schema
if [[ -n "$OUTPUT_FILE" ]]; then
    # Resolve relative path to absolute
    if [[ ! "$OUTPUT_FILE" = /* ]]; then
        OUTPUT_FILE="$(pwd)/$OUTPUT_FILE"
    fi

    # Ensure output directory exists
    mkdir -p "$(dirname "$OUTPUT_FILE")"

    echo "$definition" | jq '.' > "$OUTPUT_FILE"

    local_size=$(du -k "$OUTPUT_FILE" | cut -f1)
    echo -e "  ${GREEN}✓${NC} Saved simplified schema to $OUTPUT_FILE (${local_size} KB)"
else
    # Print to stdout
    echo "$definition" | jq '.'
fi
