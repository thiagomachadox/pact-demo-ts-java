package com.example.products;

import au.com.dius.pact.provider.junitsupport.Provider;
import au.com.dius.pact.provider.junitsupport.loader.PactFolder;
import org.junit.jupiter.api.Tag;

/**
 * Verifies the contract straight off the consumer's disk — no broker, no
 * network, no credentials.
 *
 * <p>This is the fast inner loop. A provider developer can pull the repo, run
 * the consumer's tests once, and then re-run this on every change to see
 * immediately whether they have broken anyone.
 *
 * <pre>
 *   cd services/orders-web     &amp;&amp; bun test
 *   cd services/product-service &amp;&amp; ./gradlew pactVerifyLocal
 * </pre>
 *
 * <p>What it cannot tell you is whether you have broken a consumer version
 * that is <em>actually deployed somewhere</em>. Only the broker knows that,
 * which is why {@link BrokerPactVerificationTest} exists.
 */
@Provider("product-service")
@PactFolder("../orders-web/pacts")
@Tag("pact-local")
class LocalPactFilesVerificationTest extends AbstractProviderContractTest {
}
