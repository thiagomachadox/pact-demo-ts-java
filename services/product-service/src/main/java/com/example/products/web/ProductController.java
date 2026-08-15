package com.example.products.web;

import com.example.products.domain.Product;
import com.example.products.domain.ProductNotFoundException;
import com.example.products.domain.ProductRepository;
import jakarta.validation.Valid;
import java.net.URI;
import java.util.List;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping(path = "/products", produces = MediaType.APPLICATION_JSON_VALUE)
public class ProductController {

    private final ProductRepository repository;

    public ProductController(ProductRepository repository) {
        this.repository = repository;
    }

    /** Returns {@code []} — never {@code null} — when the catalogue is empty. */
    @GetMapping
    public List<Product> list() {
        return repository.findAll();
    }

    @GetMapping("/{id}")
    public Product get(@PathVariable long id) {
        return repository.findById(id).orElseThrow(() -> new ProductNotFoundException(id));
    }

    @PostMapping(consumes = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Product> create(@Valid @RequestBody CreateProductRequest request) {
        Product created = repository.create(
                request.name(), request.type(), request.price(), request.currency());

        // A relative Location, which is what the consumer's contract pins with
        // `^/products/\d+$`. Building an absolute URI here would break that
        // expectation the moment the service sits behind an ingress.
        return ResponseEntity.created(URI.create("/products/" + created.id())).body(created);
    }
}
