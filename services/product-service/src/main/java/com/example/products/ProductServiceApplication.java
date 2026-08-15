package com.example.products;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * product-service — the Pact <em>provider</em> in this demo.
 *
 * <p>It knows nothing about its consumers at runtime. The only place the
 * relationship is visible is the build, where {@code pactVerifyBroker} replays
 * every consumer's contract against a real instance of this application.
 */
@SpringBootApplication
public class ProductServiceApplication {

    public static void main(String[] args) {
        SpringApplication.run(ProductServiceApplication.class, args);
    }
}
