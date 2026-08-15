package com.example.products.web;

import com.example.products.domain.ProductType;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import java.math.BigDecimal;

/**
 * Incoming payload for {@code POST /products}.
 *
 * <p>A separate type from {@link com.example.products.domain.Product} because
 * the client must not choose the id or the creation timestamp. Exposing the
 * domain record directly here is the usual way a provider accidentally makes
 * server-owned fields writable.
 */
public record CreateProductRequest(
        @NotBlank String name,
        @NotNull ProductType type,
        @NotNull @DecimalMin(value = "0.0", inclusive = false) BigDecimal price,
        @NotBlank @Pattern(regexp = "^[A-Z]{3}$", message = "must be an ISO-4217 code") String currency) {
}
