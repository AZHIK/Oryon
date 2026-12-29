#!/usr/bin/env bash
# Step 3: Generate secrets
# This script generates passwords, keys, and API keys

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Step 3: Generating Secrets ==="

SECRETS_DIR="$SCRIPT_DIR/../secrets"

# Create secrets directory
mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"

# Generate database password
log_info "Generating database password..."
if [[ ! -f "$SECRETS_DIR/db_password.txt" ]]; then
    generate_password > "$SECRETS_DIR/db_password.txt"
    chmod 600 "$SECRETS_DIR/db_password.txt"
else
    log_warn "db_password.txt already exists"
fi

# Generate Redis password
log_info "Generating Redis password..."
if [[ ! -f "$SECRETS_DIR/redis_password.txt" ]]; then
    generate_password > "$SECRETS_DIR/redis_password.txt"
    chmod 600 "$SECRETS_DIR/redis_password.txt"
else
    log_warn "redis_password.txt already exists"
fi

# Generate JWT keypair
log_info "Generating JWT keypair..."
if [[ ! -f "$SECRETS_DIR/jwt_private.pem" ]]; then
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 \
        -out "$SECRETS_DIR/jwt_private.pem"
    chmod 600 "$SECRETS_DIR/jwt_private.pem"
    openssl pkey -in "$SECRETS_DIR/jwt_private.pem" -pubout \
        -out "$SECRETS_DIR/jwt_public.pem"
    chmod 644 "$SECRETS_DIR/jwt_public.pem"
else
    log_warn "JWT keypair already exists"
fi

# Create acme.json for Traefik
log_info "Creating acme.json..."
if [[ ! -f "$SECRETS_DIR/acme.json" ]]; then
    echo '{}' > "$SECRETS_DIR/acme.json"
    chmod 600 "$SECRETS_DIR/acme.json"
else
    log_warn "acme.json already exists"
fi

log_info "Secrets generated successfully"
log_info "Next step: Run 04-deploy.sh"
