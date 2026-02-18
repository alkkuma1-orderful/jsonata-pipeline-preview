#!/bin/bash
#
# JSONata Generator Start Script
#
# This two-stage script ensures code is always up-to-date:
#   Stage 1: Update git repos (this script - rarely changes)
#   Stage 2: Run the shell CLI (fresh code after pull)
#
# No npm install or TypeScript compilation required - pure shell scripts.
#
# Usage:
#   ./start.sh [options]
#
# Options:
#   --skip-update            Skip git operations (shell script only)
#   --git-only               Run only Stage 1 (git operations) and exit
#   --non-interactive        Run without prompts (passed to CLI)
#   --token <token>           Bearer token for API auth (passed to CLI)
#   --guideline-sets <ids>   Comma-separated guideline set IDs (passed to CLI)
#   --help                   Show CLI help
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# Standalone repo - workspace root is the script directory
WORKSPACE_ROOT="$SCRIPT_DIR"
EDI_MAPPINGS_DIR="$HOME/Development/edi-jsonata-mappings"
EDI_MAPPINGS_REPO="git@github.com:Orderful/edi-jsonata-mappings.git"

# Check for flags handled by this script
SKIP_UPDATE=false
GIT_ONLY=false
for arg in "$@"; do
    if [[ "$arg" == "--skip-update" ]]; then
        SKIP_UPDATE=true
    elif [[ "$arg" == "--git-only" ]]; then
        GIT_ONLY=true
    fi
done

echo ""
echo "> JSONata Generator Bootstrap (Shell Launcher)"
echo "> ============================================="
echo ""

# ============================================
# Stage 1: Git Operations
# ============================================

if [[ "$SKIP_UPDATE" == "false" ]]; then
    echo "> Stage 1: Updating repositories..."
    echo ""

    # Update this repository (jsonata-testing-framework)
    echo "> Updating jsonata-testing-framework..."
    cd "$SCRIPT_DIR"

    if [[ -d ".git" ]]; then
        # Check for uncommitted changes
        if [[ -n "$(git status --porcelain)" ]]; then
            echo -e "  ${YELLOW}Warning: Uncommitted changes detected${NC}"
            echo "  Skipping git pull to preserve local changes"
        else
            BRANCH=$(git rev-parse --abbrev-ref HEAD)
            echo "  Current branch: $BRANCH"
            if git pull; then
                echo -e "  ${GREEN}✓ Workspace updated${NC}"
            else
                echo -e "  ${YELLOW}Warning: git pull failed, continuing...${NC}"
            fi
        fi
    else
        echo -e "  ${YELLOW}Not a git repository, skipping${NC}"
    fi

    echo ""

    # Update/clone edi-jsonata-mappings
    echo "> Syncing edi-jsonata-mappings..."

    # Ensure ~/Development exists
    mkdir -p "$HOME/Development"

    if [[ ! -d "$EDI_MAPPINGS_DIR" ]]; then
        echo "  Cloning repository..."
        if git clone "$EDI_MAPPINGS_REPO" "$EDI_MAPPINGS_DIR"; then
            echo -e "  ${GREEN}✓ Repository cloned${NC}"
        else
            echo -e "  ${RED}Failed to clone edi-jsonata-mappings${NC}"
            exit 1
        fi
    else
        cd "$EDI_MAPPINGS_DIR"
        if [[ -d ".git" ]]; then
            if [[ -n "$(git status --porcelain)" ]]; then
                echo -e "  ${YELLOW}Warning: Uncommitted changes in edi-jsonata-mappings${NC}"
                echo "  Skipping update to preserve local changes"
            else
                if git pull; then
                    echo -e "  ${GREEN}✓ Repository updated${NC}"
                else
                    echo -e "  ${YELLOW}Warning: git pull failed, continuing...${NC}"
                fi
            fi
        else
            echo -e "  ${RED}Directory exists but is not a git repo${NC}"
            exit 1
        fi
    fi

    echo ""
    echo -e "> ${GREEN}Stage 1 complete: Repositories updated${NC}"
    echo ""
else
    echo "> Stage 1: Skipping git operations (--skip-update)"
    echo ""
fi

# If --git-only was passed, exit after Stage 1 (used by docker-run.sh)
if [[ "$GIT_ONLY" == "true" ]]; then
    exit 0
fi

# ============================================
# Stage 2: Run Shell CLI (fresh code)
# ============================================

echo "> Stage 2: Running CLI with fresh code..."
echo ""

cd "$WORKSPACE_ROOT"

# Filter out flags handled by this script (not passed to CLI)
CLI_ARGS=()
for arg in "$@"; do
    if [[ "$arg" != "--skip-update" && "$arg" != "--git-only" ]]; then
        CLI_ARGS+=("$arg")
    fi
done

# Run the shell CLI, passing through filtered arguments
exec "$SCRIPT_DIR/cli.sh" "${CLI_ARGS[@]}"
