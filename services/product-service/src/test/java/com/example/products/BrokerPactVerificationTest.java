package com.example.products;

import au.com.dius.pact.provider.junitsupport.Provider;
import au.com.dius.pact.provider.junitsupport.loader.PactBroker;
import au.com.dius.pact.provider.junitsupport.loader.PactBrokerAuth;
import au.com.dius.pact.provider.junitsupport.loader.PactBrokerConsumerVersionSelectors;
import au.com.dius.pact.provider.junitsupport.loader.SelectorBuilder;
import org.junit.jupiter.api.Tag;

/**
 * Verifies contracts fetched from the Pact Broker and publishes the results
 * back to it. This is what CI runs, and what makes {@code can-i-deploy} able
 * to answer anything.
 *
 * <p>Configuration comes from system properties set by the {@code
 * pactVerifyBroker} Gradle task, which sources them from the environment:
 *
 * <pre>
 *   pactbroker.url                  where the broker lives
 *   pactbroker.auth.username/password
 *   pact.provider.version           the version results are recorded against
 *   pact.provider.branch            the branch this build came from
 *   pact.verifier.publishResults    must be true or the run tells nobody
 * </pre>
 *
 * <p>Publishing results from a developer laptop is a bad habit — the broker
 * would record a verification for a version that exists nowhere. Let CI own it.
 */
@Provider("product-service")
@PactBroker(
        url = "${pactbroker.url:http://localhost:9292}",
        authentication = @PactBrokerAuth(
                username = "${pactbroker.auth.username:pact}",
                password = "${pactbroker.auth.password:pact}"))
@Tag("pact-broker")
public class BrokerPactVerificationTest extends AbstractProviderContractTest {

    /**
     * Chooses <em>which consumer versions</em> to verify against.
     *
     * <p>Verifying every pact the broker has ever seen would mean a five-year-old
     * contract could block today's release. These two selectors are the sane
     * default:
     *
     * <ul>
     *   <li>{@code mainBranch()} — the latest contract from each consumer's main
     *       branch, i.e. what is about to be released. Catches breakage early.
     *   <li>{@code deployedOrReleased()} — every consumer version currently live
     *       in some environment. Catches breakage that would take production
     *       down right now.
     * </ul>
     *
     * <p>Together they answer "am I safe with what is coming, and with what is
     * already out there?" and nothing else.
     */
    // Must be `public static` — pact-jvm looks this method up reflectively and
    // rejects anything less visible with "selector methods must be public and
    // static", which is easy to hit because the rest of the class does not
    // need to be public.
    @PactBrokerConsumerVersionSelectors
    public static SelectorBuilder consumerVersionSelectors() {
        return new SelectorBuilder()
                .mainBranch()
                .deployedOrReleased();
    }
}
