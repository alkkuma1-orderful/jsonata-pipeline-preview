# JSONata Testing Framework

A shell-based framework for iteratively testing, validating, and fixing JSONata transformation expressions against EDI partner guidelines. It validates transformations against both X12 schema requirements and partner-specific guideline rules, with detailed error reporting across multiple test scenarios.

## Prerequisites

| Tool | Required | Notes |
|------|----------|-------|
| `git` | Yes | Repository management and cloning |
| `bash` | Yes | macOS/Linux only (Docker provides this for Windows) |
| `curl` | Yes | API calls to fetch guidelines and test transformations |
| `jq` | Yes | JSON parsing and manipulation |
| `docker` | Windows only | Required for Windows; optional on macOS/Linux |

You will also need:

- **API Token** - A bearer token for authenticating with the Orderful API
- **SSH access** - To clone the `edi-jsonata-mappings` repository from GitHub

## Quick Start

### 1. Clone the repository

```bash
git clone git@github.com:Orderful/jsonata-testing-framework.git
cd jsonata-testing-framework
```

### 2. Configure your API token

Create a `.env` file in the project root:

```bash
TOKEN=your-bearer-token-here
```

Or export it as an environment variable:

```bash
export TOKEN="your-bearer-token-here"
```

### 3. Run the framework

**macOS / Linux:**

```bash
./start.sh
```

**Windows (PowerShell):**

```powershell
.\docker-run.ps1
```

The interactive CLI will guide you through selecting guideline sets and downloading the necessary data.

---

## Platform-Specific Setup

### macOS

Install the required tools using Homebrew:

```bash
brew install bash curl jq git
```

Run the framework:

```bash
./start.sh
```

On subsequent runs, use `--skip-update` to skip git pull operations:

```bash
./start.sh --skip-update
```

#### Running via Docker (optional)

If you prefer to run inside Docker:

```bash
./docker-run.sh
```

This performs git operations on the host (using your SSH keys), then launches the framework inside a Docker container.

### Linux

Install the required tools using your package manager:

```bash
# Ubuntu / Debian
sudo apt-get install bash curl jq git

# Fedora / RHEL
sudo dnf install bash curl jq git
```

Run the framework:

```bash
./start.sh
```

#### Running via Docker (optional)

Install Docker Engine following the [official instructions](https://docs.docker.com/engine/install/), then:

```bash
./docker-run.sh
```

### Windows

Windows users **must** use Docker, as the framework relies on bash shell scripts.

#### 1. Install Docker Desktop

Download and install [Docker Desktop for Windows](https://www.docker.com/products/docker-desktop). Make sure it is running before proceeding.

Verify the installation:

```powershell
docker --version
docker compose version
```

#### 2. Clone the repository

Using Git Bash or PowerShell:

```powershell
git clone git@github.com:Orderful/jsonata-testing-framework.git
cd jsonata-testing-framework
```

#### 3. Configure your token

```powershell
# Option A: Set as environment variable
$env:TOKEN = "your-bearer-token-here"

# Option B: Create a .env file
Set-Content -Path .env -Value "TOKEN=your-bearer-token-here"
```

#### 4. Run the framework

```powershell
.\docker-run.ps1
```

To skip git operations on subsequent runs:

```powershell
.\docker-run.ps1 -SkipUpdate
```

---

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `TOKEN` | Yes | - | Bearer token for Orderful API authentication |
| `API_URL` | No | `https://api.orderful.com` | API base URL |

Variables can be set via a `.env` file in the project root or exported in your shell. The `.env` file is git-ignored so it is safe for secrets.

---

## Usage

### Entry Points

| Script | Platform | Description |
|--------|----------|-------------|
| `./start.sh` | macOS / Linux | Recommended entry point. Updates repos, then launches the CLI |
| `./docker-run.sh` | macOS / Linux | Runs git on the host, then launches the CLI inside Docker |
| `.\docker-run.ps1` | Windows | PowerShell Docker launcher |

### CLI Options

```
./start.sh [options]

Options:
  --skip-update            Skip git pull operations
  --git-only               Run only git operations and exit
  --non-interactive        Run without interactive prompts
  --token <token>          Bearer token for API authentication
  --guideline-sets <ids>   Comma-separated guideline set IDs to download
  --help                   Show usage information
```

### Core Scripts

Once bootstrapped, you can run these scripts directly:

```bash
# Test a JSONata transformation against guideline rules
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e <PATH_TO_JSONATA_FILE>

# Fetch guideline rules from the API
./getGuidelines.sh -g <GUIDELINE_SET_ID>
./getGuidelines.sh -g <GUIDELINE_SET_ID> -f <FILTER>   # Filter by path name

# Generate sample 850 Purchase Orders
./generate850.sh -g <850_GUIDELINE_SET_ID>
```

### Docker Compose (direct usage)

```bash
# Interactive mode
docker compose run --rm jsonata-framework

# Run a specific command
docker compose run --rm jsonata-framework ./cli.sh --help

# Test a transformation
docker compose run --rm jsonata-framework ./testTransformation.sh \
  -g 110503 -i 109909 -e ./data/guideline-sets/855_to_orgill/855.jsonata

# Rebuild the image
docker compose build
```

---

## How It Works

The framework follows a two-stage pattern:

1. **Stage 1 - Git operations**: Clones or updates the `jsonata-testing-framework` and `edi-jsonata-mappings` repositories to ensure you have the latest code and templates.
2. **Stage 2 - CLI bootstrap**: Copies JSONata templates into `data/`, downloads guideline set JSON and PDF files from the API, and starts the interactive workflow.

The testing workflow is iterative:

1. **Bootstrap** - Fetch templates and guideline sets via the CLI
2. **Test** - Run `./testTransformation.sh` to validate your JSONata expression
3. **Analyze** - Review the JSON results for schema and guideline validation errors
4. **Fix** - Edit the JSONata file based on the error details
5. **Repeat** - Re-test until `validationErrors: 0`

See [AGENT.md](AGENT.md) for the complete workflow guide with detailed examples and debugging instructions.

---

## Project Structure

```
jsonata-testing-framework/
├── start.sh                 # Bootstrap entry point (git + CLI launcher)
├── cli.sh                   # Interactive CLI (guideline download, setup)
├── common.sh                # Shared utilities (colors, env loading)
├── testTransformation.sh    # Test JSONata against guideline rules
├── getGuidelines.sh         # Fetch guideline details from API
├── generate850.sh           # Generate sample 850 transactions
├── docker-run.sh            # Docker launcher (macOS/Linux)
├── docker-run.ps1           # Docker launcher (Windows PowerShell)
├── docker-compose.yml       # Docker Compose configuration
├── Dockerfile               # Container image definition
├── AGENT.md                 # Detailed workflow guide
└── data/                    # Downloaded at runtime (git-ignored)
    ├── *.template.jsonata   # JSONata templates (850, 855, 810, 856)
    └── guideline-sets/      # Guideline JSON, PDFs, and sample EDI files
```
