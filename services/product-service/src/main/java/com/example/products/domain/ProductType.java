package com.example.products.domain;

/**
 * Serialised by Jackson as its constant name, which is what the consumer's
 * contract pins with the regex {@code ^(GADGET|CONSUMABLE|SERVICE)$}.
 *
 * <p>Adding a constant here is safe. Renaming or removing one is a breaking
 * change, and the contract will say so at build time rather than at 3am.
 */
public enum ProductType {
    GADGET,
    CONSUMABLE,
    SERVICE
}
