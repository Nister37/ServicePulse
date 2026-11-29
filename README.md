# ServicePulse

## Demonstration

[![Watch the ServicePulse walkthrough](doc/demo/servicepulse-demo-v3-thumbnail.png)](doc/demo/servicepulse-demo-v3.mp4)

[Watch the 2:29 demo](doc/demo/servicepulse-demo-v3.mp4) · [English captions](doc/demo/servicepulse-demo-v3.vtt)

Register a readiness endpoint, observe a real HTTP 503 from an isolated upstream, and confirm recovery with a fresh check. The dashboard shows the latest result while PostgreSQL preserves the history.

Spring Boot application that monitors HTTP endpoints, stores check results, and displays a live dashboard — deployed with Docker Compose behind Caddy on GCP.

## Tech Stack

| Component | Technology |
|---|---|
| Backend | Java 21, Spring Boot 3.3.5 |
| Persistence | PostgreSQL 16, Spring Data JPA / Hibernate |
| Cache | Redis 7 (Spring Cache) |
| Templates | Thymeleaf (server-side rendering) |
| Reverse proxy | Caddy 2.8 (automatic HTTPS via Let's Encrypt) |
| Container runtime | Docker Compose |
| Infrastructure | GCP Compute Engine (e2-small, Ubuntu 24.04 LTS) |

## Quick Start (local)

**Prerequisites:** Docker 24+, Docker Compose v2.

```bash
git clone <repo-url>
cd pawel-ryfiak
cp .env.example .env        # copy credentials — defaults work out of the box
docker compose up --build
```

Before opening the URLs, confirm the domains resolve to your machine:

```bash
nslookup pawel-ryfiak-infra3.mooo.com   # must return 127.0.0.1
```

If DNS still points to a GCP VM, run `./infra/destroy.sh` first (see [SETUP.md](SETUP.md)).

| URL | Description |
|---|---|
| `https://pawel-ryfiak-infra3.mooo.com/` | Dashboard |
| `https://pawel-ryfiak-infra3.mooo.com/api/health` | Health endpoint |
| `https://adminer.pawel-ryfiak-infra3.mooo.com/` | Adminer database browser |

PostgreSQL is also reachable directly on `localhost:5433`.

TLS certificates are committed to the repository in `./caddy/data/` and are loaded by Caddy on start — no certificate request is needed for local evaluation. See [doc/infrastructure.md — SSL/TLS](doc/infrastructure.md#ssltls) for how the certificate was obtained.

## Live Deployment

The same URLs work both on GCP (when the VM is running) and locally (when DNS resolves to `127.0.0.1` — the default resting state). Deploy to GCP with `./infra/deploy.sh`; see [SETUP.md](SETUP.md) for the full workflow.

| URL | |
|---|---|
| `https://pawel-ryfiak-infra3.mooo.com` | Application |
| `https://adminer.pawel-ryfiak-infra3.mooo.com` | Adminer |

## CI

GitLab CI runs on every push: compiles the project, executes all tests, and publishes Surefire reports as a pipeline artifact. See `.gitlab-ci.yml`.

## Documentation

| File | Contents |
|---|---|
| [`SETUP.md`](SETUP.md) | Full setup guide: FreeDNS, GCP provisioning, cert acquisition, local evaluation |
| [`doc/infrastructure.md`](doc/infrastructure.md) | Architecture diagram, Docker Compose services, Caddy config, SSL/TLS, networking, volumes |
| [`doc/application.md`](doc/application.md) | Application architecture, package structure, tech stack detail |

## Development Notes

The commit history is longer than expected for a project of this size. The extra commits are the result of attempting — and ultimately abandoning — the optional extra requirement of internal TLS between Caddy and the Spring Boot container. A self-signed keystore was committed, hit CRLF corruption on Windows, and the resulting `tls: illegal parameter` error proved too fragile to fix reliably. The requirement was dropped; TLS is terminated exclusively at Caddy (valid Let's Encrypt certificate), which satisfies all mandatory SSL/TLS requirements. The follow-up commits clean up the SSL artefacts and fix deployment script issues that surfaced during that work.

