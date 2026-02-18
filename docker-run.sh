#!/bin/bash
#
# Helper script to run the JSONata Testing Framework via Docker
#
# This script handles git operations on the HOST machine (where you have SSH keys),
# then runs the framework inside Docker with the repos mounted as volumes.
#
# Usage:
#   ./docker-run.sh                    # Interactive mode
#   ./docker-run.sh --skip-update      # Skip git operations
#   ./docker-run.sh --help             # Show CLI help
#
# Environment:
#   TOKEN     - Set your API token before running
#   API_URL   - Optional, defaults to https://api.orderful.com
#
# Example:
#   export TOKEN="your-token-here"
#   ./docker-run.sh
#

set -e

# Shared initialization (colors, SCRIPT_DIR, .env loading, API_URL)
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
cd "$SCRIPT_DIR"

# Check for --skip-update flag
SKIP_UPDATE=false
DOCKER_ARGS=()
for arg in "$@"; do
    if [[ "$arg" == "--skip-update" ]]; then
        SKIP_UPDATE=true
    else
        DOCKER_ARGS+=("$arg")
    fi
done

# Check if Docker is installed
if ! command -v docker &> /dev/null; then
    echo -e "${RED}Error: Docker is not installed or not in PATH${NC}"
    echo "Please install Docker Desktop from https://www.docker.com/products/docker-desktop"
    exit 1
fi

# Check if docker-compose is available (v2 is built into docker)
if docker compose version &> /dev/null; then
    COMPOSE_CMD="docker compose"
elif command -v docker-compose &> /dev/null; then
    COMPOSE_CMD="docker-compose"
else
    echo -e "${RED}Error: Docker Compose is not available${NC}"
    echo "Please ensure Docker Desktop is installed and running"
    exit 1
fi

echo ""
echo "> JSONata Testing Framework (Docker)"
echo "> ==================================="
echo ""

# ============================================
# Stage 1: Git Operations (on HOST machine)
# ============================================
# Delegate to start.sh which handles all git operations (clone/update repos).
# --git-only makes it exit after Stage 1 without launching the CLI.

if [[ "$SKIP_UPDATE" == "false" ]]; then
    "$SCRIPT_DIR/start.sh" --git-only
else
    echo "> Stage 1: Skipping git operations (--skip-update)"
    echo ""
fi

# ============================================
# Stage 2: Run in Docker
# ============================================

echo "> Stage 2: Running in Docker container..."
echo ""

# Check for TOKEN
if [[ -z "${TOKEN:-}" ]] && [[ ! -f ".env" ]]; then
    echo -e "${YELLOW}Warning: TOKEN environment variable is not set and no .env file found${NC}"
    echo ""
    echo "To set your token, either:"
    echo "  1. Export it: export TOKEN=\"your-token-here\""
    echo "  2. Create a .env file with: TOKEN=your-token-here"
    echo ""
fi

# Ensure Claude CLI config files exist on host (prevents Docker mount errors)
CLAUDE_CONFIG_DIR="$HOME/.claude"
CLAUDE_GLOBAL_CONFIG="$HOME/.claude.json"

if [[ ! -d "$CLAUDE_CONFIG_DIR" ]]; then
    echo -e "${YELLOW}Note: Claude CLI config directory (~/.claude) not found${NC}"
    echo "  Creating it so Docker volume mount works..."
    mkdir -p "$CLAUDE_CONFIG_DIR"
    echo ""
fi

if [[ ! -f "$CLAUDE_GLOBAL_CONFIG" ]]; then
    echo -e "${YELLOW}Note: Claude CLI global config (~/.claude.json) not found${NC}"
    echo "  Creating empty file so Docker volume mount works..."
    echo "{}" > "$CLAUDE_GLOBAL_CONFIG"
    echo "  On first run, Claude Code will prompt you to authenticate."
    echo "  Your OAuth session will persist to ~/.claude.json for future runs."
    echo ""
fi

# Build image if it doesn't exist
if ! docker images --format "{{.Repository}}" | grep -q "orderful/jsonata-testing-framework"; then
    echo "> Building Docker image (first run)..."
    $COMPOSE_CMD build
    echo ""
fi

# Run the container with --skip-update (git already done on host)
if [[ ${#DOCKER_ARGS[@]} -eq 0 ]]; then
    # Interactive mode - run cli.sh directly (skip start.sh git operations)
    $COMPOSE_CMD run --rm jsonata-framework ./cli.sh
else
    # Pass arguments to container
    $COMPOSE_CMD run --rm jsonata-framework "${DOCKER_ARGS[@]}"
fi
