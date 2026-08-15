package com.example.products.domain;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import org.springframework.stereotype.Repository;

/**
 * An in-memory catalogue.
 *
 * <p>There is no database on purpose. A real provider would swap this for JPA
 * and its Pact provider states would seed rows instead of map entries — the
 * shape of the problem does not change, and a Postgres container here would
 * only add a moving part that teaches nothing about contract testing.
 *
 * <p>The mutators at the bottom exist for Pact provider states. They are the
 * one place where test concerns leak into production code, which is a trade
 * worth making explicit: a provider must be able to put itself into whatever
 * state a consumer's contract assumes.
 */
@Repository
public class ProductRepository {

    /** Fixed so the demo produces byte-identical responses on every run. */
    private static final Instant SEED_TIME = Instant.parse("2026-01-15T09:30:00Z");

    private final Map<Long, Product> products = new ConcurrentHashMap<>();
    private final AtomicLong sequence = new AtomicLong(100);

    public ProductRepository() {
        resetToDefaults();
    }

    public List<Product> findAll() {
        return products.values().stream()
                .sorted(Comparator.comparingLong(Product::id))
                .toList();
    }

    public Optional<Product> findById(long id) {
        return Optional.ofNullable(products.get(id));
    }

    public Product create(String name, ProductType type, BigDecimal price, String currency) {
        Product product = new Product(
                sequence.incrementAndGet(), name, type, price, currency, true, Instant.now());
        products.put(product.id(), product);
        return product;
    }

    // ---- Provider-state support -------------------------------------------

    /** The catalogue every "products exist" style state starts from. */
    public void resetToDefaults() {
        products.clear();
        sequence.set(100);
        save(new Product(10, "Widget Pro", ProductType.GADGET,
                new BigDecimal("9.99"), "EUR", true, SEED_TIME));
        save(new Product(11, "Gizmo Standard", ProductType.GADGET,
                new BigDecimal("24.50"), "EUR", true, SEED_TIME));
        save(new Product(12, "Refill Pack", ProductType.CONSUMABLE,
                new BigDecimal("4.75"), "EUR", false, SEED_TIME));
    }

    public void deleteAll() {
        products.clear();
    }

    public void deleteById(long id) {
        products.remove(id);
    }

    public Product save(Product product) {
        products.put(product.id(), product);
        return product;
    }

    /** Guarantees a product with exactly this id exists, creating it if needed. */
    public Product ensureExists(long id) {
        return products.computeIfAbsent(id, key -> new Product(
                key, "Widget Pro", ProductType.GADGET,
                new BigDecimal("9.99"), "EUR", true, SEED_TIME));
    }
}
