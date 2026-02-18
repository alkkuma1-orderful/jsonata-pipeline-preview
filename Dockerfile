# JSONata Testing Framework
# Using Node.js base image for proper Claude CLI support
#
# Usage:
#   docker-compose run --rm jsonata-framework
#   docker-compose run --rm jsonata-framework ./cli.sh --help
#

FROM node:20-bookworm-slim

LABEL maintainer="Orderful Engineering"
LABEL description="JSONata transformation testing framework for EDI guidelines"

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Install required dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    curl \
    ca-certificates \
    git \
    jq \
    && rm -rf /var/lib/apt/lists/* \
    && apt-get clean

# Install Claude CLI globally
RUN npm install -g @anthropic-ai/claude-code

# Create non-root user for security
RUN useradd -m -s /bin/bash orderful

# Set working directory
WORKDIR /app

# Copy all scripts
COPY --chown=orderful:orderful *.sh ./
COPY --chown=orderful:orderful AGENT.md ./

# Create data directory (will be mounted as volume)
RUN mkdir -p /app/data/guideline-sets && chown -R orderful:orderful /app/data

# Create Claude CLI config directories so volume mounts work even if host files don't exist
RUN mkdir -p /home/orderful/.claude && \
    touch /home/orderful/.claude.json && \
    chown -R orderful:orderful /home/orderful/.claude /home/orderful/.claude.json

# Make scripts executable
RUN chmod +x *.sh

# Switch to non-root user
USER orderful

# Default command - run the interactive CLI
# Using CMD only (no ENTRYPOINT) allows easy command override with docker-compose run
CMD ["/bin/bash", "./start.sh"]
