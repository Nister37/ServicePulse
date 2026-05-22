# Infrastructure

This document describes every layer of the ServicePulse deployment stack: containers, networking, TLS, DNS, and the GCP provisioning scripts.

---

## Overview

ServicePulse runs as a five-container Docker Compose stack managed by a single `docker-compose.yml`. Caddy sits at the edge, terminates TLS, and routes traffic by hostname to the Spring Boot application or to Adminer. PostgreSQL stores all persistent data. Redis serves as a cache layer for frequently read data. In production the stack runs on a GCP Compute Engine VM; locally it runs identically — Caddy serves HTTPS using the Let's Encrypt certificates pre-downloaded from the VM and committed to the repository in `./caddy/data/`.

Component choices:

- **Caddy** — chosen for zero-configuration automatic HTTPS via Let's Encrypt and simple host-routing syntax. No manual certificate management is required.
- **PostgreSQL 16** — LTS release with a stable Docker image; Spring Boot connects via the official JDBC driver.
- **Redis 7** — in-memory cache for monitored targets and check results; avoids repeated DB reads on every dashboard load.
- **Adminer** — lightweight single-file DB browser; no dedicated backend required.
- **GCP e2-small** — 0.5 vCPU (burstable), 2 GB RAM; provides enough headroom for Spring Boot, PostgreSQL, Redis, Caddy, and Adminer to run comfortably side by side.

---

## Architecture Diagram

```mermaid
graph LR
    Browser(["Browser"])

    subgraph pr_network ["Docker network: pr_network"]
        Caddy["pr_caddy\nCaddy 2.8\n:80, :443"]
        App["pr_servicepulse_app\nSpring Boot\n:8080 (HTTP)"]
        Adminer["pr_adminer\nAdminer\n:8080"]
        DB[("pr_servicepulse_db\nPostgreSQL 16")]
        Cache[("pr_redis\nRedis 7")]
    end

    Browser -->|"HTTPS :443"| Caddy
    Caddy -->|"HTTP :8080"| App
    Caddy -->|"HTTP :8080"| Adminer
    App -->|"JDBC :5432"| DB
    App -->|"cache read/write"| Cache
    Adminer -->|"JDBC :5432"| DB
```

---

## Docker Compose Services

All services are defined in `docker-compose.yml` at the project root.

| Service | Image | Role | Host ports | Volumes |
|---|---|---|---|---|
| `pr_caddy` | `caddy:2.8` | Reverse proxy, TLS termination | `80`, `443` | `./Caddyfile`, `./caddy/data`, `./caddy/config` |
| `pr_servicepulse_app` | Built from `./Dockerfile` | Spring Boot application | None (internal `:8080`) | — |
| `pr_servicepulse_db` | `postgres:16` | Relational database | `5433 → 5432` | `pr_servicepulse_db_data` |
| `pr_redis` | `redis:7-alpine` | In-memory cache (Spring Cache) | None (internal `:6379`) | — |
| `pr_adminer` | `adminer:latest` | Database browser UI | None (internal `:8080`) | — |

`pr_servicepulse_app` and `pr_adminer` have no published host ports; they are only reachable through Caddy on the Docker network.

Adminer has no credentials of its own — it is a UI that connects directly to PostgreSQL. When logging in, use the PostgreSQL credentials defined in `.env`:

| Field | Value |
|---|---|
| System | PostgreSQL |
| Server | `pr_servicepulse_db` |
| Username | `POSTGRES_USER` from `.env` |
| Password | `POSTGRES_PASSWORD` from `.env` |
| Database | `POSTGRES_DB` from `.env` |

---

## Networking

All containers are attached to a single user-defined bridge network named `pr_network`. Because Docker's embedded DNS resolver resolves container names within a user-defined network, Caddy can address upstream services by their container names (`pr_servicepulse_app`, `pr_adminer`, `pr_servicepulse_db`) without any manual IP configuration.

Host-based routing is implemented in the Caddyfile: Caddy inspects the `Host` header of each incoming request and forwards it to the matching upstream container. The two hostnames (`pawel-ryfiak-infra3.mooo.com` and `adminer.pawel-ryfiak-infra3.mooo.com`) map to different containers within the same `pr_network`.

PostgreSQL is published on host port `5433` (not the default `5432`) to avoid conflicts with any locally installed PostgreSQL instance.

---

## Volumes

| Volume | Mount point | Purpose |
|---|---|---|
| `pr_servicepulse_db_data` | `/var/lib/postgresql/data` | Persists the PostgreSQL data directory across container restarts and rebuilds |
| `./caddy/data` | `/data` | Caddy stores obtained TLS certificates and ACME account keys here |
| `./caddy/config` | `/config` | Caddy runtime configuration cache |

`pr_servicepulse_db_data` is a named Docker volume so its lifetime is independent of the container. Deleting the container does not delete the data. The `caddy/data` and `caddy/config` directories are bind-mounted to make the certificates available outside the container (needed for local evaluation — see [SSL/TLS](#ssltls)).

---

## Environment Variables

The `.env` file at the project root supplies these variables to `docker-compose.yml`. The values shown are the defaults used by `infra/deploy.sh`.

| Variable | Used by | Description | Example value |
|---|---|---|---|
| `SPRING_DATASOURCE_URL` | `pr_servicepulse_app` | Full JDBC URL for the Spring Boot data source | `jdbc:postgresql://pr_servicepulse_db:5432/servicepulse` |
| `SPRING_DATASOURCE_USERNAME` | `pr_servicepulse_app` | PostgreSQL username for the application | `servicepulse` |
| `SPRING_DATASOURCE_PASSWORD` | `pr_servicepulse_app` | PostgreSQL password for the application | `servicepulse_password` |
| `POSTGRES_DB` | `pr_servicepulse_db` | Database name created on first start | `servicepulse` |
| `POSTGRES_USER` | `pr_servicepulse_db` | Superuser/admin username for the PostgreSQL container | `servicepulse` |
| `POSTGRES_PASSWORD` | `pr_servicepulse_db` | Superuser password for the PostgreSQL container | `servicepulse_password` |

`application.properties` provides fallback defaults for `SPRING_DATASOURCE_*` so the app can start without a `.env` file when a local PostgreSQL is already running on port `5433`.

---

## Multi-Stage Docker Build

The `Dockerfile` uses two stages to produce a minimal, reproducible runtime image.

```mermaid
graph LR
    subgraph builder ["Stage 1: builder (maven:3.9-eclipse-temurin-21)"]
        POM["pom.xml"] --> Deps["mvn dependency:go-offline\ndependencies cached as layer"]
        Deps --> SRC["src/"]
        SRC --> PKG["mvn package\ncompile + test + JAR"]
    end
    subgraph runtime ["Stage 2: runtime (gcr.io/distroless/java21-debian12)"]
        JAR["app.jar"]
    end
    PKG -->|"COPY --from=builder"| JAR
```

Key Dockerfile structure:

```dockerfile
# Stage 1 — build and test
FROM maven:3.9-eclipse-temurin-21 AS builder

WORKDIR /app

# pom.xml is copied before the source so this layer is cached until pom.xml changes.
# mvn dependency:go-offline pre-downloads all dependencies into the image layer.
COPY pom.xml .
RUN mvn dependency:go-offline -q

COPY src/ src/
RUN mvn package          # compiles, runs all tests, and produces the fat JAR

# Stage 2 — runtime
# gcr.io/distroless/java21-debian12 contains only the JRE — no shell, no package manager.
FROM gcr.io/distroless/java21-debian12 AS runtime

WORKDIR /app
COPY --from=builder /app/target/servicepulse-0.0.1-SNAPSHOT.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
```

**Why two stages matter:**

- The `builder` image contains the full Maven toolchain, source code, and test dependencies — roughly 700 MB. None of this reaches production.
- The `runtime` image is built on `gcr.io/distroless/java21-debian12`: no shell, no package manager, no OS utilities. Only the JRE and the application JAR are present, reducing the image to approximately 200 MB and eliminating an entire class of container escape and supply chain attacks.
- The dependency layer cache means repeated builds skip the `mvn dependency:go-offline` step unless `pom.xml` changes, significantly speeding up the local development cycle.

---

## Reverse Proxy (Caddy)

Caddy 2.8 handles all inbound traffic. The full configuration is in `Caddyfile` at the project root:

```caddyfile
pawel-ryfiak-infra3.mooo.com {
    reverse_proxy pr_servicepulse_app:8080
}

adminer.pawel-ryfiak-infra3.mooo.com {
    reverse_proxy pr_adminer:8080
}
```

Each `{ }` block is a *site block* bound to one hostname. When Caddy receives a request it matches the `Host` header against site blocks and forwards the request to the declared upstream. The upstream addresses use Docker container names, which are resolvable inside `pr_network`.

Caddy performs automatic HTTPS for any site block whose hostname is a publicly reachable domain: it provisions and renews a Let's Encrypt certificate with no additional configuration. HTTP traffic is automatically redirected to HTTPS.

Caddy's certificate data and ACME account state are persisted under `./caddy/data` (bind-mounted into the container at `/data`). This allows the certificate to survive container restarts and to be copied to another machine for local evaluation.

---

## TLS Termination

TLS is terminated at Caddy for all external traffic. The Spring Boot container serves plain HTTP on port 8080 within the Docker network; traffic never leaves `pr_network` unencrypted from an external perspective because all inbound connections arrive through Caddy over HTTPS.

```
Browser ──HTTPS──▶ Caddy ──HTTP──▶ pr_servicepulse_app:8080
                         ──HTTP──▶ pr_adminer:8080
```

Caddy performs automatic HTTPS for any site block whose hostname is a publicly reachable domain: it provisions and renews a Let's Encrypt certificate with no additional configuration. HTTP traffic on port 80 is automatically redirected to HTTPS on port 443.

---

## SSL/TLS

### How certificate issuance works

TLS certificates prove to a browser that a domain is owned by the entity serving it. A Certificate Authority (Let's Encrypt in this project) issues certificates only after the requester proves domain control. Caddy automates this process using the **ACME HTTP-01 challenge**:

1. Caddy asks Let's Encrypt for a certificate for `pawel-ryfiak-infra3.mooo.com`.
2. Let's Encrypt generates a random token and tells Caddy: "serve this token at `http://that-domain/.well-known/acme-challenge/<token>`".
3. Let's Encrypt looks up the DNS A record for the domain, connects to that IP on **port 80**, and fetches the token.
4. If the token matches, Let's Encrypt signs and returns the certificate.

This means the domain must resolve to the **actual VM IP** and port 80 must be publicly reachable at the time of issuance. The `deploy.sh` script updates FreeDNS to the VM IP before starting Caddy, satisfying both requirements.

### How TLS termination works

"TLS termination" means Caddy is the single point where the browser's encrypted connection is decrypted. Browsers connect to Caddy on port 443 over HTTPS using the Let's Encrypt certificate. Caddy then forwards requests to the Spring Boot container over plain HTTP on the internal Docker network (port 8080). The internal leg never leaves the isolated `pr_network` bridge, so this is acceptable from a security standpoint.

### Local evaluation

Certificates are domain-bound, not IP-bound. The certificate for `pawel-ryfiak-infra3.mooo.com` is valid regardless of which machine presents it. After deployment, `deploy.sh` downloads the certificate files from the VM to `./caddy/data/`. When FreeDNS is pointed back to `127.0.0.1` and the local stack starts, Caddy loads the same files and serves HTTPS locally without any re-issuance.

### Sequence diagram — certificate issuance

```mermaid
sequenceDiagram
    participant Caddy
    participant LE as Let's Encrypt
    participant DNS as FreeDNS

    Caddy->>LE: Request certificate for domain
    LE->>DNS: Lookup A record for domain
    DNS-->>LE: Returns GCP VM IP
    LE->>Caddy: Place token at /.well-known/acme-challenge/
    LE->>Caddy: HTTP GET token (port 80)
    Caddy-->>LE: Token served correctly
    LE-->>Caddy: Signed certificate issued
    Note over Caddy: Certificate stored in ./caddy/data/
    Note over DNS: A records updated to 127.0.0.1
    Note over Caddy: Local stack loads same certificate
```

**Requirement:** Both DNS A records must resolve to the VM's public IP at the time of certificate issuance. Port 80 must be publicly reachable (the GCP firewall rule `pr-allow-http-https` opens both 80 and 443).

### State diagram — DNS switching

```mermaid
graph LR
    subgraph deploy ["GCP Deployment"]
        DNS1["FreeDNS A record\n→ GCP VM IP"] --> VM["GCP VM\nCaddy obtains cert\nfrom Let's Encrypt"]
        VM -->|"deploy.sh downloads cert"| Local1["./caddy/data/ (local)"]
    end
    subgraph eval ["Local Evaluation"]
        DNS2["FreeDNS A record\n→ 127.0.0.1"] --> Local2["localhost\nCaddy loads\npre-downloaded cert"]
    end
    Local1 -.->|"same cert files"| Local2
```

---

## Caching (Redis)

Spring Cache is backed by Redis (`pr_redis`, `redis:7-alpine`). The cache layer sits in front of the service methods that serve repeated read operations, reducing database load on every dashboard refresh.

| Cache name | Cached by | Key | Evicted by |
|---|---|---|---|
| `targets` | `MonitoredTargetService.findAll()` | `all` | `create()`, `delete()` |
| `targets` | `MonitoredTargetService.findById(id)` | target id | `create()`, `delete()` |
| `checkResults` | `CheckService.findResultsForTarget(id)` | target id | `checkTarget(id)`, `checkAllTargets()`, `delete(id)` |

All cached values expire after **60 seconds** regardless of eviction, providing a safety net against stale data. Values are serialized as JSON using a dedicated `ObjectMapper` with `JavaTimeModule` (for `LocalDateTime`) and default typing (for polymorphic deserialization). The configuration is in `CacheConfig.java`.

Redis has no authentication in this deployment — it is not exposed on any host port and is reachable only within `pr_network`. For a production grade deployment, enable `requirepass` in the Redis configuration and supply the password via an environment variable.

---

## DNS and FreeDNS

FreeDNS (freedns.afraid.org) provides the `mooo.com` subdomains used by this project. The operational setup steps and screenshots live in [SETUP.md](../SETUP.md#2-register-freedns-subdomains) so this document can stay focused on infrastructure behavior.

| Hostname | Record type | Local target | Deployment target |
|---|---|---|---|
| `pawel-ryfiak-infra3.mooo.com` | A | `127.0.0.1` | GCP VM public IP |
| `adminer.pawel-ryfiak-infra3.mooo.com` | A | `127.0.0.1` | GCP VM public IP |

### Dynamic update tokens

FreeDNS issues one dynamic update token per DNS record. Because this project has **two** subdomains, **two tokens** are required — one for the app record and one for the Adminer record. Both must be supplied as a comma-separated value in `FREEDNS_UPDATE_TOKENS` (in `.env` or as an exported variable):

```dotenv
FREEDNS_UPDATE_TOKENS=token-for-app-subdomain,token-for-adminer-subdomain
```

The deployment scripts iterate over all supplied tokens and call the FreeDNS update URL for each one. If only one token is configured, the scripts will emit a warning and only one record will be updated — leaving the other subdomain pointing at the wrong IP until corrected manually.

Tokens are found at freedns.afraid.org → **Dynamic DNS**. The token is the value between `update.php?` and `&address=` in the update URL for each record.

Treat FreeDNS tokens as DNS credentials. Rotate them in FreeDNS if they are exposed or shared, then update `FREEDNS_UPDATE_TOKENS`. For public repos or long-lived deployments, always supply tokens through `.env` rather than committing them into scripts.

Pointing DNS back to `127.0.0.1` after certificate issuance allows a local browser to reach the local stack through the production hostnames while Caddy serves the certificate downloaded from GCP.

---

## GCP Provisioning Scripts

GCP deployment is automated by `infra/deploy.sh`, and teardown is automated by `infra/destroy.sh`. Command-by-command usage lives in [SETUP.md](../SETUP.md#4-deploy-to-gcp); this section documents the script contract and infrastructure effects.

Both scripts source `.env` from the project root automatically using a CRLF-safe method (`source <(sed 's/\r//' .env)`) — `.env` files edited on Windows often have carriage returns that cause variables to appear unset if sourced directly. All variables below can be set in `.env` instead of exported manually.

| Variable | Default | Description |
|---|---|---|
| `GCP_PROJECT_ID` | *(required — set in `.env`)* | GCP project ID |
| `GCP_ZONE` | `europe-west1-b` | Compute Engine zone (Belgium) |
| `VM_NAME` | `pr-servicepulse-vm` | Name of the VM instance |
| `FREEDNS_UPDATE_TOKENS` | configured in script | FreeDNS dynamic update token(s) copied from the Dynamic DNS page, comma or space separated |

**What the script does, in order:**

1. **Check prerequisites** — verifies `gcloud` is installed and the active account is authenticated.
2. **Configure project** — sets the active GCP project and enables the Compute Engine API.
3. **Create firewall rule** (`pr-allow-http-https`) — opens TCP ports 80 and 443 for inbound traffic. Skipped if the rule already exists.
4. **Create VM** — provisions an `e2-small` instance on Ubuntu 24.04 LTS with a 10 GB boot disk and the `pr-http-https` network tag. Skipped if the VM already exists. Waits for SSH to become available.
5. **Update FreeDNS** — reads the VM public IP and calls the FreeDNS dynamic update URL.
6. **Install Docker** — runs `curl -fsSL https://get.docker.com | sh` on the VM. Skipped if Docker is already installed.
7. **Upload project** — creates a `.tar.gz` archive of the project (excluding `.git`, `target`, `.idea`, and `notes`), uploads it via `gcloud compute scp`, and extracts it on the VM.
8. **Write `.env`** — writes the database credentials directly on the VM to avoid Windows CRLF issues.
9. **Start stack** — runs `sudo docker compose down --remove-orphans && sudo docker compose up --build -d` on the VM.
10. **Wait for TLS certificate** — polls `docker logs pr_caddy` for confirmation that the certificate was obtained or loaded from storage (max 5 minutes). Surfaces DNS errors early if the A records are not yet pointing to the VM IP.
11. **Download certificate data** — copies `./caddy/data/caddy` from the VM to the local `./caddy/data/` directory, fixing file ownership before transfer.
12. **Print summary** — outputs the VM's external IP and the live application URLs.

`infra/destroy.sh` deletes the VM, optionally deletes the firewall rule with `--with-firewall`, points FreeDNS back to `127.0.0.1`, and leaves local `./caddy/data/` certificates untouched.

---

## Local Development

To run the application locally without Docker, a PostgreSQL instance must be available on `localhost:5433`.

Set the following environment variables (or rely on the defaults in `application.properties`):

```bash
export SPRING_DATASOURCE_URL=jdbc:postgresql://localhost:5433/servicepulse
export SPRING_DATASOURCE_USERNAME=servicepulse
export SPRING_DATASOURCE_PASSWORD=servicepulse_password
```

Run the application:

```bash
# Windows PowerShell
.\mvnw.cmd spring-boot:run

# Linux / macOS
./mvnw spring-boot:run
```

The application is available at `http://localhost:8080/`.

Test commands are listed in [SETUP.md](../SETUP.md#7-running-tests). Tests use an in-memory H2 database and do not require a running PostgreSQL instance.






