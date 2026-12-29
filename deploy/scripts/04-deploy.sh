#!/usr/bin/env bash
# Step 4: Deploy services
# This script builds and starts all services

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Step 4: Deploying Services ==="

cd "$SCRIPT_DIR/.."

# Load environment
if [[ ! -f .env ]]; then
    log_error ".env file not found. Run 02-configure-env.sh first"
    exit 1
fi

set -a
source .env
set +a

# Validate required variables
if [[ -z "$DOMAIN" ]] || [[ -z "$LETS_ENCRYPT_EMAIL" ]]; then
    log_error "Required environment variables not set"
    exit 1
fi

# Build and start services
log_info "Building and starting services..."
docker compose up -d --build

# Wait for services to be healthy
log_info "Waiting for services to be healthy..."
sleep 30

# Check container status
log_info "Checking container status..."
docker compose ps

log_info "Deployment complete"
log_info "Next step: Run 05-verify.sh"
