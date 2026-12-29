# Current Deployment Technique Analysis

## Overview

This document analyzes the deployment technique currently wired into the Oryon Foods project. The deployment is designed for a **single hardened Linux VPS** running Docker Engine with Compose v2.20+, Traefik v3, three FastAPI microservices, PostgreSQL 16, and Redis 7.

---

## Deployment Architecture

### Infrastructure Components

```
┌─────────────────────────────────────────────────────────────┐
│                     Ubuntu 24.04 LTS VPS                     │
│  ┌───────────────────────────────────────────────────────┐  │
│  │                   Docker Engine                         │  │
│  │  ┌─────────────────────────────────────────────────┐  │  │
│  │  │            Docker Compose Stack                   │  │  │
│  │  │                                                   │  │  │
│  │  │  ┌──────────┐  ┌──────────┐  ┌──────────┐      │  │  │
│  │  │  │ Traefik  │  │ Identity │  │Inventory │      │  │  │
│  │  │  │  (Edge)  │  │ :8000    │  │  :8100   │      │  │  │
│  │  │  └────┬─────┘  └────┬─────┘  └────┬─────┘      │  │  │
│  │  │       │            │            │              │  │  │
│  │  │  ┌────▼─────┐  ┌───▼──────────▼───┐            │  │  │
│  │  │  │ Socket   │  │   PostgreSQL     │            │  │  │
│  │  │  │ Proxy    │  │     :5432        │            │  │  │
│  │  │  └──────────┘  └──────────────────┘            │  │  │
│  │  │                   ┌──────────┐                  │  │  │
│  │  │                   │  Redis   │                  │  │  │
│  │  │                   │  :6379   │                  │  │  │
│  │  │                   └──────────┘                  │  │  │
│  │  └─────────────────────────────────────────────────┘  │  │
│  └───────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

### Network Topology

The stack uses **three isolated Docker networks**:

1. **edge network** (`oryon_edge`): Public-facing network
   - Traefik (reverse proxy)
   - Identity service (port 8000)
   - Inventory service (port 8100)
   - POS service (port 8200)

2. **data network** (`oryonfoods_data`): Internal-only network
   - PostgreSQL (port 5432 - not published)
   - Redis (port 6379 - not published)
   - All API services (for database access)

3. **socket network** (`oryonfoods_socket`): Internal-only network
   - Traefik
   - Socket proxy (read-only Docker API access)

---

## Deployment Workflow

### Phase 1: Host Preparation

**Location**: `deploy/host/harden-host.sh`

The hardening script performs:

1. **Package Installation**
   - `fail2ban` - SSH brute-force protection
   - `ufw` - Host firewall
   - `unattended-upgrades` - Automatic security updates
   - `restic` - Encrypted backups
   - `iptables` - Docker ingress filtering

2. **Kernel Hardening** (`sysctl-oryonfoods.conf`)
   - Disable IP redirects
   - Enable SYN cookies
   - Enable reverse path filtering
   - Restrict kernel pointer exposure
   - Enable protected hardlinks/symlinks
   - Restrict ptrace scope

3. **Docker Configuration** (`daemon.json`)
   - JSON-file logging with rotation (10MB, 3 files)
   - Live restore enabled
   - No new privileges
   - Userland proxy disabled
   - Default ulimits set

4. **Firewall Rules**
   - UFW: Allow SSH (port 22), HTTP (80), HTTPS (443)
   - DOCKER-USER chain: Restrict Docker ingress to 80/443 only
   - Fail2ban: 5 retries in 10 minutes = 1 hour ban

5. **Journal Configuration**
   - Max 1GB log size
   - Keep 2GB free
   - 30-day retention

### Phase 2: Configuration

**Location**: `deploy/scripts/configure.sh`

Interactive wizard that generates:
- `.env` file with all environment variables
- Provider credential files (API keys, secrets)

Key configuration items:
- Domain names (auth, inventory, pos subdomains)
- ACME email for Let's Encrypt
- CORS allowed origins
- Admin allowlist (CIDR ranges)
- Image registry and tags
- SMS/Email provider settings

### Phase 3: Bootstrap

**Location**: `deploy/scripts/bootstrap.sh`

One-time setup that generates:

1. **Secrets** (stored in `secrets/` directory, mode 700)
   - PostgreSQL superuser password
   - Per-service database owner passwords (6 total)
   - Per-service runtime passwords (3 total)
   - Redis password
   - Internal service token
   - Admin password
   - JWT RSA keypair (4096-bit)
   - Provider API keys (must be filled manually)
   - Restic backup password

2. **Data Directories** (in `/srv/oryonfoods/`)
   - PostgreSQL data (owned by UID 70)
   - Redis data (owned by UID 999:1000)
   - Item images (owned by UID 10001)
   - Receipts (owned by UID 10001)

3. **Rendered Configuration**
   - Traefik static config (`generated/traefik.yml`)
   - Traefik dynamic config (`generated/dynamic.yml`)
   - Redis config (`generated/redis.conf`)
   - ACME storage file (`generated/letsencrypt/acme.json`)

### Phase 4: Deployment

**Location**: `deploy/scripts/deploy.sh`

The deploy script orchestrates:

1. **Validation**
   - Check for placeholder values in `.env`
   - Verify all required secrets exist
   - Validate provider credentials
   - Check DNS resolution for all domains
   - Verify image tags exist in registry

2. **Image Pull**
   - Pull immutable images from GHCR
   - Fail if authentication required and not provided

3. **Database Initialization**
   - Start PostgreSQL and Redis
   - Wait for health checks
   - Run Alembic migrations under owner roles
   - Grant runtime roles DML privileges
   - Seed RBAC, taxonomies, and platform admin

4. **Service Startup**
   - Start all API services and Traefik
   - Wait for container health (300s timeout)
   - Run smoke tests

### Phase 5: Verification

**Location**: `deploy/scripts/smoke-test.sh`

Automated checks:
- HTTP redirects to HTTPS (301/308)
- `/health` endpoints return 200
- HSTS headers present
- Restricted paths (`/admin`, `/docs`, `/api/v1/internal`) return 403
- Internal routes rejected at edge

---

## Key Design Decisions

### 1. Single PostgreSQL Instance with Multiple Databases

**Rationale**: For the current scale (3 microservices), a single PostgreSQL instance with separate databases is simpler and more resource-efficient than running 3 separate database containers.

**Implementation**:
- One PostgreSQL container
- Three databases: `oryonfoods_auth`, `oryonfoods_inventory`, `oryonfoods_pos`
- Per-service owner roles (for migrations)
- Per-service runtime roles (for DML operations)

### 2. Docker Socket Proxy

**Rationale**: Giving Traefik direct access to the Docker socket is a security risk. The socket proxy provides read-only access to specific Docker API endpoints.

**Implementation**:
- `tecnativa/docker-socket-proxy:0.2`
- Only allows: CONTAINERS, SERVICES, NETWORKS, EVENTS, PING, VERSION, INFO
- Blocks: POST, DELETE, EXEC, IMAGES, VOLUMES

### 3. File-Based Secrets (Not Swarm Secrets)

**Rationale**: Docker Compose v2 (non-Swarm) doesn't support Swarm secrets. File-based secrets with strict ownership are used instead.

**Implementation**:
- Secrets stored in `secrets/` directory (mode 700)
- Each secret file owned by the consuming container UID
- Mode 0400 (read-only by owner)
- Scripts repair ownership on every deploy

### 4. Traefik as Edge Router

**Rationale**: Traefik provides automatic SSL certificate management, service discovery, and middleware configuration without manual Nginx/Apache configuration.

**Implementation**:
- Traefik v3.7.16
- Let's Encrypt HTTP-01 challenge
- Automatic certificate renewal
- File-based middleware configuration
- Health checks on all services

### 5. Fixed Container UIDs

**Rationale**: Predictable UIDs simplify volume ownership and permission management across deployments.

**Implementation**:
- PostgreSQL: UID 70
- Redis: UID 999:1000
- API runtime user: UID 10001

### 6. Internal Service Communication

**Rationale**: Services communicate over internal Docker networks using service names, avoiding exposure to the internet.

**Implementation**:
- POS calls Inventory via `http://inventory:8100/api/v1`
- All services use internal service token for authentication
- Internal routes (`/api/v1/internal`) blocked at edge

---

## Deployment Scripts Summary

| Script | Purpose | Key Actions |
|--------|---------|--------------|
| `harden-host.sh` | Server hardening | Install security packages, configure firewall, kernel hardening |
| `configure.sh` | Interactive configuration | Generate `.env` and provider credential files |
| `bootstrap.sh` | One-time setup | Generate secrets, create directories, render config |
| `deploy.sh` | Deploy/update | Validate, pull images, migrate, start services, smoke test |
| `migrate.sh` | Database migrations | Run Alembic migrations under owner roles |
| `seed.sh` | Seed data | Populate RBAC, taxonomies, admin user |
| `smoke-test.sh` | Verification | Test endpoints, SSL, security headers |
| `backup.sh` | Backups | Create restic snapshots of databases and config |
| `restore.sh` | Disaster recovery | Restore from restic snapshot |
| `install-systemd.sh` | System services | Install firewall and backup timer units |

---

## Complexity Analysis

### Current Complexity Level: **HIGH**

**Contributing factors**:

1. **Multiple orchestration scripts** (10+ bash scripts)
2. **Complex secret management** (20+ secret files)
3. **Multi-stage deployment** (hardening → configure → bootstrap → deploy)
4. **Extensive validation** (DNS, placeholders, secrets, images)
5. **Network isolation** (3 separate networks)
6. **Security hardening** (kernel, firewall, Docker, SSH)
7. **Backup/restore infrastructure** (restic with systemd timers)
8. **Strict permission management** (UIDs, file modes, ownership)

### Why This Complexity Exists

The current deployment is **production-grade** with:
- Security-first design
- Automated certificate management
- Disaster recovery capability
- Auditability and reproducibility
- Compliance considerations (PDPA, data residency)

### Trade-offs

| Aspect | Current Approach | Simplified Alternative |
|--------|------------------|------------------------|
| Security | Maximum hardening | Basic hardening |
| Automation | Fully scripted | Manual steps |
| Secrets | File-based with ownership | Environment variables |
| Networking | 3 isolated networks | Single network |
| Backup | Automated restic | Manual pg_dump |
| Monitoring | Health checks only | No checks |
| Learning Curve | Steep | Gentle |

---

## When to Use This Approach

**Use this deployment when**:
- You need production-grade security
- Compliance requirements exist
- You have a dedicated ops team
- You value automation over simplicity
- You need automated backups and recovery
- You're deploying to a public-facing VPS

**Consider a simpler approach when**:
- You're in early development
- You're deploying to a trusted environment
- You have limited ops experience
- You need to iterate quickly
- You're deploying internally only
