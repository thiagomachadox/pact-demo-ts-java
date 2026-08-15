import { describe, expect, it } from "bun:test";
import { priceOrder, type Order } from "../../src/domain/order.ts";
import type { Product } from "../../src/domain/product.ts";

/**
 * Plain unit tests. Included for contrast: these cover *our* logic, the pact
 * tests cover the *conversation* with product-service. Contract tests are not
 * a replacement for unit tests, and unit tests never catch an integration
 * breaking. You need both.
 */

const product = (id: number, price: number): Product => ({
  id,
  name: `Product ${id}`,
  type: "GADGET",
  price,
  currency: "EUR",
  inStock: true,
  createdAt: "2026-01-15T09:30:00Z",
});

const order: Order = {
  id: "ORD-1",
  customer: "ada@example.com",
  lines: [
    { productId: 10, quantity: 2 },
    { productId: 11, quantity: 1 },
  ],
};

describe("priceOrder", () => {
  it("multiplies unit price by quantity and sums the lines", () => {
    const catalogue = new Map([
      [10, product(10, 9.99)],
      [11, product(11, 24.5)],
    ]);

    const priced = priceOrder(order, catalogue);

    expect(priced.lines[0]?.lineTotal).toBe(19.98);
    expect(priced.lines[1]?.lineTotal).toBe(24.5);
    expect(priced.total).toBe(44.48);
    expect(priced.incomplete).toBe(false);
  });

  it("keeps lines whose product vanished from the catalogue, flagged as incomplete", () => {
    const catalogue = new Map([[10, product(10, 9.99)]]);

    const priced = priceOrder(order, catalogue);

    expect(priced.lines[1]?.product).toBeNull();
    expect(priced.lines[1]?.lineTotal).toBe(0);
    expect(priced.total).toBe(19.98);
    expect(priced.incomplete).toBe(true);
  });

  it("rounds to cents rather than leaking floating point noise", () => {
    const catalogue = new Map([[10, product(10, 0.1)]]);

    const priced = priceOrder(
      { id: "ORD-2", customer: "x@example.com", lines: [{ productId: 10, quantity: 3 }] },
      catalogue,
    );

    // 0.1 * 3 === 0.30000000000000004 in IEEE 754.
    expect(priced.total).toBe(0.3);
  });
});
