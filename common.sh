#!/bin/bash
#
# Shared initialization for jsonataGenerator scripts.
#
# Provides:
#   SCRIPT_DIR   - absolute path to the jsonataGenerator directory
#   Colors       - RED, GREEN, YELLOW, NC
#   .env loading - loads from SCRIPT_DIR/.env or workspace root .env
#   API_URL      - defaults to https://api.orderful.com
#
# Usage (at the top of each script, after set -e):
#   source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
#

# Resolve the directory containing these scripts
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors for output (exported for use by scripts that source this file)
# shellcheck disable=SC2034
RED='\033[0;31m'
# shellcheck disable=SC2034
GREEN='\033[0;32m'
# shellcheck disable=SC2034
YELLOW='\033[1;33m'
# shellcheck disable=SC2034
NC='\033[0m' # No Color

# Load .env file if it exists (local .env takes precedence over workspace root)
if [[ -f "$SCRIPT_DIR/.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$SCRIPT_DIR/.env"
    set +a
elif [[ -f "$SCRIPT_DIR/../../../../.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$SCRIPT_DIR/../../../../.env"
    set +a
fi

# Default API URL
API_URL="${API_URL:-https://api.orderful.com}"
