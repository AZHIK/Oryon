#!/usr/bin/env bash
# Step 5: Verify deployment
# This script checks health endpoints and SSL certificates

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Step 5: Verifying Deployment ==="

cd "$SCRIPT_DIR/.."

# Load environment
if [[ ! -f .env ]]; then
    log_error ".env file not found"
    exit 1
fi

set -a
source .env
set +a

# Check container status
log_info "Checking container status..."
services=("traefik" "postgres" "redis" "identity" "inventory" "pos")
all_healthy=true

for service in "${services[@]}"; do
    if docker ps --format '{{.Names}}' | grep -q "^${service}$"; then
        log_info "✓ $service is running"
    else
        log_error "✗ $service is not running"
        all_healthy=false
    fi
done

# Check health endpoints
if [[ -n "$DOMAIN" ]]; then
    log_info "Checking health endpoints..."
    
    for subdomain in "$AUTH_SUBDOMAIN" "$INVENTORY_SUBDOMAIN" "$POS_SUBDOMAIN"; do
        host="${subdomain}.${DOMAIN}"
        if curl -f -s -o /dev/null "https://${host}/health"; then
            log_info "✓ $host is healthy"
        else
            log_warn "✗ $host health check failed (may still be starting)"
        fi
    done
fi

# Check SSL certificate
log_info "Checking SSL certificate..."
if [[ -n "$DOMAIN" ]]; then
    if openssl s_client -connect "${AUTH_SUBDOMAIN}.${DOMAIN}:443" \
        -servername "${AUTH_SUBDOMAIN}.${DOMAIN}" </dev/null 2>/dev/null | \
        openssl x509 -noout -checkend 0 >/dev/null; then
        log_info "✓ SSL certificate is valid"
    else
        log_warn "✗ SSL certificate check failed (may still be issuing)"
    fi
fi

if [[ "$all_healthy" == true ]]; then
    log_info "=== Verification Complete: SUCCESS ==="
    log_info "Your deployment is ready!"
else
    log_error "=== Verification Complete: FAILED ==="
    log_error "Some services are not healthy. Check logs with: docker compose logs"
    exit 1
fi
