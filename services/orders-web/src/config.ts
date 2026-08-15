/**
 * Runtime configuration. Bun loads `.env` automatically, so there is no
 * dotenv dependency. Every value has a default that works for `bun dev`
 * against a product-service on localhost.
 */
export interface Config {
  port: number;
  productServiceUrl: string;
  productServiceTimeoutMs: number;
}

export function loadConfig(env: Record<string, string | undefined> = Bun.env): Config {
  return {
    port: intFromEnv(env.PORT, 3000),
    productServiceUrl: env.PRODUCT_SERVICE_URL ?? "http://localhost:8080",
    productServiceTimeoutMs: intFromEnv(env.PRODUCT_SERVICE_TIMEOUT_MS, 3000),
  };
}

function intFromEnv(raw: string | undefined, fallback: number): number {
  if (raw === undefined || raw.trim() === "") return fallback;
  const parsed = Number.parseInt(raw, 10);
  if (Number.isNaN(parsed)) {
    throw new Error(`Expected an integer but got "${raw}"`);
  }
  return parsed;
}
