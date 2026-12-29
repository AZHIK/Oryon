# Microservices Deployment Guide

## Overview

This guide teaches you how to deploy microservices applications using Docker Compose and Traefik. It covers the architecture, deployment patterns, and best practices for production-ready microservices.

---

## What Are Microservices?

Microservices is an architectural style that structures an application as a collection of loosely coupled services. Each service:
- Runs in its own process
- Communicates via lightweight APIs (HTTP/REST, gRPC)
- Is independently deployable
- Owns its data store
- Can be scaled independently

### Monolith vs. Microservices

```
┌─────────────────────────────────┐    ┌─────────────────────────────────┐
│         Monolith                 │    │         Microservices           │
│  ┌───────────────────────────┐  │    │  ┌─────┐  ┌─────┐  ┌─────┐    │
│  │                           │  │    │  │Auth │  │Inv  │  │ POS │    │
│  │  ┌─────┐  ┌─────┐        │  │    │  └──┬──┘  └──┬──┘  └──┬──┘    │
│  │  │Auth │  │Inv  │        │  │    │     │         │         │      │
│  │  └─────┘  └─────┘        │  │    │  ┌──▼─────────▼─────────▼──┐  │
│  │  ┌─────┐                  │  │    │  │      PostgreSQL         │  │
│  │  │ POS │                  │  │    │  │  (3 databases)          │  │
│  │  └─────┘                  │  │    │  └────────────────────────┘  │
│  │  ┌───────────────────┐    │  │    │  ┌────────────────────────┐  │
│  │  │   PostgreSQL      │    │  │    │  │        Redis           │  │
│  │  │  (1 database)     │    │  │    │  └────────────────────────┘  │
│  │  └───────────────────┘    │  │    └─────────────────────────────────┘
│  └───────────────────────────┘
└─────────────────────────────────┘
```

### Trade-offs

| Aspect | Monolith | Microservices |
|--------|----------|---------------|
| **Development** | Simple IDE setup | Requires service coordination |
| **Deployment** | Single artifact | Independent deployments |
| **Scaling** | Scale entire app | Scale per service |
| **Complexity** | Low initially | High (distributed system) |
| **Data Consistency** | ACID transactions | Eventual consistency |
| **Testing** | Simple integration | Complex end-to-end |
| **Team Size** | Small teams | Large teams (per service) |

---

## Microservices Architecture

### Core Components

```
┌─────────────────────────────────────────────────────────────────────┐
│                        Application Layer                             │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐          │
│  │  Web UI  │  │ Mobile   │  │  3rd Party│  │  Admin   │          │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └────┬─────┘          │
│       │              │              │              │                │
└───────┼──────────────┼──────────────┼──────────────┼────────────────┘
        │              │              │              │
┌───────▼──────────────▼──────────────▼──────────────▼────────────────┐
│                      API Gateway / Edge Layer                        │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │                    Traefik Reverse Proxy                      │  │
│  │  - SSL Termination  - Rate Limiting  - Authentication         │  │
│  │  - Load Balancing   - Request Routing  - Security Headers     │  │
│  └──────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
                                │
┌───────────────────────────────▼─────────────────────────────────────┐
│                      Microservices Layer                             │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐          │
│  │ Identity │  │Inventory │  │   POS    │  │ Reporting│          │
│  │ Service  │  │ Service  │  │ Service  │  │ Service  │          │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └────┬─────┘          │
│       │              │              │              │                │
└───────┼──────────────┼──────────────┼──────────────┼────────────────┘
        │              │              │              │
┌───────▼──────────────▼──────────────▼──────────────▼────────────────┐
│                        Data Layer                                    │
│  ┌──────────────────┐  ┌──────────────────┐  ┌──────────────────┐  │
│  │   PostgreSQL     │  │      Redis       │  │   Object Store   │  │
│  │  (per-service DB)│  │   (cache/sessions)│  │  (S3/MinIO)     │  │
│  └──────────────────┘  └──────────────────┘  └──────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
```

### Service Responsibilities

#### Identity Service
- User authentication and authorization
- JWT token issuance
- User profile management
- Role-based access control (RBAC)
- Business and store management

#### Inventory Service
- Product catalog management
- Stock tracking
- Supplier management
- Recipe management
- WhatsApp integration

#### POS Service
- Sales processing
- Payment handling
- Customer management
- Receipt generation
- Finance tracking

#### Reporting Service (optional)
- Analytics and reporting
- Data aggregation
- Export functionality

---

## Communication Patterns

### 1. Synchronous Communication (HTTP/REST)

**Use when**: You need an immediate response

```
┌─────────┐                    ┌─────────┐
│   POS   │───── HTTP GET ────►│Inventory│
│ Service │◄──── JSON 200 ─────│ Service │
└─────────┘                    └─────────┘
```

**Example**:
```python
# POS Service calling Inventory Service
import httpx

async def get_product(product_id: str):
    async with httpx.AsyncClient() as client:
        response = await client.get(
            f"http://inventory:8100/api/v1/products/{product_id}",
            headers={"X-Internal-API-Key": INTERNAL_API_KEY}
        )
        return response.json()
```

**Pros**:
- Simple to implement
- Request-response pattern
- Easy debugging

**Cons**:
- Tight coupling
- Latency accumulates
- Cascading failures

### 2. Asynchronous Communication (Message Queues)

**Use when**: You don't need immediate response or want decoupling

```
┌─────────┐                    ┌─────────┐                    ┌─────────┐
│   POS   │───── Event ───────►│  Queue  │───── Event ───────►│Reporting│
│ Service │   (sale_created)   │ (RabbitMQ│   (sale_created)  │ Service │
└─────────┘                    │ /Redis)  │                    └─────────┘
                               └─────────┘
```

**Example**:
```python
# POS Service publishes event
import redis

r = redis.Redis(host='redis', port=6379)
r.publish('sales', json.dumps({
    'event': 'sale_created',
    'sale_id': '123',
    'amount': 100.00
}))

# Reporting Service subscribes
pubsub = r.pubsub()
pubsub.subscribe('sales')
for message in pubsub.listen():
    process_sale(message)
```

**Pros**:
- Loose coupling
- Temporal decoupling
- Load leveling
- Retry handling

**Cons**:
- Complexity
- Eventual consistency
- Debugging challenges

### 3. Service-to-Service Authentication

**Pattern**: Shared secret or JWT

```python
# Caller service
headers = {
    "X-Internal-API-Key": os.getenv("INTERNAL_API_KEY"),
    "X-Service-Name": "pos-service"
}

# Receiving service
@app.middleware("http")
async def verify_internal_auth(request: Request):
    api_key = request.headers.get("X-Internal-API-Key")
    if api_key != os.getenv("INTERNAL_API_KEY"):
        raise HTTPException(status_code=403)
```

---

## Data Management Patterns

### 1. Database per Service

Each service owns its database:

```
┌──────────────┐
│ Identity Svc  │───► oryonfoods_auth DB
├──────────────┤
│ Inventory Svc │───► oryonfoods_inventory DB
├──────────────┤
│ POS Svc      │───► oryonfoods_pos DB
└──────────────┘
```

**Benefits**:
- Independent schema changes
- Technology flexibility
- Clear ownership
- Isolation

**Challenges**:
- No cross-database joins
- Distributed transactions
- Data duplication

### 2. Shared Database (Anti-pattern)

```
┌──────────────┐
│ Identity Svc  │───┐
├──────────────┤   │
│ Inventory Svc │──►│  Shared DB
├──────────────┤   │
│ POS Svc      │───┘
└──────────────┘
```

**Avoid this** because:
- Tight coupling
- Schema changes affect all services
- No clear ownership
- Deployment coordination required

### 3. Data Synchronization

When data needs to be shared between services:

**Option A: API Calls**
```python
# Inventory service queries POS for sales data
sales = httpx.get("http://pos:8200/api/v1/sales")
```

**Option B: Event Publishing**
```python
# POS publishes sale event
event_bus.publish("sale_created", {"product_id": "123", "quantity": 5})

# Inventory subscribes and updates stock
@event_handler("sale_created")
def update_stock(event):
    inventory.decrement_stock(event["product_id"], event["quantity"])
```

**Option C: Data Replication**
```python
# Scheduled job to replicate data
def sync_products_to_pos():
    products = inventory.get_all_products()
    pos.bulk_upsert_products(products)
```

---

## Deployment Patterns

### Pattern 1: Single Host (Development/Staging)

```
┌─────────────────────────────────────┐
│         Single VPS                  │
│  ┌───────────────────────────────┐  │
│  │   Docker Compose Stack       │  │
│  │  All services on one host     │  │
│  └───────────────────────────────┘  │
└─────────────────────────────────────┘
```

**Pros**: Simple, low cost
**Cons**: Single point of failure, limited scaling

### Pattern 2: Multiple Hosts (Production)

```
┌──────────────┐  ┌──────────────┐  ┌──────────────┐
│   Host 1     │  │   Host 2     │  │   Host 3     │
│  ┌────────┐  │  │  ┌────────┐  │  │  ┌────────┐  │
│  │Traefik │  │  │ │Identity│  │  │ │Inventory│ │
│  │  + DB  │  │  │ │  + DB  │  │  │ │  + DB  │ │
│  └────────┘  │  │ └────────┘  │  │ └────────┘  │
└──────────────┘  └──────────────┘  └──────────────┘
       │                  │                  │
       └──────────────────┴──────────────────┘
                    Shared Network
```

**Pros**: Scaling, isolation, resilience
**Cons**: Complex, higher cost

### Pattern 3: Container Orchestration (Kubernetes)

```
┌─────────────────────────────────────────────────────────┐
│                    Kubernetes Cluster                     │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐     │
│  │   Node 1    │  │   Node 2    │  │   Node 3    │     │
│  │ ┌─────────┐ │  │ ┌─────────┐ │  │ ┌─────────┐ │     │
│  │ │Traefik  │ │  │ │Identity │ │  │ │Inventory│ │     │
│  │ │Pod      │ │  │ │Pod x3   │ │  │ │Pod x2   │ │     │
│  │ └─────────┘ │  │ └─────────┘ │  │ └─────────┘ │     │
│  └─────────────┘  └─────────────┘  └─────────────┘     │
│  ┌─────────────────────────────────────────────────────┐ │
│  │              Shared Services (Redis, DB)            │ │
│  └─────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────┘
```

**Pros**: Auto-scaling, self-healing, service discovery
**Cons**: High complexity, steep learning curve

---

## Deployment Steps

### Step 1: Design Your Services

Define service boundaries:
- What business capability does each service provide?
- What data does each service own?
- How do services communicate?

**Example**:
```
Identity Service: Users, Auth, Roles, Businesses
Inventory Service: Products, Stock, Suppliers, Recipes
POS Service: Sales, Payments, Customers, Receipts
```

### Step 2: Define APIs

Design clear, versioned APIs:

```yaml
# Identity Service API
POST   /api/v1/auth/register
POST   /api/v1/auth/login
GET    /api/v1/users/{id}
POST   /api/v1/businesses
GET    /api/v1/businesses/{id}/stores

# Inventory Service API
GET    /api/v1/products
POST   /api/v1/products
GET    /api/v1/businesses/{id}/items
POST   /api/v1/businesses/{id}/items/{id}/image

# POS Service API
POST   /api/v1/sales
GET    /api/v1/sales/{id}
POST   /api/v1/payments
GET    /api/v1/businesses/{id}/finance
```

### Step 3: Create Docker Compose File

```yaml
version: '3.8'

services:
  traefik:
    image: traefik:v3.0
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - ./traefik.yml:/etc/traefik/traefik.yml:ro
    networks:
      - web

  postgres:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    networks:
      - backend

  identity:
    build: ./services/identity
    environment:
      - DATABASE_URL=postgresql://postgres:${DB_PASSWORD}@postgres:5432/identity
    depends_on:
      - postgres
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.identity.rule=Host(`auth.example.com`)"

  inventory:
    build: ./services/inventory
    environment:
      - DATABASE_URL=postgresql://postgres:${DB_PASSWORD}@postgres:5432/inventory
    depends_on:
      - postgres
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.inventory.rule=Host(`inventory.example.com`)"

  pos:
    build: ./services/pos
    environment:
      - DATABASE_URL=postgresql://postgres:${DB_PASSWORD}@postgres:5432/pos
      - INVENTORY_URL=http://inventory:8000/api/v1
    depends_on:
      - postgres
      - inventory
    networks:
      - web
      - backend
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.pos.rule=Host(`pos.example.com`)"

networks:
  web:
    external: true
  backend:
    internal: true

volumes:
  postgres_data:
```

### Step 4: Configure Traefik

```yaml
# traefik.yml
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
    network: web

certificatesResolvers:
  letsencrypt:
    acme:
      email: admin@example.com
      storage: /acme.json
      httpChallenge:
        entryPoint: web
```

### Step 5: Deploy

```bash
# Create network
docker network create web

# Start services
docker compose up -d

# Check status
docker compose ps

# View logs
docker compose logs -f
```

### Step 6: Configure DNS

Create A records:
- `auth.example.com` → VPS IP
- `inventory.example.com` → VPS IP
- `pos.example.com` → VPS IP

### Step 7: Verify

```bash
# Check health endpoints
curl https://auth.example.com/health
curl https://inventory.example.com/health
curl https://pos.example.com/health

# Check SSL certificate
openssl s_client -connect auth.example.com:443
```

---

## Scaling Strategies

### 1. Vertical Scaling (Scale Up)

Increase resources of a single instance:

```yaml
services:
  identity:
    deploy:
      resources:
        limits:
          cpus: '2'
          memory: 2G
```

**Use when**: Single service needs more power

### 2. Horizontal Scaling (Scale Out)

Run multiple instances of a service:

```yaml
services:
  identity:
    deploy:
      replicas: 3
```

**Use when**: Need to handle more requests

### 3. Database Scaling

**Read Replicas**:
```yaml
services:
  postgres-primary:
    image: postgres:16
    environment:
      POSTGRES_REPLICATION_MODE: master

  postgres-replica:
    image: postgres:16
    environment:
      POSTGRES_REPLICATION_MODE: replica
      POSTGRES_MASTER_HOST: postgres-primary
```

**Connection Pooling**:
```yaml
services:
  pgbouncer:
    image: pgbouncer/pgbouncer
    environment:
      DATABASES_HOST: postgres
      DATABASES_PORT: 5432
```

---

## Monitoring and Observability

### 1. Health Checks

```python
@app.get("/health")
async def health_check():
    return {
        "status": "healthy",
        "database": await check_db(),
        "redis": await check_redis()
    }
```

### 2. Metrics

```python
from prometheus_client import Counter, Histogram

request_count = Counter('http_requests_total', 'Total requests')
request_latency = Histogram('http_request_latency_seconds', 'Request latency')

@app.middleware("http")
async def track_requests(request: Request, call_next):
    start_time = time.time()
    response = await call_next(request)
    request_count.inc()
    request_latency.observe(time.time() - start_time)
    return response
```

### 3. Logging

```python
import logging

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)

logger = logging.getLogger(__name__)

@app.post("/api/v1/sales")
async def create_sale(sale: Sale):
    logger.info(f"Creating sale: {sale.id}")
    # ... process sale
    logger.info(f"Sale created successfully: {sale.id}")
```

### 4. Distributed Tracing

Use OpenTelemetry to trace requests across services:

```python
from opentelemetry import trace
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor

tracer = trace.get_tracer(__name__)

FastAPIInstrumentor.instrument_app(app)
```

---

## Security Best Practices

### 1. Network Isolation

```yaml
networks:
  web:
    # Public-facing
  backend:
    internal: true  # No internet access
  db:
    internal: only  # Database only
```

### 2. Secrets Management

**Never commit secrets to git**:

```bash
# .gitignore
.env
secrets/
*.key
*.pem
```

**Use environment variables or secret managers**:

```yaml
services:
  identity:
    environment:
      - JWT_SECRET=${JWT_SECRET}
    secrets:
      - jwt_secret

secrets:
  jwt_secret:
    file: ./secrets/jwt_secret.txt
```

### 3. Authentication

- Use JWT for service-to-service communication
- Implement rate limiting
- Use IP allowlists for admin endpoints
- Enable HTTPS only

### 4. Container Security

```yaml
services:
  identity:
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    read_only: true
```

---

## Common Pitfalls

### 1. Distributed Monolith

**Problem**: Services are tightly coupled and must be deployed together.

**Solution**: Ensure services can be deployed independently.

### 2. Chatty Services

**Problem**: Too many API calls between services causing latency.

**Solution**: Use batching, caching, or consider merging services.

### 3. Data Inconsistency

**Problem**: Data is duplicated across services and gets out of sync.

**Solution**: Use events for synchronization or accept eventual consistency.

### 4. Over-engineering

**Problem**: Microservices used when a monolith would suffice.

**Solution**: Start with a monolith, split when needed.

### 5. Ignoring Operations

**Problem**: Focus on development, ignore deployment complexity.

**Solution**: Plan deployment from the start, include ops in design.

---

## When to Use Microservices

**Use microservices when**:
- You have a large team (10+ developers)
- Services have different scaling requirements
- Services have different technology requirements
- You need independent deployment cycles
- You have the operational maturity to manage complexity

**Stick with monolith when**:
- You have a small team (<5 developers)
- You're building an MVP
- You don't have DevOps expertise
- The application is simple
- You need to move fast

---

## Migration Path: Monolith to Microservices

### Strangler Fig Pattern

Gradually replace the monolith with microservices:

```
┌─────────────────────────────────────┐
│         API Gateway                 │
└──────────┬──────────────────────────┘
           │
    ┌──────▼──────┐
    │   Monolith  │
    │  (shrinking)│
    └──────┬──────┘
           │
    ┌──────▼──────┐  ┌──────────┐
    │   Service 1 │  │Service 2 │
    │  (extracted)│  │(extracted)│
    └─────────────┘  └──────────┘
```

**Steps**:
1. Identify a bounded context to extract
2. Create new service with its own database
3. Implement API gateway routing
4. Migrate data
5. Switch traffic to new service
6. Remove old code from monolith
7. Repeat

---

## Summary

Microservices deployment involves:

1. **Architecture**: Loosely coupled, independently deployable services
2. **Communication**: Synchronous (HTTP) and asynchronous (events)
3. **Data**: Database per service, no shared databases
4. **Deployment**: Docker Compose for simple setups, Kubernetes for scale
5. **Security**: Network isolation, secrets management, authentication
6. **Observability**: Health checks, metrics, logging, tracing
7. **Trade-offs**: Increased complexity for flexibility and scalability

The Oryon Foods project demonstrates a production-ready microservices deployment with comprehensive hardening. Start with the simplified template, then add complexity as needed.
