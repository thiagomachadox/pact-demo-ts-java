import { loadConfig } from "./config.ts";
import { createServer } from "./http/server.ts";

const config = loadConfig();
const server = createServer(config);

console.log(
  `orders-web listening on http://localhost:${server.port} ` +
    `(product-service: ${config.productServiceUrl})`,
);

// Kubernetes sends SIGTERM before it removes the pod from the load balancer.
// Draining in-flight requests keeps rolling updates from dropping traffic.
for (const signal of ["SIGTERM", "SIGINT"] as const) {
  process.on(signal, () => {
    console.log(`${signal} received, draining connections...`);
    server.stop(false).then(() => process.exit(0));
  });
}
