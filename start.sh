#!/bin/bash
#
# JSONata Generator Start Script
#
# This two-stage script ensures code is always up-to-date:
#   Stage 1: Update git repo (this script - rarely changes)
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
#   --upstream-expression <path>  Path to an upstream JSONata expression file (passed to CLI)
#   --help                   Show CLI help
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# Standalone repo - workspace root is the script directory
WORKSPACE_ROOT="$SCRIPT_DIR"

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
    echo "> Stage 1: Updating repository..."
    echo ""

    # Update this repository (jsonata-testing-framework)
    echo "> Updating jsonata-testing-framework..."
    cd "$SCRIPT_DIR"

    if [[ -d ".git" ]]; then
        BRANCH=$(git rev-parse --abbrev-ref HEAD)
        echo "  Current branch: $BRANCH"

        # Fetch latest changes from remote
        if git fetch origin "$BRANCH" --quiet 2>/dev/null; then
            # Check if there are upstream changes
            LOCAL=$(git rev-parse HEAD)
            REMOTE=$(git rev-parse "origin/$BRANCH" 2>/dev/null)

            if [[ "$LOCAL" == "$REMOTE" ]]; then
                echo -e "  ${GREEN}✓ Already up to date${NC}"
            else
                # Attempt to merge remote changes
                if git merge "origin/$BRANCH" --no-edit --quiet 2>/dev/null; then
                    echo -e "  ${GREEN}✓ Updated to latest version${NC}"
                else
                    # Merge failed — abort and restore clean state
                    git merge --abort 2>/dev/null
                    echo ""
                    echo -e "  ${YELLOW}╔══════════════════════════════════════════════════════════╗${NC}"
                    echo -e "  ${YELLOW}║  Unable to auto-update — your copy may be out of date.  ║${NC}"
                    echo -e "  ${YELLOW}║  The tool will continue to work, but you may be missing ║${NC}"
                    echo -e "  ${YELLOW}║  the latest improvements. Contact the development team  ║${NC}"
                    echo -e "  ${YELLOW}║  if this message persists.                              ║${NC}"
                    echo -e "  ${YELLOW}╚══════════════════════════════════════════════════════════╝${NC}"
                    echo ""
                    read -r -p "  Press Enter to continue..."
                    echo ""
                fi
            fi
        else
            echo -e "  ${YELLOW}Could not check for updates (no network?). Continuing...${NC}"
        fi
    else
        echo -e "  ${YELLOW}Not a git repository, skipping${NC}"
    fi

    echo ""
    echo -e "> ${GREEN}Stage 1 complete: Repository updated${NC}"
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
