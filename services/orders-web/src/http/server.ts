import type { Server } from "bun";
import { ProductClient, ProductServiceError } from "../clients/product-client.ts";
import { priceOrder } from "../domain/order.ts";
import { OrderStore } from "../domain/order-store.ts";
import type { Config } from "../config.ts";

const json = (body: unknown, status = 200): Response =>
  Response.json(body, { status });

const problem = (status: number, title: string, detail: string): Response =>
  Response.json({ status, title, detail }, { status });

/**
 * Turns a client failure into an HTTP response. A dependency being down is a
 * 503 from us, not a 500: the request was fine, our upstream was not.
 */
function upstreamFailure(error: unknown): Response {
  if (error instanceof ProductServiceError) {
    return problem(
      503,
      "Catalogue unavailable",
      error.status
        ? `product-service responded with ${error.status}`
        : "product-service could not be reached",
    );
  }
  throw error;
}

export function createServer(config: Config): Server {
  const products = new ProductClient({
    baseUrl: config.productServiceUrl,
    timeoutMs: config.productServiceTimeoutMs,
  });
  const orders = new OrderStore();

  return Bun.serve({
    port: config.port,
    // Bun's router. Static shapes first, parameterised routes after.
    routes: {
      "/": () =>
        json({
          service: "orders-web",
          role: "Pact consumer of product-service",
          upstream: config.productServiceUrl,
          endpoints: [
            "GET /orders",
            "GET /orders/:id",
            "GET /catalogue",
            "POST /catalogue",
            "GET /health/live",
            "GET /health/ready",
          ],
        }),

      // Liveness: is the process itself wedged? It must not depend on
      // anything external, or Kubernetes will restart us when the *catalogue*
      // is the thing that is broken.
      "/health/live": () => json({ status: "UP" }),

      // Readiness: should we receive traffic? Here the upstream does matter —
      // an orders-web that cannot price anything is not ready to serve.
      "/health/ready": async () => {
        const upstreamUp = await products.isHealthy();
        return json(
          {
            status: upstreamUp ? "UP" : "DOWN",
            checks: { productService: upstreamUp ? "UP" : "DOWN" },
          },
          upstreamUp ? 200 : 503,
        );
      },

      "/catalogue": {
        GET: async () => {
          try {
            return json(await products.listProducts());
          } catch (error) {
            return upstreamFailure(error);
          }
        },
        POST: async (request) => {
          let draft: unknown;
          try {
            draft = await request.json();
          } catch {
            return problem(400, "Malformed request", "Body is not valid JSON");
          }
          try {
            return json(await products.createProduct(draft as never), 201);
          } catch (error) {
            return upstreamFailure(error);
          }
        },
      },

      "/orders": () => json(orders.findAll()),

      "/orders/:id": async (request) => {
        const order = orders.findById(request.params.id);
        if (!order) {
          return problem(404, "Order not found", `No order with id ${request.params.id}`);
        }
        try {
          // The interesting call: pricing an order needs the catalogue, which
          // is exactly the interaction the pact describes.
          const catalogue = await products.getProducts(
            order.lines.map((line) => line.productId),
          );
          return json(priceOrder(order, catalogue));
        } catch (error) {
          return upstreamFailure(error);
        }
      },
    },

    fetch: () => problem(404, "Not found", "No such route"),

    error: (error) => {
      console.error("Unhandled error:", error);
      return problem(500, "Internal server error", error.message);
    },
  });
}
