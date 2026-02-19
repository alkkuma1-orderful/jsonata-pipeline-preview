# JSONata Testing Framework

A shell-based framework for iteratively testing, validating, and fixing JSONata transformation expressions against EDI partner guidelines. It validates transformations against both X12 schema requirements and partner-specific guideline rules, with detailed error reporting across multiple test scenarios.

## Prerequisites

| Tool | Required | Notes |
|------|----------|-------|
| `git` | Yes | Repository management |
| `bash` | Yes | macOS/Linux natively; Windows via WSL |
| `curl` | Yes | API calls to fetch guidelines and test transformations |
| `jq` | Yes | JSON parsing and manipulation |

You will also need:

- **API Token** - A bearer token for authenticating with the Orderful API
- **Organization ID** - Your Orderful organization ID (used as `x-actingOrgId` header)

## Quick Start

### 1. Clone the repository

```bash
git clone git@github.com:Orderful/jsonata-testing-framework.git
cd jsonata-testing-framework
```

### 2. Configure environment

Create a `.env` file in the project root:

```bash
TOKEN=your-bearer-token-here
ORG_ID=your-organization-id
```

Or export as environment variables:

```bash
export TOKEN="your-bearer-token-here"
export ORG_ID="your-organization-id"
```

### 3. Run the framework

```bash
./start.sh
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

### Windows (WSL)

Windows users must run the framework through [WSL (Windows Subsystem for Linux)](https://learn.microsoft.com/en-us/windows/wsl/install).

#### 1. Install WSL

Open PowerShell as Administrator and run:

```powershell
wsl --install
```

Restart your machine if prompted, then open the WSL terminal.

#### 2. Install prerequisites inside WSL

```bash
sudo apt-get update && sudo apt-get install bash curl jq git
```

#### 3. Install Claude Code on WSL

From the WSL terminal:

```
curl -fsSL https://claude.ai/install.sh | bash
```

#### 4. Clone and run

```bash
git clone git@github.com:Orderful/jsonata-testing-framework.git
cd jsonata-testing-framework
```

Create a `.env` file:

```bash
echo "TOKEN=your-bearer-token-here" > .env
echo "ORG_ID=your-organization-id" >> .env
```

Run the framework:

```bash
./start.sh
```

---

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `TOKEN` | Yes | - | Bearer token for Orderful API authentication |
| `ORG_ID` | Yes | - | Organization ID for API requests (`x-actingOrgId` header) |
| `API_URL` | No | `https://api.orderful.com` | API base URL |

Variables can be set via a `.env` file in the project root or exported in your shell. The `.env` file is git-ignored so it is safe for secrets.

---

## Usage

### CLI Options

```
./start.sh [options]

Options:
  --skip-update                    Skip git pull operations
  --git-only                       Run only git operations and exit
  --non-interactive                Run without interactive prompts
  --token <token>                  Bearer token for API authentication
  --org-id <id>                    Organization ID for API requests
  --850-guideline-set <id>         The 850 (Purchase Order) guideline set ID
  --outbound-guideline-set <id>    The outbound guideline set ID (855, 856, etc.)
  --help                           Show usage information
```

### Core Scripts

Once bootstrapped, you can run these scripts directly:

```bash
# Test a JSONata transformation against guideline rules
./testTransformation.sh \
  -g <OUTBOUND_GUIDELINE_SET_ID> \
  -i <INBOUND_850_GUIDELINE_SET_ID> \
  -e <PATH_TO_JSONATA_FILE>

# Fetch JSONata templates from the API
./getTemplates.sh --org-id <ORG_ID>
./getTemplates.sh --org-id <ORG_ID> -t 855,856   # Specific transaction types

# Fetch guideline rules from the API
./getGuidelines.sh -g <GUIDELINE_SET_ID>
./getGuidelines.sh -g <GUIDELINE_SET_ID> -f <FILTER>   # Filter by path name

# Generate sample 850 Purchase Orders
./generate850.sh -g <850_GUIDELINE_SET_ID>
```

---

## How It Works

The framework follows a two-stage pattern:

1. **Stage 1 - Git operations**: Updates the `jsonata-testing-framework` repository to ensure you have the latest code.
2. **Stage 2 - CLI bootstrap**: Fetches JSONata templates from the API into `data/`, downloads guideline set JSON and PDF files, and starts the interactive workflow.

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
├── cli.sh                   # Interactive CLI (template fetch, guideline download, setup)
├── common.sh                # Shared utilities (colors, env loading)
├── getTemplates.sh          # Fetch JSONata templates from API
├── testTransformation.sh    # Test JSONata against guideline rules
├── getGuidelines.sh         # Fetch guideline details from API
├── generate850.sh           # Generate sample 850 transactions
├── AGENT.md                 # Detailed workflow guide
└── data/                    # Downloaded at runtime (git-ignored)
    ├── *.template.jsonata   # JSONata templates (850, 855, 810, 856)
    └── guideline-sets/      # Guideline JSON, PDFs, and sample EDI files
```
