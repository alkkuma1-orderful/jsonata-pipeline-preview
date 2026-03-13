#!/bin/bash
#
# Fetches JSONata transformation templates from the Platform API.
#
# Downloads templates for each transaction type and saves them as
# <transactionType>.template.jsonata files in the data/ directory.
#
# Usage:
#   ./getTemplates.sh
#
# Options:
#   --apiUrl, -u              API base URL (default: https://api.orderful.com)
#   --token, -k               Bearer token for authentication (default: from TOKEN env var)
#   --output-dir, -o          Output directory (default: ./data)
#   --transaction-types, -t   Comma-separated transaction types (default: 810,850,855,856)
#   --direction, -d           Template direction: simplifiedToX12Json or x12JsonToSimplified
#   --help, -h                Show usage information
#
# Environment variables:
#   TOKEN          Bearer token for authentication
#   API_URL        API base URL (overridden by --apiUrl)
#
# Examples:
#   # Fetch all default templates (simplifiedToX12Json direction)
#   ./getTemplates.sh
#
#   # Fetch specific transaction types
#   ./getTemplates.sh -t 855,856
#
#   # Fetch inbound (x12JsonToSimplified) templates
#   ./getTemplates.sh -d x12JsonToSimplified
#
#   # Fetch with explicit token
#   ./getTemplates.sh -k "your-token"
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Default values
TOKEN="${TOKEN:-}"
OUTPUT_DIR="$SCRIPT_DIR/data"
TRANSACTION_TYPES="810,850,855,856"
DIRECTION=""

# Print usage
print_usage() {
    cat << EOF

Usage:
  ./getTemplates.sh [options]

Options:
  --apiUrl, -u              API base URL (default: https://api.orderful.com)
  --token, -k               Bearer token for authentication (default: from TOKEN env var)
  --output-dir, -o          Output directory (default: ./data)
  --transaction-types, -t   Comma-separated transaction types (default: 810,850,855,856)
  --direction, -d           Template direction: simplifiedToX12Json or x12JsonToSimplified
  --help, -h                Show usage information

Examples:
  # Fetch all default templates (simplifiedToX12Json direction)
  ./getTemplates.sh

  # Fetch specific transaction types
  ./getTemplates.sh -t 855,856

  # Fetch inbound (x12JsonToSimplified) templates
  ./getTemplates.sh -d x12JsonToSimplified

  # Fetch with explicit token
  ./getTemplates.sh -k "your-token"
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --apiUrl|-u)
            API_URL="$2"
            shift 2
            ;;
        --token|-k)
            TOKEN="$2"
            shift 2
            ;;
        --output-dir|-o)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --transaction-types|-t)
            TRANSACTION_TYPES="$2"
            shift 2
            ;;
        --direction|-d)
            DIRECTION="$2"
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

# Ensure output directory exists
mkdir -p "$OUTPUT_DIR"

# Full list of valid transactionType enum values accepted by the API.
# When the user passes a short code (e.g. "855"), we match against this list
# to find the full enum value (e.g. "855_PURCHASE_ORDER_ACKNOWLEDGMENT").
TRANSACTION_TYPE_ENUMS="850_PURCHASE_ORDER 860_PURCHASE_ORDER_CHANGE_REQUEST_BUYER_INITIATED 855_PURCHASE_ORDER_ACKNOWLEDGMENT 865_PURCHASE_ORDER_CHANGE_ACKNOWLEDGMENT_REQUEST_SELLER_INITIATED 856_SHIP_NOTICE_MANIFEST 810_INVOICE 840_REQUEST_FOR_QUOTATION 843_RESPONSE_TO_REQUEST_FOR_QUOTATION 846_INVENTORY_INQUIRY_ADVICE 861_RECEIVING_ADVICE_ACCEPTANCE_CERTIFICATE 869_ORDER_STATUS_INQUIRY 870_ORDER_STATUS_REPORT 832_PRICE_SALES_CATALOG 845_PRICE_AUTHORIZATION_ACKNOWLEDGMENT_STATUS 879_PRICE_INFORMATION 875_GROCERY_PRODUCTS_PURCHASE_ORDER 876_GROCERY_PRODUCTS_PURCHASE_ORDER_CHANGE 880_GROCERY_PRODUCTS_INVOICE 894_DELIVERY_RETURN_BASE_RECORD 895_DELIVERY_RETURN_ACKNOWLEDGMENT_OR_ADJUSTMENT 877_MANUFACTURER_COUPON_FAMILY_CODE_STRUCTURE 881_MANUFACTURER_COUPON_REDEMPTION_DETAIL 887_COUPON_NOTIFICATION 885_RETAIL_ACCOUNT_CHARACTERISTICS 878_PRODUCT_AUTHORIZATION_DE_AUTHORIZATION 888_ITEM_MAINTENANCE 893_ITEM_INFORMATION_REQUEST 940_WAREHOUSE_SHIPPING_ORDER 943_WAREHOUSE_STOCK_TRANSFER_SHIPMENT_ADVICE 944_WAREHOUSE_STOCK_TRANSFER_RECEIPT_ADVICE 945_WAREHOUSE_SHIPPING_ADVICE 947_WAREHOUSE_INVENTORY_ADJUSTMENT_ADVICE 204_MOTOR_CARRIER_LOAD_TENDER 990_RESPONSE_TO_A_LOAD_TENDER 214_TRANSPORTATION_CARRIER_SHIPMENT_STATUS_MESSAGE 210_MOTOR_CARRIER_FREIGHT_DETAILS_AND_INVOICE 106_MOTOR_CARRIER_RATE_PROPOSAL 107_REQUEST_FOR_MOTOR_CARRIER_RATE_PROPOSAL 108_RESPONSE_TO_A_MOTOR_CARRIER_RATE_PROPOSAL 211_MOTOR_CARRIER_BILL_OF_LADING 212_MOTOR_CARRIER_DELIVERY_TRAILER_MANIFEST 213_MOTOR_CARRIER_SHIPMENT_STATUS_INQUIRY 215_MOTOR_CARRIER_PICKUP_MANIFEST 216_MOTOR_CARRIER_SHIPMENT_PICKUP_NOTIFICATION 217_MOTOR_CARRIER_LOADING_AND_ROUTE_GUIDE 240_MOTOR_CARRIER_PACKAGE_STATUS 104_AIR_SHIPMENT_INFORMATION 110_AIR_FREIGHT_DETAILS_AND_INVOICE 300_RESERVATION_BOOKING_REQUEST_OCEAN 301_CONFIRMATION_OCEAN 304_SHIPPING_INSTRUCTIONS 310_FREIGHT_RECEIPT_AND_INVOICE_OCEAN 312_ARRIVAL_NOTICE_OCEAN 315_STATUS_DETAILS_OCEAN 323_VESSEL_SCHEDULE_AND_ITINERARY_OCEAN 404_RAIL_CARRIER_SHIPMENT_INFORMATION 410_RAIL_CARRIER_FREIGHT_DETAILS_AND_INVOICE 417_RAIL_CARRIER_WAYBILL_INTERCHANGE 715_INTERMODAL_GROUP_LOADING_PLAN 322_TERMINAL_OPERATIONS_AND_INTERMODAL_RAMP_ACTIVITY 753_REQUEST_FOR_ROUTING_INSTRUCTIONS 754_ROUTING_INSTRUCTIONS 857_SHIPMENT_AND_BILLING_NOTICE 858_SHIPMENT_INFORMATION 859_FREIGHT_INVOICE 160_TRANSPORTATION_AUTOMATIC_EQUIPMENT_IDENTIFICATION 120_VEHICLE_SHIPPING_ORDER 121_VEHICLE_SERVICE 124_VEHICLE_DAMAGE 125_MULTILEVEL_RAILCAR_LOAD_DETAILS 126_VEHICLE_APPLICATION_ADVICE 127_VEHICLE_BAYING_ORDER 128_DEALER_INFORMATION 129_VEHICLE_CARRIER_RATE_UPDATE 811_CONSOLIDATED_SERVICE_INVOICE_STATEMENT 812_CREDIT_DEBIT_ADJUSTMENT 813_ELECTRONIC_FILING_OF_TAX_RETURN_DATA 818_COMMISSION_SALES_REPORT 819_JOINT_INTEREST_BILLING_AND_OPERATING_EXPENSE_STATEMENT 820_PAYMENT_ORDER_REMITTANCE_ADVICE 821_FINANCIAL_INFORMATION_REPORTING 822_ACCOUNT_ANALYSIS 823_LOCKBOX 824_APPLICATION_ADVICE 827_FINANCIAL_RETURN_NOTICE 828_DEBIT_AUTHORIZATION 829_PAYMENT_CANCELLATION_REQUEST 830_PLANNING_SCHEDULE_WITH_RELEASE_CAPABILITY 844_PRODUCT_TRANSFER_ACCOUNT_ADJUSTMENT 849_RESPONSE_TO_PRODUCT_TRANSFER_ACCOUNT_ADJUSTMENT 851_ASSET_SCHEDULE 852_PRODUCT_ACTIVITY_DATA 866_PRODUCTION_SEQUENCE 867_PRODUCT_TRANSFER_AND_RESALE_REPORT 871_COMPONENT_PARTS_CONTENT 847_MATERIAL_CLAIM 834_BENEFIT_ENROLLMENT_AND_MAINTENANCE 837_HEALTH_CARE_CLAIM 103_ABANDONED_PROPERTY_FILINGS 601_CUSTOMS_EXPORT_SHIPMENT_INFORMATION 309_CUSTOMS_MANIFEST 196_CONTRACTOR_COST_DATA_REPORTING 180_RETURN_MERCHANDISE_AUTHORIZATION_AND_NOTIFICATION 248_ACCOUNT_ASSIGNMENT_INQUIRY_AND_SERVICE_STATUS 250_PURCHASE_ORDER_SHIPMENT_MANAGEMENT_DOCUMENT 290_COOPERATIVE_ADVERTISING_AGREEMENTS 511_REQUISITION 517_MATERIAL_OBLIGATION_VALIDATION 521_INCOME_OR_ASSET_OFFSET 527_MATERIAL_DUE_IN_AND_RECEIPT 816_ORGANIZATIONAL_RELATIONSHIPS 831_APPLICATION_CONTROL_TOTALS 864_TEXT_MESSAGE 920_LOSS_OR_DAMAGE_CLAIM_GENERAL_COMMODITIES 980_FUNCTIONAL_GROUP_TOTALS 996_FILE_TRANSFER ORDERS_PURCHASE_ORDER"

# Resolve a short transaction type code (e.g. "855") to the full API enum value
# (e.g. "855_PURCHASE_ORDER_ACKNOWLEDGMENT"). If the input already matches a full
# enum value or contains an underscore, it is returned as-is.
get_transaction_type_enum() {
    local code="$1"

    # If it already contains an underscore, assume it's a full enum value
    if [[ "$code" == *_* ]]; then
        echo "$code"
        return
    fi

    # Match by numeric prefix
    for enum in $TRANSACTION_TYPE_ENUMS; do
        if [[ "$enum" == "${code}_"* ]]; then
            echo "$enum"
            return
        fi
    done

    # No match found — return as-is and let the API report the error
    echo "$code"
}

# Fetch template for a single transaction type
# Usage: fetch_template <transaction_type>
fetch_template() {
    local tx_type="$1"
    local tx_type_enum
    tx_type_enum=$(get_transaction_type_enum "$tx_type")
    local output_file="$OUTPUT_DIR/${tx_type}.template.jsonata"

    echo "  -> Fetching ${tx_type} template..."

    local temp_file
    temp_file=$(mktemp)
    trap 'rm -f $temp_file' RETURN

    local url="$API_URL/v2/transformations/templates?language=JSONATA&transactionType=${tx_type_enum}"
    if [[ -n "$DIRECTION" ]]; then
        url="${url}&direction=${DIRECTION}"
    fi

    local http_code
    http_code=$(curl -s -o "$temp_file" -w "%{http_code}" \
        -H "Authorization: Bearer $TOKEN" \
        --connect-timeout 10 \
        "$url" 2>/dev/null || echo "000")

    if [[ "$http_code" != "200" ]]; then
        if [[ "$http_code" == "401" || "$http_code" == "403" ]]; then
            echo -e "    ${RED}Error: Authentication failed for ${tx_type} template (HTTP $http_code). Check TOKEN${NC}"
        elif [[ "$http_code" == "404" ]]; then
            echo -e "    ${YELLOW}Warning: No template found for transaction type ${tx_type} (HTTP 404)${NC}"
        else
            echo -e "    ${RED}Error: Failed to fetch ${tx_type} template (HTTP $http_code)${NC}"
            if [[ -f "$temp_file" ]]; then
                echo "    Response:"
                jq '.' "$temp_file" 2>/dev/null || cat "$temp_file"
            fi
        fi
        return 1
    fi

    # Extract the expression from the first template in the response
    local expression
    expression=$(jq -r '.templates[0].expression // empty' "$temp_file")

    if [[ -z "$expression" ]]; then
        echo -e "    ${YELLOW}Warning: No template expression found for ${tx_type}${NC}"
        return 1
    fi

    # Write expression to file
    echo "$expression" > "$output_file"

    local file_size
    file_size=$(du -k "$output_file" | cut -f1)
    echo -e "    ${GREEN}✓${NC} Saved ${tx_type}.template.jsonata (${file_size} KB)"
    return 0
}

# Main function
main() {
    echo "> Fetching JSONata templates from API..."
    echo "> API URL: $API_URL"
    if [[ -n "$DIRECTION" ]]; then
        echo "> Direction: $DIRECTION"
    fi
    echo ""

    # Split transaction types by comma
    IFS=',' read -ra TYPES <<< "$TRANSACTION_TYPES"

    local success_count=0
    local fail_count=0

    for tx_type in "${TYPES[@]}"; do
        # Trim whitespace
        tx_type=$(echo "$tx_type" | tr -d ' ')

        if fetch_template "$tx_type"; then
            success_count=$((success_count + 1))
        else
            fail_count=$((fail_count + 1))
        fi
    done

    echo ""
    if [[ "$fail_count" -eq 0 ]]; then
        echo -e "  ${GREEN}✓${NC} All $success_count template(s) fetched successfully"
    elif [[ "$success_count" -gt 0 ]]; then
        echo -e "  ${YELLOW}Warning: $success_count template(s) fetched, $fail_count failed${NC}"
    else
        echo -e "  ${RED}Error: All $fail_count template(s) failed to fetch${NC}"
        exit 1
    fi
}

main
