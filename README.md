# ServicePulse Link Monitor

Simple Spring Boot application for monitoring HTTP targets (services/links) with PostgreSQL persistence, running in Docker Compose behind Caddy.

## Prerequisites

- Java 21
- Docker + Docker Compose

## Local Run (without Docker)

1. Start PostgreSQL and set env vars:
   - `SPRING_DATASOURCE_URL`
   - `SPRING_DATASOURCE_USERNAME`
   - `SPRING_DATASOURCE_PASSWORD`
2. Run:
   - Windows PowerShell: `.\mvnw.cmd spring-boot:run`
   - Linux/macOS: `./mvnw spring-boot:run`
3. Open:
   - `http://localhost:8080/`
   - `http://localhost:8080/api/health`

## Docker Compose Run

1. Build the jar:
   - Windows PowerShell: `.\mvnw.cmd clean package`
   - Linux/macOS: `./mvnw clean package`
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

## Entity Diagram (Mermaid)

```mermaid
erDiagram
    MONITORED_TARGET ||--o{ CHECK_RESULT : has

    MONITORED_TARGET {
        bigint id PK
        string name
        string url
        string target_type
        int expected_status_code
        string description
        datetime created_at
    }

    CHECK_RESULT {
        bigint id PK
        bigint target_id FK
        int actual_status_code
        bigint response_time_ms
        boolean success
        string error_message
        datetime checked_at
    }
```
