# Stage 1 — build and test
# Uses the official Maven image so no mvnw wrapper is needed inside Docker
FROM maven:3.9-eclipse-temurin-21 AS builder

WORKDIR /app

# Copy dependency descriptor first so this layer is cached until pom.xml changes
COPY pom.xml .
RUN mvn dependency:go-offline -q

# Copy source and run full build including unit and integration tests
COPY src/ src/
RUN mvn package

# Stage 2 — runtime
# gcr.io/distroless/java21-debian12 contains only the JRE and its runtime dependencies.
# No shell, no package manager, no OS utilities — minimal attack surface and smaller image.
FROM gcr.io/distroless/java21-debian12 AS runtime

WORKDIR /app

COPY --from=builder /app/target/servicepulse-0.0.1-SNAPSHOT.jar app.jar

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]
