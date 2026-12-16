# syntax=docker/dockerfile:1
# Multi-stage build: compile with the full JDK, ship only a JRE and the jar.
# Tests are not run here; CI runs them before any image is built.

FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY .mvn .mvn
COPY mvnw pom.xml ./
RUN chmod +x mvnw && ./mvnw -B -ntp -q dependency:resolve
COPY src src
RUN ./mvnw -B -ntp -q package -DskipTests && cp target/ticket-booking-*.jar /src/app.jar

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
