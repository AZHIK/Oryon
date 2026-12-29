# Muundo wa Project wa Kudumisha (Maintainable Project Structure)

## Muhtasari

Hii ni mwongozo wa muundo wa project rahisi na safi unaoonyesha jinsi ya kupanga faili kwa ajili ya deployment ya production. Muundo huu unaweza kutumika kama template kwa project yoyote ya microservices.

---

## Muundo Kamili wa Project (Full Project Structure)

```
my-microservices-project/
│
├── 📁 services/                    # Microservices zako
│   ├── 📁 identity-service/
│   │   ├── Dockerfile
│   │   ├── requirements.txt
│   │   ├── alembic/                # Database migrations
│   │   └── src/
│   │       └── main.py
│   │
│   ├── 📁 inventory-service/
│   │   ├── Dockerfile
│   │   ├── requirements.txt
│   │   ├── alembic/
│   │   └── src/
│   │       └── main.py
│   │
│   └── 📁 pos-service/
│       ├── Dockerfile
│       ├── requirements.txt
│       ├── alembic/
│       └── src/
│           └── main.py
│
├── 📁 deployment/                  # Kila kitu cha deployment
│   ├── 📄 docker-compose.yml      # Muundo wa containers
│   ├── 📄 .env                    # Mazingira (environment variables)
│   │
│   ├── 📁 traefik/                # Reverse proxy configuration
│   │   ├── traefik.yml           # Static config
│   │   └── dynamic.yml            # Dynamic config (middlewares)
│   │
│   ├── 📁 scripts/                # Scripts za kusaidia
│   │   ├── deploy.sh             # Script kuu ya deployment
│   │   └── backup.sh              # Script ya backup
│   │
│   └── 📁 secrets/                # Siri (passwords, keys)
│       ├── .gitignore             # Usi-commit hizi
│       ├── db_password.txt
│       ├── jwt_secret.txt
│       └── api_keys.txt
│
├── 📁 docs/                       # Documentation
│   └── deployment.md
│
├── 📄 .gitignore                  # Faili za kuepuka kwenye git
├── 📄 README.md                   # Maelezo ya project
└── 📄 docker-compose.yml          # Local development (optional)
```

---

## Mchoro wa Deployment (Deployment Diagram)

```
┌─────────────────────────────────────────────────────────────────┐
│                      VPS / Server                                │
│                                                                 │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │                   Docker Engine                          │   │
│  │                                                          │   │
│  │  ┌──────────────────────────────────────────────────┐  │   │
│  │  │         Docker Compose Stack                      │  │   │
│  │  │                                                    │  │   │
│  │  │  ┌────────────┐  ┌────────────┐  ┌────────────┐ │  │   │
│  │  │  │  Traefik   │  │  Service 1 │  │  Service 2 │ │  │   │
│  │  │  │  (Proxy)   │  │  :8000     │  │  :8001     │ │  │   │
│  │  │  │  :80/:443  │  │            │  │            │ │  │   │
│  │  │  └─────┬──────┘  └─────┬──────┘  └─────┬──────┘ │  │   │
│  │  │        │                │                │       │  │   │
│  │  │  ┌─────▼────────────────▼────────────────▼──────┐ │  │   │
│  │  │  │            PostgreSQL :5432                 │ │  │   │
│  │  │  │         (Database kwa services zote)         │ │  │   │
│  │  │  └─────────────────────────────────────────────┘ │  │   │
│  │  │  ┌─────────────────────────────────────────────┐ │  │   │
│  │  │  │              Redis :6379                    │ │  │   │
│  │  │  │         (Cache na sessions)                 │ │  │   │
│  │  │  └─────────────────────────────────────────────┘ │  │   │
│  │  └──────────────────────────────────────────────────┘  │   │
│  └─────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

---

## Mchoro wa Mawasiliano (Communication Flow)

```
🌐 INTERNET
    │
    │ HTTPS Request
    ▼
┌──────────────┐
│   Traefik    │  ← Reverse Proxy (SSL, Load Balancing)
│   :443       │
└──────┬───────┘
       │
       │ Routes to services
       ├──────────────────┬──────────────────┐
       ▼                  ▼                  ▼
┌──────────────┐  ┌──────────────┐  ┌──────────────┐
│  Identity    │  │  Inventory   │  │     POS      │
│  Service     │  │  Service     │  │  Service     │
│  :8000       │  │  :8100       │  │  :8200       │
└──────┬───────┘  └──────┬───────┘  └──────┬───────┘
       │                  │                  │
       └──────────────────┼──────────────────┘
                          │
                          │ Internal communication
                          ▼
                    ┌──────────────┐
                    │ PostgreSQL   │
                    │   :5432      │
                    └──────────────┘
                    ┌──────────────┐
                    │    Redis     │
                    │   :6379      │
                    └──────────────┘
```

---

## Kila Faili na Directory Inafanya Nini?

### 📁 services/
**Kwanini**: Kila service iko peke yake kwa urahisi wa development na deployment.

**Ina**:
- `Dockerfile`: Jinsi ya kujenga container kwa service
- `requirements.txt`: Python packages zinazohitajika
- `alembic/`: Database migrations
- `src/`: Source code

**Mfano**:
```
services/
├── identity-service/
│   ├── Dockerfile          # Jenga image ya identity
│   ├── requirements.txt    # fastapi, uvicorn, sqlalchemy, etc.
│   ├── alembic.ini
│   ├── alembic/
│   │   └── versions/
│   │       └── 001_initial.py
│   └── src/
│       ├── main.py         # FastAPI app
│       ├── models.py       # Database models
│       └── routes.py       # API endpoints
```

### 📁 deployment/
**Kwanini**: Kila kitu cha deployment kimo mahali pamoja kwa urahisi.

**Ina**:
- `docker-compose.yml`: Muundo wa containers zote
- `.env`: Mazingira (domains, passwords, API keys)
- `traefik/`: Configuration ya reverse proxy
- `scripts/`: Scripts za kusaidia deployment
- `secrets/`: Siri zako (hazipaswi kuingia git)

### 📄 deployment/docker-compose.yml
**Kwanini**: Hii ndiyo faili kuu inayoeleza containers zako zote.

**Ina**:
- Services zote (Traefik, PostgreSQL, Redis, na microservices zako)
- Networks (internal na public)
- Volumes (data persistence)
- Environment variables

**Mfano rahisi**:
```yaml
version: '3.8'

services:
  traefik:
    image: traefik:v3.0
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ./traefik/traefik.yml:/etc/traefik/traefik.yml

  postgres:
    image: postgres:16
    environment:
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - postgres_data:/var/lib/postgresql/data

  redis:
    image: redis:7
    command: redis-server --requirepass ${REDIS_PASSWORD}

  identity:
    build: ../services/identity-service
    environment:
      - DATABASE_URL=postgresql://postgres:${DB_PASSWORD}@postgres:5432/identity
    depends_on:
      - postgres
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.identity.rule=Host(`auth.example.com`)"

volumes:
  postgres_data:
```

### 📄 deployment/.env
**Kwanini**: Hii inahifadhi mazingira yote (domains, passwords, API keys).

**Mfano**:
```bash
# Domains
DOMAIN=example.com
AUTH_SUBDOMAIN=auth
INVENTORY_SUBDOMAIN=inventory
POS_SUBDOMAIN=pos

# Database
DB_PASSWORD=your_secure_password_here
POSTGRES_USER=postgres

# Redis
REDIS_PASSWORD=your_redis_password_here

# JWT
JWT_SECRET=your_jwt_secret_here

# Email
EMAIL_API_KEY=your_email_api_key

# SMS
SMS_API_KEY=your_sms_api_key
```

**Muhimu**: Usi-commit faili hii kwenye git! Ongeza kwenye `.gitignore`.

### 📁 deployment/traefik/
**Kwanini**: Traefik ni reverse proxy inayoshughulikia SSL na routing.

**Ina**:
- `traefik.yml`: Static config (entrypoints, providers)
- `dynamic.yml`: Dynamic config (middlewares, rate limiting)

**traefik.yml**:
```yaml
entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entryPoint:
          to: websecure
          scheme: https

  websecure:
    address: ":443"

providers:
  docker:
    exposedByDefault: false

certificatesResolvers:
  letsencrypt:
    acme:
      email: admin@example.com
      storage: /acme.json
      httpChallenge:
        entryPoint: web
```

**dynamic.yml**:
```yaml
http:
  middlewares:
    secure-headers:
      headers:
        sslRedirect: true
        frameDeny: true
```

### 📁 deployment/scripts/
**Kwanini**: Scripts za kusaidia deployment, backup, na maintenance.

**deploy.sh**:
```bash
#!/bin/bash
cd /path/to/project/deployment

# Pull new images
docker compose pull

# Restart services
docker compose up -d

# Run migrations
docker compose exec identity alembic upgrade head
docker compose exec inventory alembic upgrade head
docker compose exec pos alembic upgrade head

echo "Deployment complete!"
```

**backup.sh**:
```bash
#!/bin/bash
DATE=$(date +%Y%m%d)
docker compose exec postgres pg_dump -U postgres all_databases > backup_$DATE.sql
```

### 📁 deployment/secrets/
**Kwanini**: Hii inahifadhi siri zako (passwords, API keys).

**Muhimu**:
- Ongeza kwenye `.gitignore`
- Permissions: `chmod 700 secrets/`
- Usi-share hizi kwenye GitHub

**.gitignore**:
```
secrets/*
.env
*.key
*.pem
```

---

## Mchakato wa Deployment (Deployment Process)

### Hatua 1: Andaa VPS

```bash
# Update system
sudo apt update && sudo apt upgrade -y

# Install Docker
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER

# Install Docker Compose
sudo apt install docker-compose-plugin -y
```

### Hatua 2: Upload Project kwenye VPS

```bash
# Kwenye machine yako (local)
scp -r my-microservices-project user@vps-ip:/opt/

# Kwenye VPS
ssh user@vps-ip
cd /opt/my-microservices-project
```

### Hatua 3: Configure Environment

```bash
cd deployment
cp .env.example .env
nano .env  # Edit values zako
```

### Hatua 4: Generate Secrets

```bash
cd secrets
openssl rand -hex 32 > db_password.txt
openssl rand -hex 32 > redis_password.txt
openssl rand -hex 32 > jwt_secret.txt
chmod 600 *.txt
```

### Hatua 5: Configure DNS

Kwenye DNS provider yako (Hostinger, Cloudflare, etc.):
- `auth.example.com` → VPS IP
- `inventory.example.com` → VPS IP
- `pos.example.com` → VPS IP

### Hatua 6: Deploy

```bash
cd deployment
docker compose up -d
```

### Hatua 7: Verify

```bash
# Check containers
docker compose ps

# Check logs
docker compose logs -f

# Test endpoints
curl https://auth.example.com/health
curl https://inventory.example.com/health
curl https://pos.example.com/health
```

---

## Mchakato wa Update (Update Process)

### Hatua 1: Update Code

```bash
# Kwenye local machine
git pull
# Make changes
git push
```

### Hatua 2: Deploy kwenye VPS

```bash
# Kwenye VPS
cd /opt/my-microservices-project
git pull

cd deployment
docker compose pull
docker compose up -d
```

### Hatua 3: Run Migrations (kama kuna)

```bash
docker compose exec identity alembic upgrade head
docker compose exec inventory alembic upgrade head
docker compose exec pos alembic upgrade head
```

---

## Kwanini Muundo Huu?

### 1. Separation of Concerns
- **services/**: Code za application
- **deployment/**: Kila kitu cha deployment
- **docs/**: Documentation

### 2. Reusability
- Unaweza copy-paste `deployment/` kwa project nyingine
- Muundo ni standard, rahisi kuelewa

### 3. Maintainability
- Kila kitu kiko mahali pake
- Rahisi kupata faili unazohitaji
- Rahisi kwa team members kuelewa

### 4. Security
- Secrets ziko peke yake
- `.env` haingii git
- Permissions ziko clear

### 5. Scalability
- Rahisi kuongeza service mpya
- Rahisi kuongeza environment mpya (staging, production)

---

## Template ya Project ya Kuanza

Hii ni template unaweza kutumia kuanza project mpya:

```bash
# Create project structure
mkdir my-microservices-project
cd my-microservices-project

# Create directories
mkdir -p services/{identity-service,inventory-service,pos-service}/src
mkdir -p deployment/{traefik,scripts,secrets}
mkdir -p docs

# Create files
touch services/identity-service/{Dockerfile,requirements.txt}
touch services/inventory-service/{Dockerfile,requirements.txt}
touch services/pos-service/{Dockerfile,requirements.txt}
touch deployment/{docker-compose.yml,.env}
touch deployment/traefik/{traefik.yml,dynamic.yml}
touch deployment/scripts/{deploy.sh,backup.sh}
touch deployment/secrets/.gitignore
touch docs/deployment.md
touch README.md
touch .gitignore

# Make scripts executable
chmod +x deployment/scripts/*.sh

# Set permissions for secrets
chmod 700 deployment/secrets
```

---

## .gitignore Template

```bash
# Python
__pycache__/
*.py[cod]
*$py.class
*.so
.Python
venv/
env/

# Environment
.env
.env.local

# Secrets
secrets/*
*.key
*.pem
acme.json

# Docker
.docker/

# IDE
.vscode/
.idea/
*.swp
*.swo

# OS
.DS_Store
Thumbs.db

# Logs
*.log
```

---

## Summary

### Muundo Muhimu
1. **services/** - Microservices zako
2. **deployment/** - Kila kitu cha deployment
   - `docker-compose.yml` - Containers zote
   - `.env` - Mazingira
   - `traefik/` - Reverse proxy
   - `scripts/` - Scripts za kusaidia
   - `secrets/` - Siri zako

### Mchakato wa Deployment
1. Install Docker kwenye VPS
2. Upload project
3. Configure `.env`
4. Generate secrets
5. Configure DNS
6. Run `docker compose up -d`
7. Verify

### Kwanini Hii ni Rahisi
- Faili chache muhimu
- Muundo wazi
- Scripts chache
- Rahisi kuelewa
- Rahisi kudumisha

Hii ni template unaweza kutumia kwa project yoyote ya microservices. Ni rahisi, safi, na inafuata best practices.
