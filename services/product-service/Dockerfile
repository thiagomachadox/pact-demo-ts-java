# =============================================================================
# product-service — the Java provider
# =============================================================================

# ---- build ------------------------------------------------------------------
FROM eclipse-temurin:21-jdk-jammy AS build
WORKDIR /build

# The wrapper first, on its own, so the Gradle distribution download is cached
# in its own layer and survives every source change.
COPY gradlew ./
COPY gradle ./gradle
RUN chmod +x ./gradlew && ./gradlew --version --no-daemon

# Then the build scripts, so third-party dependency resolution is cached too.
# The base image already provides JDK 21, so the toolchain resolves locally and
# nothing is downloaded from foojay here.
COPY settings.gradle.kts build.gradle.kts ./
RUN ./gradlew dependencies --no-daemon --configuration runtimeClasspath > /dev/null 2>&1 || true

COPY src ./src

# Tests are deliberately NOT run here. Contract verification needs a broker and
# a version number; baking it into `docker build` would either make image builds
# depend on network services or quietly skip verification. The pipeline runs
# tests as their own step — see the Makefile and the CI workflows.
RUN ./gradlew bootJar --no-daemon -x test

# ---- runtime ----------------------------------------------------------------
FROM eclipse-temurin:21-jre-jammy AS runtime
WORKDIR /app

RUN groupadd --system --gid 1001 spring \
    && useradd --system --uid 1001 --gid spring spring

COPY --from=build --chown=spring:spring /build/build/libs/product-service.jar ./product-service.jar

USER spring

ENV PORT=8080 \
    # Containers get a cgroup memory limit, not the host's RAM. Without this the
    # JVM sizes its heap off the wrong number and gets OOM-killed under load.
    JAVA_OPTS="-XX:MaxRAMPercentage=75 -XX:+UseContainerSupport"

EXPOSE 8080

HEALTHCHECK --interval=15s --timeout=3s --start-period=40s --retries=5 \
    CMD ["sh", "-c", "curl -fsS http://127.0.0.1:${PORT}/actuator/health/liveness || exit 1"]

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/product-service.jar"]
