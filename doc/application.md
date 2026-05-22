# Application

This document describes the business logic, backend architecture, and package structure of ServicePulse.

---

## Business Logic

ServicePulse allows users to register HTTP endpoints as *monitored targets*. Each target stores a name, URL, expected HTTP status code, target type, and optional description. Users can trigger a check against any target; the application issues an HTTP request to the target URL, records the actual response code, response time in milliseconds, and whether the check was successful (actual status matches expected). All check results are persisted and displayed on a dashboard, giving a running history of availability and response time for each target.

The two core domain objects are `MonitoredTarget` (the registered endpoint) and `CheckResult` (a single recorded check). The entity relationship is one-to-many: one target accumulates many check results over time.

---

## Backend

The application is a standard layered Spring Boot 3.3.5 application running on Java 21. Spring Data JPA with Hibernate manages persistence against PostgreSQL; the schema is created and updated automatically via `spring.jpa.hibernate.ddl-auto=update`. Bean Validation (`spring-boot-starter-validation`) enforces input constraints at the controller boundary. Lombok reduces boilerplate on domain classes.

Spring Cache with a Redis backend caches the results of `MonitoredTargetService.findAll()`, `MonitoredTargetService.findById()`, and `CheckService.findResultsForTarget()`. Cache entries are invalidated automatically when data is mutated (target created/deleted, check executed). This avoids repeated database reads on every dashboard load. Cache configuration is in `CacheConfig.java`.

The package structure under `be.kdg.servicepulse` is:

| Package | Contents | Responsibility |
|---|---|---|
| `business.domain` | `MonitoredTarget`, `CheckResult` | JPA entities and their fields |
| `business.enums` | `TargetType` | Enumeration of supported target categories |
| `business.services` | `MonitoredTargetService`, `CheckService` | Business logic: CRUD operations, check execution |
| `controller.api` | `MonitoredTargetApiController`, `CheckApiController`, `HealthController` | REST API endpoints (JSON) |
| `controller.mvc` | `DashboardController`, `MonitoredTargetMvcController` | Server-side rendered Thymeleaf views |
| `repository` | `MonitoredTargetRepository`, `CheckResultRepository` | Spring Data JPA repositories |
| `exceptions` | `ResourceNotFoundException`, `ApiExceptionHandler` | HTTP error mapping for the REST layer |
| `config` | `CacheConfig` | Redis cache configuration (TTL, JSON serialization) |

The `controller` package is split into `api` and `mvc` sub-packages to keep REST and view controllers separate: REST controllers return JSON and are consumed programmatically; MVC controllers return Thymeleaf template names and are consumed by a browser.

---

## Frontend

All HTML is rendered server-side by Thymeleaf. There is no separate frontend framework, build pipeline, or JavaScript bundler. Thymeleaf templates receive model data from the MVC controllers and produce complete HTML pages. This approach keeps the deployment self-contained (a single JAR with embedded templates) and removes the need for a separate static asset server.

---

## Tech Stack

| Layer | Technology | Version |
|---|---|---|
| Language | Java | 21 |
| Framework | Spring Boot | 3.3.5 |
| Web | Spring MVC (`spring-boot-starter-web`) | — |
| Templates | Thymeleaf (`spring-boot-starter-thymeleaf`) | — |
| Persistence | Spring Data JPA / Hibernate (`spring-boot-starter-data-jpa`) | — |
| Cache | Spring Cache + Redis (`spring-boot-starter-cache`, `spring-boot-starter-data-redis`) | Redis 7 |
| Validation | Bean Validation (`spring-boot-starter-validation`) | — |
| Database driver | PostgreSQL JDBC (`org.postgresql:postgresql`) | — |
| Boilerplate reduction | Lombok | — |
| Build tool | Maven (Maven Wrapper included) | 3.9 |
| Test database | H2 (in-memory, `test` scope) | — |
| Test framework | Spring Boot Test / JUnit 5 | — |

