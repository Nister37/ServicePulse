# ServicePulse

Spring Boot application that monitors HTTP endpoints, stores check results, and displays a live dashboard — deployed with Docker Compose behind Caddy on GCP.

## Tech Stack

| Component | Technology |
|---|---|
| Backend | Java 21, Spring Boot 3.3.5 |
| Persistence | PostgreSQL 16, Spring Data JPA / Hibernate |
| Templates | Thymeleaf (server-side rendering) |
| Reverse proxy | Caddy 2.8 (automatic HTTPS via Let's Encrypt) |
| Container runtime | Docker Compose |
| Infrastructure | GCP Compute Engine (e2-micro, Ubuntu 24.04 LTS) |

## Quick Start (local)

**Prerequisites:** Docker 24+, Docker Compose v2.

```bash
git clone <repo-url>
cd pawel-ryfiak
docker compose up --build
```

| URL | Description |
|---|---|
| `https://pawel-ryfiak-infra3.mooo.com/` | Dashboard |
| `https://pawel-ryfiak-infra3.mooo.com/api/health` | Health endpoint |
| `https://adminer.pawel-ryfiak-infra3.mooo.com/` | Adminer database browser |

PostgreSQL is also reachable directly on `localhost:5433`.

The app reads credentials from a `.env` file in the project root.
Expected variables are documented in [doc/infrastructure.md](doc/infrastructure.md#environment-variables).

## Live Deployment

| URL | |
|---|---|
| `https://pawel-ryfiak-infra3.mooo.com` | Application |
| `https://adminer.pawel-ryfiak-infra3.mooo.com` | Adminer |

## Documentation

| File | Contents |
|---|---|
| [`SETUP.md`](SETUP.md) | Full setup guide: FreeDNS, GCP provisioning, cert acquisition, local evaluation |
| [`doc/infrastructure.md`](doc/infrastructure.md) | Architecture diagram, Docker Compose services, Caddy config, SSL/TLS, networking, volumes |
| [`doc/application.md`](doc/application.md) | Application architecture, package structure, tech stack detail |
