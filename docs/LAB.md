# Lab: exercises

Hands-on exercises, roughly in order of difficulty. Each one ends with an
observable result — a build that goes red, a deploy that gets refused, a row
that appears in the broker.

Start from a clean slate:

```bash
make clean-all
make demo
```

---

## 1. Read the contract you just produced

```bash
cat services/orders-web/pacts/orders-web-product-service.json | head -60
```

Find the `matchingRules` block for one interaction. Notice that the `body` holds
*example* values while `matchingRules` holds the actual expectations — the
example is what the mock returns to the consumer's own test, the rules are what
the provider is held to.

**Question.** The `$.price` rule is `"match": "decimal"`. What would break if it
were `"match": "type"` instead? (Hint: `9.99` and `10` are both numbers.)

---

## 2. Break the contract from the provider side

```bash
make break-contract
```

Read the failure carefully. Then answer:

- Why did `./gradlew test` still pass?
- Which interactions failed, and why not all five?
- What exactly does `Actual map is missing the following keys: name` tell you
  that a normal integration test failure would not?

```bash
make fix-contract
```

---

## 3. Break it from the consumer side

Add a field the provider does not have. In
`services/orders-web/test/pact/product-client.pact.test.ts`, add to `aProduct`:

```ts
discountPercent: integer(10),
```

Then:

```bash
make consumer-test          # passes — the mock returns whatever you declared
make provider-verify-local  # fails — the real provider has no such field
```

**The lesson.** A consumer can invent any expectation it likes and its own tests
will happily pass. Only verification tells the truth. This is why a contract is
worthless until a provider has verified it.

Revert the change when you are done.

---

## 4. Make a safe provider change

Add a field to the Java `Product` record — say `warehouseCode` — and return it
from the controller.

```bash
make provider-verify-local
```

It passes. Pact only checks that everything the consumer asked for is present
and correctly shaped; extra fields are the provider's business. This is the
freedom consumer-driven contracts are supposed to buy you, and it is why
over-specifying a contract is harmful.

---

## 5. Watch `can-i-deploy` refuse

Pretend you built a version that was never verified:

```bash
make can-i-deploy-consumer GIT_COMMIT=v99-never-built
```

Then the realistic version of the same problem — a provider that fails
verification, published to the broker:

```bash
make break-contract
make provider-verify          # publishes a FAILING result
make can-i-deploy-consumer    # now refused, with the reason
make fix-contract
make provider-verify          # green again
make can-i-deploy-consumer    # allowed
```

Look at the broker UI between each step: <http://localhost:9292>.

---

## 6. Add an interaction, end to end

Give the provider a way to list only in-stock products, and drive it from the
consumer.

1. Add `listInStock()` to
   [`ProductClient`](../services/orders-web/src/clients/product-client.ts),
   calling `GET /products?inStock=true`.
2. Add a consumer test for it with a new provider state, e.g.
   `given("some products are out of stock")`. Query parameters go in
   `withRequest` as `query: { inStock: "true" }`.
3. `make consumer-test` → the contract now has six interactions.
4. `make provider-verify-local` → **fails**, because no `@State` method matches
   your new state. Read that error; it is the one you will hit most often.
5. Add the `@State` method and the controller support.
6. Green.

That loop — consumer first, provider follows — is the whole workflow in
miniature.

---

## 7. Deployment ordering on Kubernetes

```bash
make k8s-demo
```

Now try to deploy the consumer as if the provider had never shipped:

```bash
kubectl delete job -n pact-demo --all
helm uninstall orders-web -n pact-demo
helm uninstall product-service -n pact-demo

# Wipe the broker's memory of what is deployed
kubectl delete pod -n pact-demo -l app.kubernetes.io/component=postgres
sleep 30

# Consumer first this time
helm upgrade --install orders-web charts/orders-web -n pact-demo \
  --set appVersion=dev-local --wait --timeout 3m
```

It is refused, and `kubectl logs -n pact-demo job/orders-web-can-i-deploy`
explains why: no verified provider version is recorded as deployed. Deploy
`product-service` first and try again.

---

## 8. Point it at a real broker

Everything here works against [PactFlow](https://pactflow.io) or any hosted
broker with no code changes:

```bash
export PACT_BROKER_BASE_URL=https://your-org.pactflow.io
export PACT_BROKER_TOKEN=…

make consumer-test publish provider-verify can-i-deploy-consumer
```

The `localhost` rewrite in `scripts/lib.sh` gets out of the way automatically
for non-local URLs. For the charts, set `pactBroker.url` and
`pactBroker.existingSecret`.

---

## Going further

- Add a **second consumer** (any language) against the same provider, and watch
  the verification output grow a second section. This is where contract testing
  starts paying for itself.
- Turn on **webhooks** in the broker so a newly published contract triggers
  provider verification automatically, instead of waiting for the provider's
  next build.
- Explore **pending pacts** and **WIP pacts**, which let a provider adopt a
  brand-new consumer contract without an immediate red build.
- Try **message pacts** for queue-based integrations — same model, no HTTP.
