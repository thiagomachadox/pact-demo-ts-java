package com.example.products.domain;

public class ProductNotFoundException extends RuntimeException {

    private final long id;

    public ProductNotFoundException(long id) {
        super("No product with id " + id);
        this.id = id;
    }

    public long id() {
        return id;
    }
}
