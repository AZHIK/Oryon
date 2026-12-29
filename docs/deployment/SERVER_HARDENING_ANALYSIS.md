# Server Hardening Analysis

## Overview

This document details all server hardening measures implemented in the Oryon Foods deployment. The hardening is applied via `deploy/host/harden-host.sh` and follows defense-in-depth principles.

---

## Hardening Layers

### Layer 1: Network Security

#### 1.1 UFW (Uncomplicated Firewall)

**Configuration**:
```bash
ufw default deny incoming    # Block all incoming traffic by default
ufw default allow outgoing   # Allow all outgoing traffic
ufw limit 22/tcp            # Rate-limit SSH (prevent brute force)
ufw allow 80,443/tcp        # Allow HTTP and HTTPS
ufw --force enable          # Enable without prompting
```

**What it protects**:
- Blocks all unauthorized inbound connections
- Rate-limits SSH to prevent brute-force attacks
- Only allows web traffic (80/443) and SSH (22)

**Verification**:
```bash
sudo ufw status verbose
```

#### 1.2 DOCKER-USER Chain (Docker Ingress Filtering)

**Problem**: Docker bypasses UFW for published ports, creating a security gap.

**Solution**: Use the DOCKER-USER iptables chain to filter Docker traffic before it reaches Docker's rules.

**Configuration** (`deploy/host/docker-user-firewall.sh`):
```bash
# Allow established connections
iptables -I DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN

# Allow loopback
iptables -I DOCKER-USER -i lo -j RETURN

# Allow only HTTP/HTTPS from the default interface
iptables -I DOCKER-USER -i $IFACE -p tcp -m multiport --dports 80,443 -j RETURN

# Drop everything else from the default interface
iptables -A DOCKER-USER -i $IFACE -j DROP
```

**What it protects**:
- Prevents accidental exposure of internal services via Docker
- Ensures only Traefik (ports 80/443) is accessible from the internet
- Blocks direct access to PostgreSQL, Redis, and API ports

**Verification**:
```bash
sudo iptables -S DOCKER-USER
```

#### 1.3 Kernel Network Parameters

**Configuration** (`deploy/host/sysctl-oryonfoods.conf`):

```ini
# Disable ICMP redirects (prevent MITM)
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

# Disable source routing (prevent packet spoofing)
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0

# Log martian packets (detect spoofing)
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1

# Enable SYN cookies (prevent SYN flood attacks)
net.ipv4.tcp_syncookies = 1

# Reverse path filtering (loose mode for Docker compatibility)
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2

# IPv6 equivalents
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_source_route = 0
```

**What it protects**:
- Prevents network-based attacks (SYN floods, spoofing, MITM)
- Logs suspicious packets for detection
- Hardens the TCP/IP stack

**Verification**:
```bash
sudo sysctl net.ipv4.conf.all.accept_redirects
sudo sysctl net.ipv4.tcp_syncookies
```

---

### Layer 2: Host Security

#### 2.1 Fail2ban

**Configuration** (`/etc/fail2ban/jail.d/oryonfoods.local`):
```ini
[sshd]
enabled = true
port = 22
backend = systemd
maxretry = 5
findtime = 10m
bantime = 1h
```

**What it protects**:
- Automatically bans IPs after 5 failed SSH attempts in 10 minutes
- Ban lasts 1 hour
- Prevents SSH brute-force attacks

**Verification**:
```bash
sudo fail2ban-client status sshd
```

#### 2.2 SSH Hardening (Optional)

**Configuration** (`deploy/host/sshd-hardening.conf.example`):
```ini
# Disable password authentication (key-based only)
PasswordAuthentication no
# Disable root login
PermitRootLogin no
# Disable empty passwords
PermitEmptyPasswords no
# Limit authentication attempts
MaxAuthTries 3
# Disable X11 forwarding
X11Forwarding no
```

**What it protects**:
- Enforces key-based authentication (stronger than passwords)
- Prevents direct root access
- Reduces attack surface

**Note**: This is opt-in (`SSH_HARDEN=1`) to prevent lockout during initial setup.

#### 2.3 Automatic Security Updates

**Configuration** (`/etc/apt/apt.conf.d/20auto-upgrades`):
```ini
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
```

**What it protects**:
- Automatically installs security updates
- Reduces window of vulnerability
- Cleans up old packages weekly

**Verification**:
```bash
sudo systemctl status unattended-upgrades
```

---

### Layer 3: Kernel Security

#### 3.1 Kernel Hardening Parameters

**Configuration** (`deploy/host/sysctl-oryonfoods.conf`):

```ini
# Restrict dmesg access (prevent information disclosure)
kernel.dmesg_restrict = 1

# Restrict kernel pointer exposure (prevent KASLR bypass)
kernel.kptr_restrict = 2

# Restrict ptrace (prevent process tracing by non-parent)
kernel.yama.ptrace_scope = 1

# Protect hardlinks (prevent TOCTOU attacks)
fs.protected_hardlinks = 1

# Protect symlinks (prevent symlink-based attacks)
fs.protected_symlinks = 1
```

**What it protects**:
- Prevents information disclosure via kernel logs
- Makes kernel address space layout randomization effective
- Prevents unauthorized process debugging
- Prevents time-of-check-to-time-of-use (TOCTOU) attacks
- Prevents symlink-based privilege escalation

**Verification**:
```bash
sudo sysctl kernel.dmesg_restrict
sudo sysctl kernel.yama.ptrace_scope
```

---

### Layer 4: Docker Security

#### 4.1 Docker Daemon Configuration

**Configuration** (`deploy/host/daemon.json`):
```json
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  },
  "live-restore": true,
  "no-new-privileges": true,
  "userland-proxy": false,
  "iptables": true,
  "default-ulimits": {
    "nofile": {
      "Name": "nofile",
      "Hard": 65536,
      "Soft": 65536
    }
  }
}
```

**What it protects**:
- **Log rotation**: Prevents disk fill from container logs
- **Live restore**: Containers survive Docker daemon restart
- **No new privileges**: Containers cannot gain additional capabilities
- **No userland proxy**: Reduces attack surface (uses iptables directly)
- **Ulimits**: Prevents file descriptor exhaustion

**Verification**:
```bash
docker info | grep -A 10 "Security Options"
```

#### 4.2 Container Security (docker-compose.yml)

**Security defaults applied to all API services**:
```yaml
security_opt:
  - no-new-privileges:true
cap_drop:
  - ALL
read_only: true
tmpfs:
  - /tmp:size=64m,mode=1777
```

**What it protects**:
- **No new privileges**: Containers cannot escalate privileges
- **Drop all capabilities**: Minimal Linux capabilities
- **Read-only root**: Prevents container modification
- **Tmpfs for /tmp**: Prevents disk writes to temporary files

**PostgreSQL specific**:
```yaml
cap_drop:
  - ALL
cap_add:
  - CHOWN
  - DAC_OVERRIDE
  - FOWNER
  - SETGID
  - SETUID
```

**Rationale**: PostgreSQL needs specific capabilities for database operations.

#### 4.3 Docker Socket Proxy

**Configuration**:
```yaml
environment:
  CONTAINERS: "1"
  SERVICES: "1"
  NETWORKS: "1"
  EVENTS: "1"
  PING: "1"
  VERSION: "1"
  INFO: "1"
  POST: "0"      # Block POST requests
  DELETE: "0"    # Block DELETE requests
  EXEC: "0"      # Block container exec
  IMAGES: "0"    # Block image operations
  VOLUMES: "0"   # Block volume operations
```

**What it protects**:
- Traefik gets read-only access to Docker API
- Cannot create/modify/delete containers
- Cannot execute commands in containers
- Cannot pull/push images

---

### Layer 5: Application Security

#### 5.1 Network Isolation

**Three separate networks**:
- `edge`: Public-facing (Traefik + APIs)
- `data`: Internal-only (PostgreSQL + Redis + APIs)
- `socket`: Internal-only (Traefik + Socket Proxy)

**What it protects**:
- PostgreSQL and Redis are not reachable from the internet
- Internal service communication is isolated
- Compromised edge service cannot directly access data layer

#### 5.2 Secret Management

**Implementation**:
- Secrets stored in `secrets/` directory (mode 700)
- Each secret file owned by consuming container UID
- Mode 0400 (read-only by owner)
- Never logged or echoed

**What it protects**:
- Prevents unauthorized secret access
- Prevents secret leakage in logs
- Enforces least privilege

#### 5.3 Traefik Security Middleware

**Middlewares applied**:
- **secure-headers**: Security headers (HSTS, X-Frame-Options, etc.)
- **general-rate-limit**: Rate limiting for all endpoints
- **auth-rate-limit**: Stricter rate limiting for auth endpoints
- **body-limit**: Request body size limits
- **admin-allowlist**: IP-based access control for admin routes
- **deny-all**: Blocks internal routes from public access

**What it protects**:
- Prevents brute-force attacks
- Prevents DoS via large requests
- Restricts admin access to trusted IPs
- Blocks unauthorized internal API access

#### 5.4 JWT Security

**Implementation**:
- 4096-bit RSA keypair
- Private key only in Identity service
- Public key mounted in all services
- Tokens signed with issuer and audience claims

**What it protects**:
- Strong cryptographic signing
- Key isolation (only Identity can sign)
- Token validation by all services
- Prevents token forgery

---

### Layer 6: Backup Security

#### 6.1 Restic Configuration

**Features**:
- Encrypted backups (AES-256)
- Deduplication
- Compression
- Offsite storage support (B2, S3, etc.)

**What it protects**:
- Backups are encrypted at rest
- Password required to restore
- Efficient storage usage
- Offsite protection against local disasters

---

## Hardening Checklist

### Before Deployment

- [ ] UFW enabled with correct rules
- [ ] DOCKER-USER chain configured
- [ ] Kernel parameters applied
- [ ] Fail2ban enabled
- [ ] Unattended upgrades enabled
- [ ] Docker daemon configured
- [ ] SSH keys tested before password hardening
- [ ] Timezone set to UTC

### After Deployment

- [ ] Verify only ports 22, 80, 443 are open (nmap from outside)
- [ ] Verify PostgreSQL/Redis not accessible from internet
- [ ] Verify Traefik dashboard disabled
- [ ] Verify admin routes return 403 from public internet
- [ ] Verify internal routes blocked at edge
- [ ] Verify SSL certificates valid
- [ ] Verify HSTS headers present
- [ ] Verify container security options applied
- [ ] Verify secret file permissions correct
- [ ] Verify backup configured and tested

---

## Hardening vs. Usability Trade-offs

| Hardening Measure | Security Benefit | Usability Impact |
|-------------------|------------------|------------------|
| SSH password disable | High | Medium (requires keys) |
| UFW default deny | High | Low (ports explicitly allowed) |
| DOCKER-USER chain | High | Low (transparent) |
| Kernel hardening | Medium | Low (transparent) |
| Read-only containers | High | Medium (no in-container debugging) |
| Cap drop ALL | High | Low (specific caps added back) |
| Secret files | High | Low (transparent) |
| Fail2ban | Medium | Low (transparent) |
| Auto-updates | High | Low (transparent) |
| Network isolation | High | Low (transparent) |

---

## Recommended Additional Hardening (Optional)

### 1. CIS Benchmark Compliance

Run CIS Docker Benchmark:
```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v /usr/local/bin/docker:/usr/local/bin/docker \
  aquasec/trivy image --security-checks vuln,config \
  --severity HIGH,CRITICAL
```

### 2. File Integrity Monitoring

Install AIDE:
```bash
sudo apt install aide
sudo aide --init
sudo mv /var/lib/aide/aide.db.new /var/lib/aide/aide.db
```

### 3. Intrusion Detection

Install OSSEC or Wazuh for host-based intrusion detection.

### 4. Log Aggregation

Send logs to external SIEM (e.g., Elasticsearch, Splunk) for centralized monitoring.

### 5. Container Scanning

Scan images for vulnerabilities:
```bash
trivy image ghcr.io/azhik/oryon-identity:sha-<tag>
```

---

## Verification Commands

```bash
# Firewall status
sudo ufw status verbose
sudo iptables -S DOCKER-USER

# Kernel parameters
sudo sysctl -a | grep -E 'accept_redirects|syncookies|rp_filter|dmesg_restrict'

# Fail2ban status
sudo fail2ban-client status

# Docker security
docker info | grep -A 20 "Security Options"
docker inspect oryonfoods-identity | grep -A 10 "SecurityOpt"

# Network ports
sudo ss -tlnp
sudo nmap -Pn -p 22,80,443,5432,6379 <vps-ip>

# Secret permissions
ls -la /opt/oryonfoods/secrets/

# Container capabilities
docker inspect oryonfoods-identity | grep -A 5 "CapAdd"
docker inspect oryonfoods-identity | grep -A 5 "CapDrop"
```

---

## Summary

The current hardening implementation provides **defense-in-depth** across 6 layers:

1. **Network Security**: UFW + DOCKER-USER + kernel parameters
2. **Host Security**: Fail2ban + SSH hardening + auto-updates
3. **Kernel Security**: ptrace restrictions + hardlink/symlink protection
4. **Docker Security**: Daemon config + container security + socket proxy
5. **Application Security**: Network isolation + secrets + Traefik middleware
6. **Backup Security**: Encrypted restic backups

This is a **production-grade** hardening profile suitable for public-facing services. The complexity is justified by the security requirements for handling financial and user data.
