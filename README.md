# ServicePulse Link Monitor

Simple Spring Boot application for monitoring HTTP targets (services/links) with PostgreSQL persistence, running in Docker Compose behind Caddy.

## Prerequisites

- Java 21
- Maven
- Docker + Docker Compose

## Local Run (without Docker)

1. Start PostgreSQL and set env vars:
   - `SPRING_DATASOURCE_URL`
   - `SPRING_DATASOURCE_USERNAME`
   - `SPRING_DATASOURCE_PASSWORD`
2. Run:
   - `mvn spring-boot:run`
3. Open:
   - `http://localhost:8080/`
   - `http://localhost:8080/api/health`

## Docker Compose Run

1. Build the jar:
   - `mvn clean package`
2. Start stack:
   - `docker compose up --build`
3. Open:
   - App: `http://localhost/`
   - API health: `http://localhost/api/health`
   - Adminer: `http://adminer.localhost/`

## Compose Services

- `pr_servicepulse_app` - Spring Boot app
- `pr_servicepulse_db` - PostgreSQL
- `pr_adminer` - Adminer
- `pr_caddy` - reverse proxy
