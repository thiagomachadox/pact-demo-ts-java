# orders-web — the Pact consumer

A small Bun HTTP service that prices orders by looking products up in
`product-service`. It is the **consumer** in this demo: it writes the contract.

## Run it

```bash
bun install
bun run dev            # http://localhost:3000
```

| Endpoint | What it does |
|---|---|
| `GET /orders` | the in-memory orders |
| `GET /orders/:id` | prices an order — this is the call the contract is about |
| `GET /catalogue` | proxies the provider's product list |
| `POST /catalogue` | creates a product upstream |
| `GET /health/live` | liveness; never touches the upstream |
| `GET /health/ready` | readiness; does check the upstream |

`ORD-1003` references a product that does not exist, so it exercises the
404-from-provider path.

## Tests

```bash
bun run test:unit      # plain logic tests
bun run test:pact      # contract tests -> writes pacts/
bun test               # both
```

The contract tests point the **real** `ProductClient` at a Pact mock server. If
a test hand-rolled a `fetch` instead of using the client, the contract it
produced would describe code that does not exist.

`test:pact` deletes `pacts/` first, so a renamed interaction cannot linger in
the output from a previous run.

## Files worth reading

| File | Why |
|---|---|
| `test/pact/product-client.pact.test.ts` | the contract test, heavily commented |
| `src/clients/product-client.ts` | the code under contract |
| `src/domain/product.ts` | the consumer's own view of a product — deliberately not the provider's model |
| `test/unit/order.test.ts` | for contrast: what a unit test covers instead |

## Notes

- **Bun, not Node.** `@pact-foundation/pact` v17 runs fine under `bun test`;
  its Rust engine loads through N-API.
- **Debian, not Alpine,** in the Dockerfile — that engine links against glibc.
- No runtime dependencies. `Bun.serve` and the built-in `fetch` cover
  everything, which is why the production image is tiny.
