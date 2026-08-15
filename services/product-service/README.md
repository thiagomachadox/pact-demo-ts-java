# product-service — the Pact provider

A Spring Boot service serving a product catalogue. It is the **provider** in
this demo: it verifies contracts other people wrote.

At runtime it knows nothing about its consumers. The relationship only exists
in the build.

## Run it

```bash
./gradlew bootRun      # http://localhost:8080
```

| Endpoint | |
|---|---|
| `GET /products` | the catalogue, sorted by id (`[]` when empty, never `null`) |
| `GET /products/{id}` | one product, or 404 as an RFC 7807 problem document |
| `POST /products` | creates one; 201 with a relative `Location` |
| `GET /actuator/health/liveness` | Kubernetes liveness probe |
| `GET /actuator/health/readiness` | Kubernetes readiness probe |

The catalogue is in memory. A database would add a moving part that teaches
nothing about contract testing.

## Test tasks

| Task | What it does | Needs a broker? |
|---|---|---|
| `./gradlew test` | unit and API tests only | no |
| `./gradlew pactVerifyLocal` | verifies `../orders-web/pacts/` from disk | no |
| `./gradlew pactVerifyBroker` | fetches contracts from the broker, publishes results | yes |

They are kept apart with JUnit tags so each stage of a pipeline runs exactly
what it needs. `pactVerifyLocal` is the fast inner loop — run the consumer's
tests once, then re-run this on every change to see immediately whether you have
broken anyone.

## Files worth reading

| File | Why |
|---|---|
| `src/test/java/…/AbstractProviderContractTest.java` | the `@State` handlers — the heart of provider verification |
| `src/test/java/…/BrokerPactVerificationTest.java` | broker-driven verification and consumer version selectors |
| `src/test/java/…/LocalPactFilesVerificationTest.java` | the offline variant |
| `src/main/java/…/domain/Product.java` | why `price` is a `BigDecimal` and not a `double` |

## Configuration

`pactVerifyBroker` reads these from the environment (see `build.gradle.kts`):

| Variable | Default |
|---|---|
| `PACT_BROKER_BASE_URL` | `http://localhost:9292` |
| `PACT_BROKER_USERNAME` / `PACT_BROKER_PASSWORD` | `pact` / `pact` |
| `GIT_COMMIT` | `dev-local` — the version results are filed under |
| `GIT_BRANCH` | `main` |
| `PACT_PUBLISH_RESULTS` | `true` |

Publishing verification results from a laptop is a bad habit: the broker ends up
with a result for a version that exists nowhere. Let CI own it.

## Notes

- The Gradle **toolchain is pinned to JDK 21** and provisioned automatically, so
  whatever JDK you have on `PATH` does not matter.
- Pact is a **test-only** dependency. Contract verification is a build concern
  and must never ship in the image.
