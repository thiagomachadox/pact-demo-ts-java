package com.example.products;

import au.com.dius.pact.provider.junit5.HttpTestTarget;
import au.com.dius.pact.provider.junit5.PactVerificationContext;
import au.com.dius.pact.provider.junit5.PactVerificationInvocationContextProvider;
import au.com.dius.pact.provider.junitsupport.State;
import com.example.products.domain.ProductRepository;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.TestTemplate;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;

/**
 * ============================================================================
 * PROVIDER VERIFICATION — the other half of the contract
 * ============================================================================
 *
 * <p>The consumer wrote a contract by running its own tests against a mock.
 * Here we do the reverse: for every interaction in that contract we
 *
 * <ol>
 *   <li>call the {@code @State} method matching the interaction's
 *       {@code given(...)}, putting the service into the assumed state;
 *   <li>replay the recorded HTTP request against a <em>real, fully wired</em>
 *       instance of this Spring Boot application;
 *   <li>check the real response satisfies the consumer's matchers.
 * </ol>
 *
 * <p>Nothing is mocked on this side. That is what makes the pair of tests
 * meaningful: the consumer proved it can handle this response shape, and the
 * provider proves it really produces it.
 *
 * <p>Subclasses only choose <em>where the contracts come from</em> — a folder
 * on disk, or the Pact Broker.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
abstract class AbstractProviderContractTest {

    @LocalServerPort
    int port;

    @Autowired
    ProductRepository repository;

    @BeforeEach
    void aimPactAtTheRunningApplication(PactVerificationContext context) {
        // A random port keeps parallel builds from colliding. Pact replays
        // requests over real HTTP against this instance.
        context.setTarget(new HttpTestTarget("localhost", port));
    }

    /**
     * One JUnit test per interaction in the contract. The names you see in the
     * build output are the consumer's {@code uponReceiving(...)} descriptions.
     */
    @TestTemplate
    @ExtendWith(PactVerificationInvocationContextProvider.class)
    void verifyContractWithConsumers(PactVerificationContext context) {
        context.verifyInteraction();
    }

    // ---- Provider states ---------------------------------------------------
    //
    // Each method name below must match a `given(...)` on the consumer side
    // *exactly*, string for string. A typo here surfaces as "state change
    // failed", which is the single most common first-time Pact error.

    @State("products exist")
    void productsExist() {
        repository.resetToDefaults();
    }

    @State("no products exist")
    void noProductsExist() {
        repository.deleteAll();
    }

    /**
     * A <em>parameterised</em> state. The consumer said {@code given("...", {id: 10})},
     * so the id arrives in {@code params} and one state method serves every id
     * a consumer might ask about.
     */
    @State("a product with the given id exists")
    void productWithIdExists(Map<String, Object> params) {
        repository.resetToDefaults();
        repository.ensureExists(idFrom(params));
    }

    @State("a product with the given id does not exist")
    void productWithIdDoesNotExist(Map<String, Object> params) {
        repository.resetToDefaults();
        repository.deleteById(idFrom(params));
    }

    @State("the catalogue accepts new products")
    void catalogueAcceptsNewProducts() {
        repository.resetToDefaults();
    }

    /**
     * State parameters survive a JSON round trip, so an id can arrive as an
     * Integer, a Long, a BigInteger or a String depending on the consumer's
     * language and the Pact spec version. Normalising once here beats
     * debugging a ClassCastException per state method.
     */
    private static long idFrom(Map<String, Object> params) {
        Object raw = params.get("id");
        if (raw == null) {
            throw new IllegalArgumentException(
                    "Provider state is missing the 'id' parameter. Got: " + params);
        }
        if (raw instanceof Number number) {
            return number.longValue();
        }
        return Long.parseLong(raw.toString().trim());
    }
}
