#!/usr/bin/env bash
# Step 2: Configure environment variables
# This script prompts for configuration and creates .env file

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Step 2: Configuring Environment ==="

# Check if .env.example exists
if [[ ! -f "$SCRIPT_DIR/../.env.example" ]]; then
    log_error ".env.example not found"
    exit 1
fi

# Copy .env.example to .env
if [[ -f "$SCRIPT_DIR/../.env" ]]; then
    log_warn ".env already exists, backing up..."
    cp "$SCRIPT_DIR/../.env" "$SCRIPT_DIR/../.env.backup"
fi

cp "$SCRIPT_DIR/../.env.example" "$SCRIPT_DIR/../.env"

# Prompt for configuration
echo ""
log_info "Please provide the following configuration:"
echo ""

prompt_input "Domain name (e.g., example.com)" "" DOMAIN
validate_domain "$DOMAIN"

prompt_input "Auth subdomain (e.g., auth)" "auth" AUTH_SUBDOMAIN
prompt_input "Inventory subdomain (e.g., inventory)" "inventory" INVENTORY_SUBDOMAIN
prompt_input "POS subdomain (e.g., pos)" "pos" POS_SUBDOMAIN

prompt_input "Let's Encrypt email" "" LETS_ENCRYPT_EMAIL
validate_email "$LETS_ENCRYPT_EMAIL"

prompt_input "Admin allowlist CIDR (e.g., 1.2.3.4/32)" "0.0.0.0/0" ADMIN_ALLOWLIST_CIDR

prompt_input "PostgreSQL user" "postgres" POSTGRES_USER

# Update .env file
sed -i "s|^DOMAIN=.*|DOMAIN=$DOMAIN|" "$SCRIPT_DIR/../.env"
sed -i "s|^AUTH_SUBDOMAIN=.*|AUTH_SUBDOMAIN=$AUTH_SUBDOMAIN|" "$SCRIPT_DIR/../.env"
sed -i "s|^INVENTORY_SUBDOMAIN=.*|INVENTORY_SUBDOMAIN=$INVENTORY_SUBDOMAIN|" "$SCRIPT_DIR/../.env"
sed -i "s|^POS_SUBDOMAIN=.*|POS_SUBDOMAIN=$POS_SUBDOMAIN|" "$SCRIPT_DIR/../.env"
sed -i "s|^LETS_ENCRYPT_EMAIL=.*|LETS_ENCRYPT_EMAIL=$LETS_ENCRYPT_EMAIL|" "$SCRIPT_DIR/../.env"
sed -i "s|^ADMIN_ALLOWLIST_CIDR=.*|ADMIN_ALLOWLIST_CIDR=$ADMIN_ALLOWLIST_CIDR|" "$SCRIPT_DIR/../.env"
sed -i "s|^POSTGRES_USER=.*|POSTGRES_USER=$POSTGRES_USER|" "$SCRIPT_DIR/../.env"

log_info "Environment configured successfully"
log_info "Configuration saved to .env"
log_info "Next step: Run 03-generate-secrets.sh"
