package com.example.products;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.example.products.domain.ProductRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

/**
 * Ordinary API tests, untagged so they run on every {@code ./gradlew test}.
 *
 * <p>They overlap with provider verification and that is fine — they serve a
 * different purpose. These describe what the provider <em>intends</em> to do.
 * Pact verification describes what its consumers <em>depend on</em>. Deleting
 * one of the two because "the other covers it" is how teams end up with a
 * green build and a broken integration.
 */
@SpringBootTest
@AutoConfigureMockMvc
class ProductControllerTest {

    @Autowired
    MockMvc mockMvc;

    @Autowired
    ProductRepository repository;

    @BeforeEach
    void resetCatalogue() {
        repository.resetToDefaults();
    }

    @Test
    @DisplayName("GET /products returns the catalogue sorted by id")
    void listsProducts() throws Exception {
        mockMvc.perform(get("/products").accept(MediaType.APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", org.hamcrest.Matchers.hasSize(3)))
                .andExpect(jsonPath("$[0].id").value(10))
                .andExpect(jsonPath("$[0].price").value(9.99))
                .andExpect(jsonPath("$[0].createdAt").value("2026-01-15T09:30:00Z"));
    }

    @Test
    @DisplayName("GET /products returns an empty array, not null, for an empty catalogue")
    void listsNothingWhenEmpty() throws Exception {
        repository.deleteAll();

        mockMvc.perform(get("/products").accept(MediaType.APPLICATION_JSON))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", org.hamcrest.Matchers.hasSize(0)));
    }

    @Test
    @DisplayName("GET /products/{id} returns 404 for an unknown product")
    void returnsNotFound() throws Exception {
        mockMvc.perform(get("/products/999").accept(MediaType.APPLICATION_JSON))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.title").value("Product not found"))
                .andExpect(jsonPath("$.productId").value(999));
    }

    @Test
    @DisplayName("POST /products creates a product and returns a relative Location")
    void createsProduct() throws Exception {
        mockMvc.perform(post("/products")
                        .contentType(MediaType.APPLICATION_JSON)
                        .accept(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "name": "Sonic Screwdriver",
                                  "type": "GADGET",
                                  "price": 129.99,
                                  "currency": "EUR"
                                }
                                """))
                .andExpect(status().isCreated())
                .andExpect(header().string("Location", org.hamcrest.Matchers.matchesPattern("/products/\\d+")))
                .andExpect(jsonPath("$.name").value("Sonic Screwdriver"))
                .andExpect(jsonPath("$.price").value(129.99))
                .andExpect(jsonPath("$.inStock").value(true));
    }

    @Test
    @DisplayName("POST /products rejects an invalid currency")
    void rejectsInvalidPayload() throws Exception {
        mockMvc.perform(post("/products")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"name":"Bad","type":"GADGET","price":1.00,"currency":"euro"}
                                """))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.currency").exists());
    }
}
