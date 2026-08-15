plugins {
    // Lets Gradle download the JDK declared in the toolchain block if the
    // machine does not already have it. Learners should not have to install a
    // specific JDK by hand just to run the demo.
    id("org.gradle.toolchains.foojay-resolver-convention") version "1.0.0"
}

rootProject.name = "product-service"
