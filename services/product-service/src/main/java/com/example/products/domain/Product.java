package com.example.products.domain;

import java.math.BigDecimal;
import java.time.Instant;

/**
 * A catalogue entry.
 *
 * <p>{@code price} is a {@link BigDecimal} rather than a {@code double} so it
 * serialises as a JSON decimal with a fixed scale. The consumer pins this with
 * Pact's {@code decimal()} matcher: if someone "simplified" the field to a
 * {@code long} of cents, verification fails immediately instead of silently
 * multiplying every price by 100.
 *
 * @param createdAt serialised as an ISO-8601 instant, e.g. {@code 2026-01-15T09:30:00Z}
 */
public record Product(
        long id,
        String name,
        ProductType type,
        BigDecimal price,
        String currency,
        boolean inStock,
        Instant createdAt) {

    public Product withId(long newId) {
        return new Product(newId, name, type, price, currency, inStock, createdAt);
    }
}
