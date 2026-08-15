import type { NewProduct, Product } from "../domain/product.ts";

/**
 * HTTP client for `product-service`.
 *
 * This class is the *unit under test* in the Pact consumer tests. The tests
 * point it at Pact's mock provider instead of the real service, so every
 * assumption encoded here — paths, headers, status handling, response parsing
 * — ends up in the contract. If you bypass this client in a test and hand-roll
 * a `fetch`, you are contract-testing a fiction.
 */

export class ProductServiceError extends Error {
  constructor(
    message: string,
    readonly status?: number,
    readonly cause?: unknown,
  ) {
    super(message);
    this.name = "ProductServiceError";
  }
}

export interface ProductClientOptions {
  baseUrl: string;
  /** Per-request timeout. Kept short: this sits on a user-facing path. */
  timeoutMs?: number;
}

export class ProductClient {
  private readonly baseUrl: string;
  private readonly timeoutMs: number;

  constructor({ baseUrl, timeoutMs = 3000 }: ProductClientOptions) {
    // Normalise so callers may pass a trailing slash without breaking paths.
    this.baseUrl = baseUrl.replace(/\/+$/, "");
    this.timeoutMs = timeoutMs;
  }

  /** Every product in the catalogue. Returns `[]` when the catalogue is empty. */
  async listProducts(): Promise<Product[]> {
    const response = await this.send("GET", "/products");

    if (!response.ok) {
      throw new ProductServiceError(
        `Listing products failed with status ${response.status}`,
        response.status,
      );
    }
    return (await response.json()) as Product[];
  }

  /** A single product, or `null` when the catalogue has no such product. */
  async getProduct(id: number): Promise<Product | null> {
    const response = await this.send("GET", `/products/${id}`);

    // A missing product is an expected outcome, not a failure. Modelling it as
    // `null` keeps 404 handling in the contract instead of in a catch block.
    if (response.status === 404) return null;

    if (!response.ok) {
      throw new ProductServiceError(
        `Fetching product ${id} failed with status ${response.status}`,
        response.status,
      );
    }
    return (await response.json()) as Product;
  }

  /**
   * Fetches several products concurrently, skipping the ones that no longer
   * exist. Used to price an order in one pass.
   */
  async getProducts(ids: number[]): Promise<Map<number, Product>> {
    const unique = [...new Set(ids)];
    const found = await Promise.all(unique.map((id) => this.getProduct(id)));

    return new Map(
      found.filter((p): p is Product => p !== null).map((p) => [p.id, p]),
    );
  }

  /** Adds a product to the catalogue. */
  async createProduct(draft: NewProduct): Promise<Product> {
    const response = await this.send("POST", "/products", draft);

    if (response.status !== 201) {
      throw new ProductServiceError(
        `Creating product failed with status ${response.status}`,
        response.status,
      );
    }
    return (await response.json()) as Product;
  }

  /** True when product-service reports itself healthy. Never throws. */
  async isHealthy(): Promise<boolean> {
    try {
      const response = await this.send("GET", "/actuator/health");
      return response.ok;
    } catch {
      return false;
    }
  }

  private async send(method: string, path: string, body?: unknown): Promise<Response> {
    const headers: Record<string, string> = { Accept: "application/json" };
    if (body !== undefined) headers["Content-Type"] = "application/json";

    try {
      return await fetch(`${this.baseUrl}${path}`, {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(this.timeoutMs),
      });
    } catch (cause) {
      // Network-level failure: DNS, connection refused, timeout. This is
      // outside Pact's remit — a contract cannot promise the service is up.
      throw new ProductServiceError(
        `product-service unreachable at ${this.baseUrl}${path}`,
        undefined,
        cause,
      );
    }
  }
}
