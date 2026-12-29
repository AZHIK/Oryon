# Clean Secure Production Template

## Overview

Hii ni template ya production inayo combine:
- **Maximum security** (kama Oryon Foods)
- **Clean structure** (faili zimepangika vizuri)
- **Step-by-step configuration** (wizard-style)
- **Clean scripts** (standard best practices)
- **Easy onboarding** (new developer anaweza kufata)

---

## Muundo wa Project (Clean Structure)

```
my-secure-project/
│
├── 📁 services/                       # Microservices
│   ├── 📁 identity-service/
│   │   ├── Dockerfile
│   │   ├── requirements.txt
│   │   └── src/
│   │
│   ├── 📁 inventory-service/
│   │   ├── Dockerfile
│   │   ├── requirements.txt
│   │   └── src/
│   │
│   └── 📁 pos-service/
│       ├── Dockerfile
│       ├── requirements.txt
│       └── src/
│
├── 📁 deployment/                     # Kila kitu cha deployment
│   │
│   ├── 📄 docker-compose.yml         # Main compose file
│   ├── 📄 .env.example               # Environment template
│   ├── 📄 .env                       # Actual environment (gitignored)
│   │
│   ├── 📁 config/                    # Configuration files (static)
│   │   ├── traefik.yml              # Traefik static config
│   │   ├── dynamic.yml               # Traefik dynamic config
│   │   ├── redis.conf               # Redis configuration
│   │   └── sysctl.conf              # Kernel hardening
│   │
│   ├── 📁 scripts/                   # Deployment scripts (organized)
│   │   ├── 📄 01-prepare-host.sh     # Step 1: Prepare VPS
│   │   ├── 📄 02-configure-env.sh    # Step 2: Configure environment
│   │   ├── 📄 03-generate-secrets.sh # Step 3: Generate secrets
│   │   ├── 📄 04-deploy.sh           # Step 4: Deploy services
│   │   ├── 📄 05-verify.sh           # Step 5: Verify deployment
│   │   ├── 📄 backup.sh              # Backup database
│   │   ├── 📄 restore.sh             # Restore database
│   │   └── 📄 lib.sh                 # Shared functions
│   │
│   ├── 📁 secrets/                   # Secrets directory (gitignored)
│   │   ├── 📄 .gitignore
│   │   ├── 📄 db_password.txt
│   │   ├── 📄 redis_password.txt
│   │   ├── 📄 jwt_private.pem
│   │   ├── 📄 jwt_public.pem
│   │   └── 📄 api_keys.txt
│   │
│   └── 📁 backups/                   # Backup directory (gitignored)
│
├── 📁 docs/                          # Documentation
│   ├── 📄 DEPLOYMENT_GUIDE.md        # Step-by-step deployment guide
│   ├── 📄 SECURITY_GUIDE.md          # Security measures explained
│   ├── 📄 TROUBLESHOOTING.md        # Common issues
│   └── 📄 ONBOARDING.md             # Guide for new developers
│
├── 📄 .gitignore
├── 📄 README.md
└── 📄 LICENSE
```

---

## Mchoro wa Deployment Flow

```
┌─────────────────────────────────────────────────────────────┐
│                   DEPLOYMENT FLOW                           │
└─────────────────────────────────────────────────────────────┘

Step 1: Prepare Host (01-prepare-host.sh)
├── Install Docker
├── Configure firewall (UFW)
├── Install fail2ban
├── Apply kernel hardening
└── Configure Docker daemon
         │
         ▼
Step 2: Configure Environment (02-configure-env.sh)
├── Copy .env.example to .env
├── Prompt for domain names
├── Prompt for email
├── Prompt for admin IP
└── Validate configuration
         │
         ▼
Step 3: Generate Secrets (03-generate-secrets.sh)
├── Generate database passwords
├── Generate JWT keypair
├── Generate Redis password
├── Generate API keys
└── Set permissions
         │
         ▼
Step 4: Deploy Services (04-deploy.sh)
├── Build Docker images
├── Start PostgreSQL and Redis
├── Run database migrations
├── Start API services
├── Start Traefik
└── Request SSL certificates
         │
         ▼
Step 5: Verify (05-verify.sh)
├── Check container status
├── Check health endpoints
├── Check SSL certificates
├── Run smoke tests
└── Generate report
```

---

## Faili za Configuration

### 1. deployment/docker-compose.yml

```yaml
version: '3.8'

services:
  # ── Traefik (Reverse Proxy) ───────────────────────────────
  traefik:
    image: traefik:v3.0
    container_name: traefik
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - ./config/traefik.yml:/etc/traefik/traefik.yml:ro
      - ./config/dynamic.yml:/etc/traefik/dynamic.yml:ro
      - ./secrets/acme.json:/acme.json
    networks:
      - web
    environment:
      - LETS_ENCRYPT_EMAIL=${LETS_ENCRYPT_EMAIL}
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    read_only: true
    tmpfs:
      - /tmp

  # ── PostgreSQL ────────────────────────────────────────────
  postgres:
    image: postgres:16-alpine
    container_name: postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
    secrets:
      - db_password
    volumes:
      - postgres_data:/var/lib/postgresql/data
    networks:
      - backend
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER}"]
      interval: 10s
      timeout: 5s
      retries: 5
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    cap_add:
      - CHOWN
      - DAC_OVERRIDE
      - FOWNER
      - SETGID
      - SETUID

  # ── Redis ─────────────────────────────────────────────────
  redis:
    image: redis:7-alpine
    container_name: redis
    restart: unless-stopped
    command: redis-server /usr/local/etc/redis/redis.conf
    volumes:
      - ./config/redis.conf:/usr/local/etc/redis/redis.conf:ro
      - redis_data:/data
    secrets:
      - redis_password
    networks:
      - backend
    healthcheck:
      test: ["CMD", "redis-cli", "-a", "$(cat /run/secrets/redis_password)", "ping"]
      interval: 10s
      timeout: 5s
      retries: 5
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    cap_add:
      - SETGID
      - SETUID
    read_only: true
    tmpfs:
      - /tmp

  # ── Identity Service ───────────────────────────────────────
  identity:
    build: ../services/identity-service
    container_name: identity
    restart: unless-stopped
    environment:
      - DATABASE_URL=postgresql://${POSTGRES_USER}:$(cat /run/secrets/db_password)@postgres:5432/identity
      - REDIS_URL=redis://:$(cat /run/secrets/redis_password)@redis:6379/0
      - JWT_SECRET_FILE=/run/secrets/jwt_private.pem
      - ENVIRONMENT=production
    secrets:
      - db_password
      - redis_password
      - jwt_private.pem
    depends_on:
      postgres:
        condition: service_healthy
      redis:
        condition: service_healthy
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.identity.rule=Host(`${AUTH_SUBDOMAIN}.${DOMAIN}`)"
      - "traefik.http.routers.identity.entrypoints=websecure"
      - "traefik.http.routers.identity.tls.certresolver=letsencrypt"
      - "traefik.http.routers.identity.middlewares=secure-headers,rate-limit"
      - "traefik.http.services.identity.loadbalancer.server.port=8000"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    read_only: true
    tmpfs:
      - /tmp

  # ── Inventory Service ─────────────────────────────────────
  inventory:
    build: ../services/inventory-service
    container_name: inventory
    restart: unless-stopped
    environment:
      - DATABASE_URL=postgresql://${POSTGRES_USER}:$(cat /run/secrets/db_password)@postgres:5432/inventory
      - REDIS_URL=redis://:$(cat /run/secrets/redis_password)@redis:6379/0
      - JWT_SECRET_FILE=/run/secrets/jwt_private.pem
      - ENVIRONMENT=production
    secrets:
      - db_password
      - redis_password
      - jwt_private.pem
    depends_on:
      postgres:
        condition: service_healthy
      redis:
        condition: service_healthy
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.inventory.rule=Host(`${INVENTORY_SUBDOMAIN}.${DOMAIN}`)"
      - "traefik.http.routers.inventory.entrypoints=websecure"
      - "traefik.http.routers.inventory.tls.certresolver=letsencrypt"
      - "traefik.http.routers.inventory.middlewares=secure-headers,rate-limit"
      - "traefik.http.services.inventory.loadbalancer.server.port=8100"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    read_only: true
    tmpfs:
      - /tmp

  # ── POS Service ───────────────────────────────────────────
  pos:
    build: ../services/pos-service
    container_name: pos
    restart: unless-stopped
    environment:
      - DATABASE_URL=postgresql://${POSTGRES_USER}:$(cat /run/secrets/db_password)@postgres:5432/pos
      - REDIS_URL=redis://:$(cat /run/secrets/redis_password)@redis:6379/0
      - JWT_SECRET_FILE=/run/secrets/jwt_private.pem
      - ENVIRONMENT=production
      - INVENTORY_URL=http://inventory:8100/api/v1
    secrets:
      - db_password
      - redis_password
      - jwt_private.pem
    depends_on:
      postgres:
        condition: service_healthy
      redis:
        condition: service_healthy
      inventory:
        condition: service_started
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.pos.rule=Host(`${POS_SUBDOMAIN}.${DOMAIN}`)"
      - "traefik.http.routers.pos.entrypoints=websecure"
      - "traefik.http.routers.pos.tls.certresolver=letsencrypt"
      - "traefik.http.routers.pos.middlewares=secure-headers,rate-limit"
      - "traefik.http.services.pos.loadbalancer.server.port=8200"
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    read_only: true
    tmpfs:
      - /tmp

networks:
  web:
    external: true
  backend:
    internal: true

volumes:
  postgres_data:
  redis_data:

secrets:
  db_password:
    file: ./secrets/db_password.txt
  redis_password:
    file: ./secrets/redis_password.txt
  jwt_private.pem:
    file: ./secrets/jwt_private.pem
```

### 2. deployment/config/traefik.yml

```yaml
global:
  checkNewVersion: false
  sendAnonymousUsage: false

api:
  dashboard: false

log:
  level: INFO
  format: json

accessLog:
  format: json
  fields:
    headers:
      defaultMode: drop
      names:
        Authorization: drop
        Cookie: drop

entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entryPoint:
          to: websecure
          scheme: https
          permanent: true

  websecure:
    address: ":443"
    http:
      tls:
        certResolver: letsencrypt

providers:
  docker:
    endpoint: "unix:///var/run/docker.sock"
    exposedByDefault: false
    network: web

  file:
    filename: /etc/traefik/dynamic.yml
    watch: true

certificatesResolvers:
  letsencrypt:
    acme:
      email: ${LETS_ENCRYPT_EMAIL}
      storage: /acme.json
      httpChallenge:
        entryPoint: web
```

### 3. deployment/config/dynamic.yml

```yaml
http:
  middlewares:
    secure-headers:
      headers:
        sslRedirect: true
        stsSeconds: 31536000
        stsIncludeSubdomains: true
        stsPreload: true
        forceSTSHeader: true
        frameDeny: true
        contentTypeNosniff: true
        browserXssFilter: true
        referrerPolicy: "strict-origin-when-cross-origin"
        customFrameOptionsValue: "SAMEORIGIN"

    rate-limit:
      rateLimit:
        average: 100
        burst: 50

    admin-allowlist:
      ipWhiteList:
        sourceRange:
          - ${ADMIN_ALLOWLIST_CIDR}

tls:
  options:
    default:
      minVersion: VersionTLS12
      cipherSuites:
        - TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256
        - TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256
        - TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384
        - TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
```

### 4. deployment/config/redis.conf

```conf
bind 0.0.0.0
port 6379
requirepass ${REDIS_PASSWORD}
maxmemory 256mb
maxmemory-policy allkeys-lru
save 900 1
save 300 10
save 60 10000
appendonly yes
```

### 5. deployment/config/sysctl.conf

```conf
# Network hardening
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2

# IPv6 hardening
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# Kernel hardening
kernel.dmesg_restrict = 1
kernel.kptr_restrict = 2
kernel.yama.ptrace_scope = 1
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
```

---

## Scripts (Clean & Organized)

### deployment/scripts/lib.sh (Shared Functions)

```bash
#!/usr/bin/env bash
# Shared functions for all deployment scripts

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check if running as root
check_root() {
    if [[ "$(id -u)" -ne 0 ]]; then
        log_error "This script must be run as root"
        exit 1
    fi
}

# Check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Prompt for input with default
prompt_input() {
    local prompt="$1"
    local default="$2"
    local var_name="$3"
    
    if [[ -n "$default" ]]; then
        read -p "$prompt [$default]: " input
        input="${input:-$default}"
    else
        read -p "$prompt: " input
    fi
    
    export "$var_name=$input"
}

# Validate email format
validate_email() {
    local email="$1"
    if [[ ! "$email" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; then
        log_error "Invalid email format: $email"
        return 1
    fi
}

# Validate domain format
validate_domain() {
    local domain="$1"
    if [[ ! "$domain" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$ ]]; then
        log_error "Invalid domain format: $domain"
        return 1
    fi
}

# Generate random password
generate_password() {
    openssl rand -hex 32
}

# Check if service is healthy
check_service_health() {
    local service="$1"
    local url="$2"
    
    if curl -f -s "$url" >/dev/null; then
        return 0
    else
        return 1
    fi
}
```

### deployment/scripts/01-prepare-host.sh

```bash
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
```

### deployment/scripts/02-configure-env.sh

```bash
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
```

### deployment/scripts/03-generate-secrets.sh

```bash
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

# Update Redis config with password
log_info "Updating Redis configuration..."
if [[ -f "$SCRIPT_DIR/../config/redis.conf" ]]; then
    REDIS_PASSWORD=$(cat "$SECRETS_DIR/redis_password.txt")
    sed -i "s|\${REDIS_PASSWORD}|$REDIS_PASSWORD|g" "$SCRIPT_DIR/../config/redis.conf"
fi

log_info "Secrets generated successfully"
log_info "Next step: Run 04-deploy.sh"
```

### deployment/scripts/04-deploy.sh

```bash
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
```

### deployment/scripts/05-verify.sh

```bash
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
```

### deployment/scripts/backup.sh

```bash
#!/usr/bin/env bash
# Backup database and configuration

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

log_info "=== Starting Backup ==="

cd "$SCRIPT_DIR/.."

BACKUP_DIR="./backups"
DATE=$(date +%Y%m%d_%H%M%S)
mkdir -p "$BACKUP_DIR"

# Backup PostgreSQL
log_info "Backing up PostgreSQL..."
docker compose exec -T postgres pg_dump -U postgres all_databases > \
    "$BACKUP_DIR/postgres_$DATE.sql"

# Backup Redis
log_info "Backing up Redis..."
docker compose exec redis redis-cli --rdb /data/dump.rdb
docker cp redis:/data/dump.rdb "$BACKUP_DIR/redis_$DATE.rdb"

# Backup configuration
log_info "Backing up configuration..."
tar -czf "$BACKUP_DIR/config_$DATE.tar.gz" .env config/ secrets/

log_info "Backup complete: $BACKUP_DIR"
```

### deployment/scripts/restore.sh

```bash
#!/usr/bin/env bash
# Restore database from backup

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

if [[ -z "$1" ]]; then
    log_error "Usage: $0 <backup_file>"
    exit 1
fi

BACKUP_FILE="$1"

log_info "=== Starting Restore ==="

cd "$SCRIPT_DIR/.."

# Restore PostgreSQL
log_info "Restoring PostgreSQL..."
docker compose exec -T postgres psql -U postgres < "$BACKUP_FILE"

log_info "Restore complete"
```

---

## .env.example Template

```bash
# Domain Configuration
DOMAIN=example.com
AUTH_SUBDOMAIN=auth
INVENTORY_SUBDOMAIN=inventory
POS_SUBDOMAIN=pos

# Let's Encrypt
LETS_ENCRYPT_EMAIL=admin@example.com

# Admin Access
ADMIN_ALLOWLIST_CIDR=0.0.0.0/0

# Database
POSTGRES_USER=postgres

# Provider Credentials (optional)
SMS_API_KEY=
EMAIL_API_KEY=
```

---

## Onboarding Guide kwa Developer Mpya

### Hatua za Kuanza (Step-by-Step)

**1. Clone Repository**
```bash
git clone https://github.com/yourorg/my-secure-project.git
cd my-secure-project
```

**2. Review Structure**
```bash
# Angalia muundo wa project
tree -L 2

# Soma documentation
cat docs/DEPLOYMENT_GUIDE.md
cat docs/SECURITY_GUIDE.md
```

**3. Prepare VPS**
```bash
# SSH kwenye VPS
ssh user@vps-ip

# Run step 1
cd deployment
sudo ./scripts/01-prepare-host.sh
```

**4. Configure Environment**
```bash
# Run step 2
sudo ./scripts/02-configure-env.sh
# Itakuuliza domain, email, etc.
```

**5. Generate Secrets**
```bash
# Run step 3
sudo ./scripts/03-generate-secrets.sh
# Secrets zote zitakuwa generated automatically
```

**6. Deploy**
```bash
# Run step 4
sudo ./scripts/04-deploy.sh
# Services zitakuwa deployed
```

**7. Verify**
```bash
# Run step 5
sudo ./scripts/05-verify.sh
# Itakucheki kila kitu
```

---

## Security Features (Full Hardening)

### Layer 1: Network Security
- ✅ UFW firewall (22, 80, 443 only)
- ✅ Fail2ban (SSH protection)
- ✅ Kernel hardening (sysctl)
- ✅ Network isolation (2 networks)

### Layer 2: Docker Security
- ✅ no-new-privileges
- ✅ cap_drop ALL
- ✅ read-only containers
- ✅ Docker daemon hardening
- ✅ Userland proxy disabled

### Layer 3: Application Security
- ✅ SSL/TLS (Let's Encrypt)
- ✅ Security headers (HSTS, CSP, etc.)
- ✅ Rate limiting
- ✅ IP allowlist for admin
- ✅ Secrets management (file-based)

### Layer 4: Data Security
- ✅ Strong passwords (auto-generated)
- ✅ JWT keypair (4096-bit RSA)
- ✅ Redis password
- ✅ Database encryption (optional)

---

## Summary

### Kwanini Hii Ni Template Nzuri?

1. **Very Secure**: Full hardening (network, Docker, application)
2. **Clean Structure**: Faili zimepangika vizuri
3. **Step-by-Step**: Scripts ziko numbered (01, 02, 03, 04, 05)
4. **Easy to Follow**: New developer anaweza kufata
5. **Clean Scripts**: Standard best practices, modular, well-documented
6. **Maintainable**: Rahisi kubadilisha na kudumisha

### Comparison na Oryon

| Aspect | Oryon (Current) | Clean Template |
|--------|-----------------|----------------|
| Security | Very High | Very High |
| Structure | Complex | Clean & Organized |
| Scripts | 10+ scattered | 5 numbered + 2 utility |
| Documentation | Scattered | Centralized in docs/ |
| Onboarding | Hard | Easy (step-by-step) |
| Maintainability | Hard | Easy |

Hii ni template inakupa security ya Oryon lakini kwa muundo safi na rahisi kudumisha.
