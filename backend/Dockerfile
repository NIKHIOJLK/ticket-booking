# syntax=docker/dockerfile:1
# Multi-stage build: compile with the full JDK, ship only a JRE and the jar.
# Tests are not run here; CI runs them before any image is built.

# The official Maven image already contains Maven, so the build doesn't depend on
# the wrapper downloading it. Dependencies get their own layer, so editing code
# doesn't re-download them.
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml ./
RUN mvn -B -ntp -q dependency:go-offline
COPY src src
RUN mvn -B -ntp -q package -DskipTests && cp target/ticket-booking-*.jar /src/app.jar

FROM eclipse-temurin:21-jre
RUN groupadd --system app && useradd --system --gid app --home /app app \
    && mkdir -p /app/outbox && chown -R app:app /app
WORKDIR /app
COPY --from=build --chown=app:app /src/app.jar app.jar
USER app
EXPOSE 8080
# Size the heap from the container's memory limit; restart cleanly instead of limping on after an OOM.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
