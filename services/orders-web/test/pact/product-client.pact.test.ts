import { describe, expect, it } from "bun:test";
import { MatchersV3, PactV3 } from "@pact-foundation/pact";
import path from "node:path";
import { ProductClient } from "../../src/clients/product-client.ts";

const { integer, string, decimal, boolean, regex, like, eachLike } = MatchersV3;

/**
 * ============================================================================
 * CONSUMER CONTRACT TEST — orders-web  →  product-service
 * ============================================================================
 *
 * What is happening here:
 *
 *   1. Pact spins up a *mock provider* on a random local port.
 *   2. We point the real `ProductClient` at that mock and call it.
 *   3. Pact asserts the request our client sent matches what we declared.
 *   4. On success Pact writes a contract file to `pacts/`.
 *
 * The contract is a by-product of a passing test, never a hand-written file.
 * If the test does not exercise the real client, the contract is a lie.
 *
 * Nothing here talks to the Java service. That is the point: this test runs in
 * about a second, with no Docker, no database and no network.
 */

// A JSON number is either an integer or a decimal in Pact's type system. Money
// must be a decimal, so `9.99` is asserted with `decimal()` rather than
// `like()` — otherwise a provider that started returning `10` (an integer)
// would still pass and quietly break every price calculation downstream.
const ISO_INSTANT = "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(\\.\\d{1,9})?Z$";
const JSON_CONTENT_TYPE = "^application/json(;.*)?$";

/**
 * The shape orders-web relies on. Every field here is one the consumer really
 * reads — see `src/domain/order.ts`. Adding a field "because the provider has
 * it" would over-specify the contract and block the provider from ever
 * removing it.
 */
const aProduct = (overrides: Record<string, unknown> = {}) => ({
  id: integer(10),
  name: string("Widget Pro"),
  type: regex("^(GADGET|CONSUMABLE|SERVICE)$", "GADGET"),
  price: decimal(9.99),
  currency: regex("^[A-Z]{3}$", "EUR"),
  inStock: boolean(true),
  createdAt: regex(ISO_INSTANT, "2026-01-15T09:30:00Z"),
  ...overrides,
});

const pact = new PactV3({
  consumer: "orders-web",
  provider: "product-service",
  dir: path.resolve(import.meta.dir, "../../pacts"),
  logLevel: (Bun.env.PACT_LOG_LEVEL as never) ?? "warn",
});

describe("ProductClient contract with product-service", () => {
  describe("listing the catalogue", () => {
    it("returns every product when the catalogue is populated", async () => {
      pact
        // "given" is a *provider state*: a precondition the provider promises
        // to be able to set up before replaying this interaction. It is not
        // executed here — it becomes an instruction the provider must honour.
        .given("products exist")
        .uponReceiving("a request for the full catalogue")
        .withRequest({
          method: "GET",
          path: "/products",
          headers: { Accept: "application/json" },
        })
        .willRespondWith({
          status: 200,
          headers: { "Content-Type": regex(JSON_CONTENT_TYPE, "application/json") },
          // `eachLike` means: an array of at least one element, where every
          // element matches this shape. It says nothing about how many
          // products exist — the consumer genuinely does not care.
          body: eachLike(aProduct()),
        });

      await pact.executeTest(async (mock) => {
        const client = new ProductClient({ baseUrl: mock.url });

        const products = await client.listProducts();

        expect(products).toHaveLength(1);
        expect(products[0]).toMatchObject({
          id: 10,
          name: "Widget Pro",
          price: 9.99,
          currency: "EUR",
          inStock: true,
        });
      });
    });

    it("returns an empty list when the catalogue is empty", async () => {
      pact
        .given("no products exist")
        .uponReceiving("a request for the full catalogue when it is empty")
        .withRequest({
          method: "GET",
          path: "/products",
          headers: { Accept: "application/json" },
        })
        .willRespondWith({
          status: 200,
          headers: { "Content-Type": regex(JSON_CONTENT_TYPE, "application/json") },
          // A literal `[]` asserts the array really is empty. This interaction
          // exists because "no results" is a case consumers routinely forget,
          // and a provider that returns `null` instead of `[]` would crash us.
          body: [],
        });

      await pact.executeTest(async (mock) => {
        const client = new ProductClient({ baseUrl: mock.url });

        await expect(client.listProducts()).resolves.toEqual([]);
      });
    });
  });

  describe("fetching a single product", () => {
    it("returns the product when it exists", async () => {
      pact
        // Provider states can carry parameters. The provider receives
        // `{ id: 10 }` and seeds exactly that product, so the state stays
        // reusable instead of spawning one state per id.
        .given("a product with the given id exists", { id: 10 })
        .uponReceiving("a request for product 10")
        .withRequest({
          method: "GET",
          path: "/products/10",
          headers: { Accept: "application/json" },
        })
        .willRespondWith({
          status: 200,
          headers: { "Content-Type": regex(JSON_CONTENT_TYPE, "application/json") },
          body: like(aProduct({ id: integer(10) })),
        });

      await pact.executeTest(async (mock) => {
        const client = new ProductClient({ baseUrl: mock.url });

        const product = await client.getProduct(10);

        expect(product).not.toBeNull();
        expect(product?.id).toBe(10);
      });
    });

    it("returns null when the product does not exist", async () => {
      pact
        .given("a product with the given id does not exist", { id: 999 })
        .uponReceiving("a request for product 999")
        .withRequest({
          method: "GET",
          path: "/products/999",
          headers: { Accept: "application/json" },
        })
        .willRespondWith({
          // Deliberately no body expectation.
          //
          // `getProduct` maps 404 to `null` without ever reading the body, so
          // the body is not part of what we consume. Asserting on it would
          // freeze an error format we do not use and could fail the provider
          // build for a change that cannot possibly affect us.
          //
          // Specify what you consume. Nothing more.
          status: 404,
        });

      await pact.executeTest(async (mock) => {
        const client = new ProductClient({ baseUrl: mock.url });

        await expect(client.getProduct(999)).resolves.toBeNull();
      });
    });
  });

  describe("adding a product to the catalogue", () => {
    it("creates the product and returns it with a generated id", async () => {
      pact
        .given("the catalogue accepts new products")
        .uponReceiving("a request to create a product")
        .withRequest({
          method: "POST",
          path: "/products",
          headers: {
            "Content-Type": "application/json",
            Accept: "application/json",
          },
          // Request bodies use concrete values, not matchers. We control what
          // we send, so there is nothing to be flexible about — and the
          // provider needs a realistic payload to replay.
          body: {
            name: "Sonic Screwdriver",
            type: "GADGET",
            price: 129.99,
            currency: "EUR",
          },
        })
        .willRespondWith({
          status: 201,
          headers: {
            "Content-Type": regex(JSON_CONTENT_TYPE, "application/json"),
            // The id is assigned by the provider, so the value is matched by
            // shape. Header matchers work exactly like body matchers.
            Location: regex("^/products/\\d+$", "/products/42"),
          },
          body: like(
            aProduct({
              id: integer(42),
              name: string("Sonic Screwdriver"),
              price: decimal(129.99),
            }),
          ),
        });

      await pact.executeTest(async (mock) => {
        const client = new ProductClient({ baseUrl: mock.url });

        const created = await client.createProduct({
          name: "Sonic Screwdriver",
          type: "GADGET",
          price: 129.99,
          currency: "EUR",
        });

        expect(created.id).toBe(42);
        expect(created.name).toBe("Sonic Screwdriver");
      });
    });
  });
});
