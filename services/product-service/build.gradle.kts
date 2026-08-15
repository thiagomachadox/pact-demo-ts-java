plugins {
    java
    id("org.springframework.boot") version "3.5.16"
    id("io.spring.dependency-management") version "1.1.7"
}

group = "com.example"
version = System.getenv("APP_VERSION") ?: "1.0.0"

java {
    // Pinned rather than inherited from whatever JDK the learner happens to
    // have on PATH. Gradle provisions it automatically (see settings.gradle.kts).
    toolchain {
        languageVersion = JavaLanguageVersion.of(21)
    }
}

repositories {
    mavenCentral()
}

val pactVersion = "4.6.17"

dependencies {
    implementation("org.springframework.boot:spring-boot-starter-web")
    implementation("org.springframework.boot:spring-boot-starter-validation")
    implementation("org.springframework.boot:spring-boot-starter-actuator")

    testImplementation("org.springframework.boot:spring-boot-starter-test")

    // Pact provider verification. Only ever a test dependency: contract
    // verification is a build-time concern and must not ship in the image.
    testImplementation("au.com.dius.pact.provider:junit5:$pactVersion")
    testImplementation("au.com.dius.pact.provider:junit5spring:$pactVersion")

    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

/**
 * Three separate test tasks so each stage of the pipeline can run exactly what
 * it needs. Tags keep them from tripping over each other:
 *
 *   test               unit + slice tests. No Pact, no network, always runnable.
 *   pactVerifyLocal    replays the contract file the consumer wrote on disk.
 *                      Perfect for a fast local loop with no broker running.
 *   pactVerifyBroker   pulls contracts from the Pact Broker and publishes the
 *                      verification results back. This is what CI runs.
 */
tasks.named<Test>("test") {
    useJUnitPlatform {
        excludeTags("pact-local", "pact-broker")
    }
    testLogging { events("passed", "skipped", "failed") }
}

tasks.register<Test>("pactVerifyLocal") {
    group = "verification"
    description = "Verifies the pact files produced by the consumer's test run (no broker)."
    testClassesDirs = sourceSets["test"].output.classesDirs
    classpath = sourceSets["test"].runtimeClasspath

    useJUnitPlatform { includeTags("pact-local") }

    // Always re-run: the contract on disk changes without any Java source
    // changing, so Gradle's up-to-date check would happily skip the work.
    outputs.upToDateWhen { false }

    testLogging {
        events("passed", "skipped", "failed")
        showStandardStreams = true
    }
}

tasks.register<Test>("pactVerifyBroker") {
    group = "verification"
    description = "Verifies contracts from the Pact Broker and publishes the results."
    testClassesDirs = sourceSets["test"].output.classesDirs
    classpath = sourceSets["test"].runtimeClasspath

    useJUnitPlatform { includeTags("pact-broker") }
    outputs.upToDateWhen { false }

    // Everything Pact needs is passed as system properties, sourced from the
    // environment so the same build works locally and in CI.
    systemProperty("pactbroker.url", env("PACT_BROKER_BASE_URL", "http://localhost:9292"))
    systemProperty("pactbroker.auth.username", env("PACT_BROKER_USERNAME", "pact"))
    systemProperty("pactbroker.auth.password", env("PACT_BROKER_PASSWORD", "pact"))

    // The version the results are recorded against. In CI this is the git SHA,
    // which is what makes `can-i-deploy` able to answer questions about a
    // specific build rather than a vague "latest".
    systemProperty("pact.provider.version", env("GIT_COMMIT", "dev-local"))
    systemProperty("pact.provider.branch", env("GIT_BRANCH", "main"))
    systemProperty("pact.verifier.publishResults", env("PACT_PUBLISH_RESULTS", "true"))

    testLogging {
        events("passed", "skipped", "failed")
        showStandardStreams = true
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}

fun env(name: String, default: String): String =
    providers.environmentVariable(name).getOrElse(default)

tasks.named<org.springframework.boot.gradle.tasks.bundling.BootJar>("bootJar") {
    archiveFileName = "product-service.jar"
}
