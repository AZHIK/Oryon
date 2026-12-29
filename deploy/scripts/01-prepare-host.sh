#!/usr/bin/env bash
# Step 1: Prepare host for deployment
# This script installs Docker, configures firewall, and applies hardening

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Step 1: Preparing Host ==="

# Check if running as root
check_root

# Update system
log_info "Updating system packages..."
apt update && apt upgrade -y

# Install Docker
log_info "Installing Docker..."
if ! command_exists docker; then
    curl -fsSL https://get.docker.com | sh
    usermod -aG docker "$SUDO_USER" || true
else
    log_info "Docker already installed"
fi

# Install Docker Compose plugin
log_info "Installing Docker Compose plugin..."
apt install -y docker-compose-plugin

# Configure UFW firewall
log_info "Configuring UFW firewall..."
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH'
ufw allow 80/tcp comment 'HTTP'
ufw allow 443/tcp comment 'HTTPS'
ufw --force enable

# Install fail2ban
log_info "Installing fail2ban..."
apt install -y fail2ban
systemctl enable fail2ban
systemctl start fail2ban

# Apply kernel hardening
log_info "Applying kernel hardening..."
if [[ -f "$SCRIPT_DIR/../config/sysctl.conf" ]]; then
    cp "$SCRIPT_DIR/../config/sysctl.conf" /etc/sysctl.d/99-hardening.conf
    sysctl --system
else
    log_warn "sysctl.conf not found, skipping kernel hardening"
fi

# Configure Docker daemon
log_info "Configuring Docker daemon..."
mkdir -p /etc/docker
cat > /etc/docker/daemon.json <<EOF
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  },
  "live-restore": true,
  "no-new-privileges": true,
  "userland-proxy": false
}
EOF

systemctl restart docker

# Create Docker network
log_info "Creating Docker network..."
docker network create web 2>/dev/null || log_warn "Network 'web' already exists"

log_info "=== Host Preparation Complete ==="
log_info "Next step: Run 02-configure-env.sh"
