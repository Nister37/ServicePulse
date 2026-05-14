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
# Only the JRE and the packaged JAR — no source, no Maven, no test dependencies
FROM eclipse-temurin:21-jre AS runtime

WORKDIR /app

COPY --from=builder /app/target/servicepulse-0.0.1-SNAPSHOT.jar app.jar

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]
