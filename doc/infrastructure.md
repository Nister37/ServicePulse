# Infrastructure

This document describes every layer of the ServicePulse deployment stack: containers, networking, TLS, DNS, and the GCP provisioning scripts.

---

## Overview

ServicePulse runs as a four-container Docker Compose stack managed by a single `docker-compose.yml`. Caddy sits at the edge, terminates TLS, and routes traffic by hostname to the Spring Boot application or to Adminer. PostgreSQL stores all persistent data. In production the stack runs on a GCP Compute Engine VM; locally it runs identically except that Caddy serves over plain HTTP on port 80 using pre-downloaded certificates for the production domain.

Component choices:

- **Caddy** — chosen for zero-configuration automatic HTTPS via Let's Encrypt and simple host-routing syntax. No manual certificate management is required.
- **PostgreSQL 16** — LTS release with a stable Docker image; Spring Boot connects via the official JDBC driver.
- **Adminer** — lightweight single-file DB browser; no dedicated backend required.
- **GCP e2-micro** — smallest billable Compute Engine size; sufficient for a monitoring-only workload.

---

## Architecture Diagram

```mermaid
graph LR
    Browser(["Browser"])

    subgraph pr_network ["Docker network: pr_network"]
        Caddy["pr_caddy\nCaddy 2.8\n:80, :443"]
        App["pr_servicepulse_app\nSpring Boot\n:8080"]
        Adminer["pr_adminer\nAdminer\n:8080"]
        DB[("pr_servicepulse_db\nPostgreSQL 16")]
    end

    Browser -->|"HTTPS :443"| Caddy
    Caddy -->|"pawel-ryfiak-infra3.mooo.com"| App
    Caddy -->|"adminer.pawel-ryfiak-infra3.mooo.com"| Adminer
    App -->|"JDBC :5432"| DB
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
    subgraph runtime ["Stage 2: runtime (eclipse-temurin:21-jre)"]
        JAR["app.jar"]
    end
    PKG -->|"COPY --from=builder"| JAR
```

The `Dockerfile` uses two stages to produce a minimal, reproducible runtime image.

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
# Only the JRE and the packaged JAR are included.
FROM eclipse-temurin:21-jre AS runtime

WORKDIR /app
COPY --from=builder /app/target/servicepulse-0.0.1-SNAPSHOT.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
```

**Why two stages matter:**

- The `builder` image contains the full Maven toolchain, source code, and test dependencies — roughly 700 MB. None of this reaches production.
- The `runtime` image contains only the JRE and the compiled JAR, which is approximately 250 MB. A smaller image reduces pull time, attack surface, and storage cost.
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

## SSL/TLS

Caddy uses the **ACME HTTP-01 challenge** to obtain a certificate from Let's Encrypt.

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

**Local evaluation workflow:**

Because Let's Encrypt certificates are domain-bound, the certificate obtained on GCP is fully valid for `pawel-ryfiak-infra3.mooo.com` regardless of where it is presented — including `localhost`. The `infra/deploy.sh` script downloads the certificate data from the VM to `./caddy/data/` after a successful deployment. When both DNS records are then pointed back to `127.0.0.1` and the local stack is started with `docker compose up`, Caddy loads the existing certificate from the bind-mounted `./caddy/data` directory and serves HTTPS locally without re-issuing.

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

## FreeDNS Setup

FreeDNS (freedns.afraid.org) provides the `mooo.com` subdomain used by this project. Two A records are required: one for the application and one for Adminer.

![FreeDNS subdomain setup](freedns.gif)

**Step-by-step:**

1. Create a free account at [freedns.afraid.org](https://freedns.afraid.org).
2. Navigate to **Subdomains** and select **Add**.
3. Create the first A record:
   - **Type:** A
   - **Subdomain:** `pawel-ryfiak-infra3`
   - **Domain:** `mooo.com`
   - **Destination:** GCP VM external IP (obtain from `gcloud compute instances describe`)
4. Create the second A record with the same IP:
   - **Subdomain:** `adminer.pawel-ryfiak-infra3`
   - **Domain:** `mooo.com`
   - **Destination:** GCP VM external IP
5. Run `infra/deploy.sh`. The script waits for Caddy to confirm certificate issuance, then copies the certificate data to `./caddy/data/`.
6. After the deployment completes successfully, update both A records:
   - **Destination:** `127.0.0.1`
7. Run `docker compose up --build` locally. Caddy reads the downloaded certificate and serves HTTPS at `https://pawel-ryfiak-infra3.mooo.com` resolving to your local machine.

**Why switch back to `127.0.0.1`:** The certificate was already issued and is valid for the domain name. Pointing the DNS to `127.0.0.1` allows a local browser to reach the locally running stack at the production domain without the GCP VM needing to stay online.

---

## GCP Deployment

The deployment is fully automated by `infra/deploy.sh`. Run it from the project root:

```bash
export GCP_PROJECT_ID=your-gcp-project-id
./infra/deploy.sh
```

Optional overrides:

| Variable | Default | Description |
|---|---|---|
| `GCP_PROJECT_ID` | *(required)* | GCP project ID |
| `GCP_ZONE` | `europe-west1-b` | Compute Engine zone (Belgium) |
| `VM_NAME` | `pr-servicepulse-vm` | Name of the VM instance |

**What the script does, in order:**

1. **Check prerequisites** — verifies `gcloud` is installed and the active account is authenticated.
2. **Configure project** — sets the active GCP project and enables the Compute Engine API.
3. **Create firewall rule** (`pr-allow-http-https`) — opens TCP ports 80 and 443 for inbound traffic. Skipped if the rule already exists.
4. **Create VM** — provisions an `e2-micro` instance on Ubuntu 24.04 LTS with a 10 GB boot disk and the `pr-http-https` network tag. Skipped if the VM already exists. Waits for SSH to become available.
5. **Install Docker** — runs `curl -fsSL https://get.docker.com | sh` on the VM. Skipped if Docker is already installed.
6. **Upload project** — creates a `.tar.gz` archive of the project (excluding `.git`, `target`, `.idea`, and `notes`), uploads it via `gcloud compute scp`, and extracts it on the VM.
7. **Write `.env`** — writes the database credentials directly on the VM to avoid Windows CRLF issues.
8. **Start stack** — runs `sudo docker compose down --remove-orphans && sudo docker compose up --build -d` on the VM.
9. **Wait for TLS certificate** — polls `docker logs pr_caddy` for confirmation that the certificate was obtained (max 2 minutes). Surfaces DNS errors early if the A records are not yet pointing to the VM IP.
10. **Download certificate data** — copies `./caddy/data/caddy` from the VM to the local `./caddy/data/` directory, fixing file ownership before transfer.
11. **Print summary** — outputs the VM's external IP and the live application URLs.

**Teardown:**

```bash
export GCP_PROJECT_ID=your-gcp-project-id
./infra/destroy.sh                  # deletes the VM only
./infra/destroy.sh --with-firewall  # deletes the VM and the firewall rule
```

Local `./caddy/data/` certificates are not touched by `destroy.sh`.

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

To run tests:

```bash
.\mvnw.cmd test       # Windows
./mvnw test           # Linux / macOS
```

Tests use an in-memory H2 database (declared as a `test` scope dependency in `pom.xml`) and do not require a running PostgreSQL instance.






