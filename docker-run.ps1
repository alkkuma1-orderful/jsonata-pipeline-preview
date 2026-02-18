#
# Helper script to run the JSONata Testing Framework via Docker (Windows PowerShell)
#
# This script handles git operations on the HOST machine (where you have SSH keys),
# then runs the framework inside Docker with the repos mounted as volumes.
#
# Usage:
#   .\docker-run.ps1                    # Interactive mode
#   .\docker-run.ps1 -SkipUpdate        # Skip git operations
#   .\docker-run.ps1 --help             # Show CLI help
#
# Environment:
#   $env:TOKEN     - Set your API token before running
#   $env:API_URL   - Optional, defaults to https://api.orderful.com
#
# Example:
#   $env:TOKEN = "your-token-here"
#   .\docker-run.ps1
#

param(
    [switch]$SkipUpdate
)

$ErrorActionPreference = "Stop"

# Configuration
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$EdiMappingsDir = Join-Path $env:USERPROFILE "Development\edi-jsonata-mappings"
$EdiMappingsRepo = "git@github.com:Orderful/edi-jsonata-mappings.git"

Set-Location $ScriptDir

# Check if Docker is installed
try {
    docker --version | Out-Null
} catch {
    Write-Host "Error: Docker is not installed or not in PATH" -ForegroundColor Red
    Write-Host "Please install Docker Desktop from https://www.docker.com/products/docker-desktop"
    exit 1
}

# Check if Docker is running
try {
    docker info 2>$null | Out-Null
} catch {
    Write-Host "Error: Docker is not running" -ForegroundColor Red
    Write-Host "Please start Docker Desktop and try again"
    exit 1
}

# Determine compose command
$ComposeCmd = $null
try {
    docker compose version 2>$null | Out-Null
    $ComposeCmd = "docker compose"
} catch {
    try {
        docker-compose --version 2>$null | Out-Null
        $ComposeCmd = "docker-compose"
    } catch {
        Write-Host "Error: Docker Compose is not available" -ForegroundColor Red
        exit 1
    }
}

Write-Host ""
Write-Host "> JSONata Testing Framework (Docker)" -ForegroundColor Cyan
Write-Host "> ===================================" -ForegroundColor Cyan
Write-Host ""

# ============================================
# Stage 1: Git Operations (on HOST machine)
# ============================================

if (-not $SkipUpdate) {
    Write-Host "> Stage 1: Updating repositories (on host)..." -ForegroundColor Cyan
    Write-Host ""

    # Update this repository
    Write-Host "> Updating jsonata-testing-framework..."
    if (Test-Path (Join-Path $ScriptDir ".git")) {
        $GitStatus = git -C $ScriptDir status --porcelain 2>$null
        if ($GitStatus) {
            Write-Host "  Warning: Uncommitted changes detected" -ForegroundColor Yellow
            Write-Host "  Skipping git pull to preserve local changes"
        } else {
            $Branch = git -C $ScriptDir rev-parse --abbrev-ref HEAD 2>$null
            Write-Host "  Current branch: $Branch"
            try {
                git -C $ScriptDir pull 2>$null | Out-Null
                Write-Host "  ✓ Repository updated" -ForegroundColor Green
            } catch {
                Write-Host "  Warning: git pull failed, continuing..." -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host "  Not a git repository, skipping" -ForegroundColor Yellow
    }

    Write-Host ""

    # Update/clone edi-jsonata-mappings on HOST
    Write-Host "> Syncing edi-jsonata-mappings..."
    $DevDir = Join-Path $env:USERPROFILE "Development"
    if (-not (Test-Path $DevDir)) {
        New-Item -ItemType Directory -Path $DevDir -Force | Out-Null
    }

    if (-not (Test-Path $EdiMappingsDir)) {
        Write-Host "  Cloning repository..."
        try {
            git clone $EdiMappingsRepo $EdiMappingsDir 2>$null
            Write-Host "  ✓ Repository cloned" -ForegroundColor Green
        } catch {
            Write-Host "  Warning: Failed to clone edi-jsonata-mappings" -ForegroundColor Yellow
            Write-Host "  You may need to set up SSH keys or clone manually"
            Write-Host "  The framework will continue without external templates"
        }
    } else {
        if (Test-Path (Join-Path $EdiMappingsDir ".git")) {
            $GitStatus = git -C $EdiMappingsDir status --porcelain 2>$null
            if ($GitStatus) {
                Write-Host "  Warning: Uncommitted changes in edi-jsonata-mappings" -ForegroundColor Yellow
                Write-Host "  Skipping update to preserve local changes"
            } else {
                try {
                    git -C $EdiMappingsDir pull 2>$null | Out-Null
                    Write-Host "  ✓ Repository updated" -ForegroundColor Green
                } catch {
                    Write-Host "  Warning: git pull failed, continuing..." -ForegroundColor Yellow
                }
            }
        }
    }

    Write-Host ""
    Write-Host "> Stage 1 complete: Repositories updated" -ForegroundColor Green
    Write-Host ""
} else {
    Write-Host "> Stage 1: Skipping git operations (-SkipUpdate)" -ForegroundColor Cyan
    Write-Host ""
}

# ============================================
# Stage 2: Run in Docker
# ============================================

Write-Host "> Stage 2: Running in Docker container..." -ForegroundColor Cyan
Write-Host ""

# Check for TOKEN
$TokenSet = -not [string]::IsNullOrEmpty($env:TOKEN)
$EnvFileExists = Test-Path ".env"

if (-not $TokenSet -and -not $EnvFileExists) {
    Write-Host "Warning: TOKEN environment variable is not set and no .env file found" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "To set your token, either:"
    Write-Host '  1. Set it: $env:TOKEN = "your-token-here"'
    Write-Host "  2. Create a .env file with: TOKEN=your-token-here"
    Write-Host ""
}

# Ensure Claude CLI config files exist on host (prevents Docker mount errors)
# Docker Compose mounts ~/.claude and ~/.claude.json into the container.
# If these don't exist, Docker will create them as directories, breaking things.
$ClaudeConfigDir = Join-Path $env:USERPROFILE ".claude"
$ClaudeGlobalConfig = Join-Path $env:USERPROFILE ".claude.json"

if (-not (Test-Path $ClaudeConfigDir)) {
    Write-Host "Note: Claude CLI config directory (~/.claude) not found" -ForegroundColor Yellow
    Write-Host "  Creating it so Docker volume mount works..."
    New-Item -ItemType Directory -Path $ClaudeConfigDir -Force | Out-Null
    Write-Host ""
}

if (-not (Test-Path $ClaudeGlobalConfig)) {
    Write-Host "Note: Claude CLI global config (~/.claude.json) not found" -ForegroundColor Yellow
    Write-Host "  Creating empty file so Docker volume mount works..."
    Set-Content -Path $ClaudeGlobalConfig -Value "{}"
    Write-Host "  On first run, Claude Code will prompt you to authenticate."
    Write-Host "  Your OAuth session will persist to ~/.claude.json for future runs."
    Write-Host ""
}

# Build image if it doesn't exist
$ImageExists = docker images --format "{{.Repository}}" | Select-String -Pattern "orderful/jsonata-testing-framework" -Quiet
if (-not $ImageExists) {
    Write-Host "> Building Docker image (first run)..." -ForegroundColor Cyan
    Invoke-Expression "$ComposeCmd build"
    Write-Host ""
}

# Filter out -SkipUpdate from args (already processed)
$DockerArgs = $args | Where-Object { $_ -ne "-SkipUpdate" -and $_ -ne "--skip-update" }

# Run the container - skip start.sh git operations, run cli.sh directly
if ($DockerArgs.Count -eq 0) {
    Invoke-Expression "$ComposeCmd run --rm jsonata-framework ./cli.sh"
} else {
    $ArgString = $DockerArgs -join " "
    Invoke-Expression "$ComposeCmd run --rm jsonata-framework $ArgString"
}
