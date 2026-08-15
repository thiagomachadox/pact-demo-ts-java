# Concepts

Everything here is grounded in code you can open in this repo.

---

## Consumer-driven

The contract is written by the **consumer**, and it describes only what the
consumer actually uses.

Look at [`Product`](../services/orders-web/src/domain/product.ts) in the
TypeScript service and [`Product`](../services/product-service/src/main/java/com/example/products/domain/Product.java)
in the Java one. They are not the same type, and they are not meant to be. The
consumer's version exists to record what `orders-web` reads; the provider is
free to have fields nobody asked for.

This has a consequence people find surprising at first: **a contract that
over-specifies is a bug**. If `orders-web` asserted on a field it never reads,
it would block the provider from ever removing that field — for no benefit. See
the 404 interaction in the consumer test, which deliberately asserts the status
code and nothing else, because `getProduct` maps 404 to `null` without reading
the body.

> Specify what you consume. Nothing more.

---

## Matchers: types, not values

A contract that pinned exact values would fail the moment the provider's test
data changed. Matchers say "a value of this shape" instead.

From the consumer test:

```ts
const aProduct = (overrides = {}) => ({
  id: integer(10),
  name: string("Widget Pro"),
  type: regex("^(GADGET|CONSUMABLE|SERVICE)$", "GADGET"),
  price: decimal(9.99),
  currency: regex("^[A-Z]{3}$", "EUR"),
  inStock: boolean(true),
  createdAt: regex(ISO_INSTANT, "2026-01-15T09:30:00Z"),
});
```

The example values are what the *mock* returns to the consumer's own test, so
they still have to be realistic. The matcher is what the *provider* is held to.

Worth knowing:

- **`integer` vs `decimal` is a real distinction.** JSON has one number type;
  Pact does not. `price: decimal(9.99)` fails against a provider that starts
  returning `10` — which is exactly what you want, because a price silently
  becoming an integer breaks every calculation downstream. This is why
  `Product.price` is a `BigDecimal` on the Java side and not a `double`.
- **`eachLike` says nothing about length.** It means "an array of ≥ 1 elements,
  each matching this shape". The consumer does not care how many products
  exist, so it must not assert it.
- **A literal `[]` does assert emptiness.** That is why there is a separate
  interaction for the empty catalogue: "no results" is the case consumers
  forget, and a provider returning `null` instead of `[]` would crash us.
- **Anchor your regexes.** Pact's regex matching is partial by default, so
  `GADGET|CONSUMABLE` would happily match `NOTAGADGET`. Use `^...$`.
- **Headers take matchers too.** The `POST` interaction pins
  `Location: ^/products/\d+$`, which is what caught a provider change from a
  relative to an absolute URI while building this repo.

### The timestamp trap

`createdAt` uses a regex, not Pact's `datetime()` matcher, and the reason is
worth internalising: Jackson serialises an `Instant` with millisecond precision
only when the milliseconds are non-zero. `2026-01-15T09:30:00Z` and
`2026-01-15T09:30:00.123Z` are both valid outputs from the same code. A strict
`datetime("yyyy-MM-dd'T'HH:mm:ss.SSSX", …)` matcher passes or fails depending on
the clock, which is a wonderful way to get a flaky build.

```ts
const ISO_INSTANT = "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}(\\.\\d{1,9})?Z$";
```

---

## Provider states

`given("products exist")` is a **precondition**, not a setup script. It runs on
the provider side: it names a state the provider promises to be able to put
itself into before replaying that interaction.

Consumer:

```ts
.given("a product with the given id exists", { id: 10 })
```

Provider ([`AbstractProviderContractTest`](../services/product-service/src/test/java/com/example/products/AbstractProviderContractTest.java)):

```java
@State("a product with the given id exists")
void productWithIdExists(Map<String, Object> params) {
    repository.resetToDefaults();
    repository.ensureExists(idFrom(params));
}
```

Two things to note:

- **The strings must match exactly.** A typo surfaces as "state change failed",
  and it is the single most common first-time Pact error.
- **Parameterise instead of multiplying states.** `{ id: 10 }` arrives in
  `params`, so one state method serves every id a consumer might ask about
  rather than spawning `product 10 exists`, `product 11 exists`, …

State parameters survive a JSON round trip, so an id may arrive as an `Integer`,
a `Long`, a `BigInteger` or a `String` depending on the consumer's language.
`idFrom` normalises once, centrally, instead of scattering `ClassCastException`s
across state methods.

Provider states are the one place where test concerns legitimately reach into
production code — `ProductRepository` has `deleteAll`, `ensureExists` and
`resetToDefaults` purely so states can exist. That is a trade worth making
consciously.

---

## Versions, branches, and selectors

Every contract and every verification result in the broker is filed under an
**application version**. In this repo that is the git SHA (`GIT_COMMIT`), which
is what lets `can-i-deploy` reason about a specific build instead of a vague
"latest".

The provider chooses **which** consumer versions to verify against:

```java
@PactBrokerConsumerVersionSelectors
public static SelectorBuilder consumerVersionSelectors() {
    return new SelectorBuilder()
            .mainBranch()          // what is about to be released
            .deployedOrReleased(); // what is live right now
}
```

Verifying every contract the broker has ever seen would let a five-year-old
contract block today's release. These two selectors answer "am I safe with
what is coming, and with what is already out there?" and nothing else.

> The method must be `public static`. pact-jvm looks it up reflectively and
> rejects anything less visible with *"selector methods must be public and
> static"* — easy to hit, because nothing else about the class needs to be
> public.

---

## `can-i-deploy`

The question the broker exists to answer:

> If I put version X of application A into environment E, will every contract
> it participates in still hold?

It answers by cross-referencing what is **currently deployed** to E against the
verification results on file:

```console
$ ./scripts/can-i-deploy.sh orders-web
Computer says yes \o/

CONSUMER   | C.VERSION | PROVIDER        | P.VERSION | SUCCESS?
-----------|-----------|-----------------|-----------|---------
orders-web | dev-local | product-service | dev-local | true
```

Which brings us to the step everyone skips.

### Record your deployments

`record-deployment` is what keeps the "currently deployed" column real. Without
it the broker thinks nothing is deployed anywhere, and every answer it gives is
computed from an empty picture.

In this repo it happens automatically: the Helm charts run it as a
post-install/post-upgrade hook, only after the release succeeds.

### Why providers deploy first

On a brand-new environment, the consumer's gate refuses:

```
There is no verified pact between version dev-local of orders-web and a version
of product-service currently in production (no version is currently recorded as
deployed/released in this environment)
```

That is the **correct** answer, not a bug to work around. A consumer that
expects a response nobody is there to give is a broken deploy. Deploy the
provider, record it, then the consumer's gate has something real to check
against — which is why `make k8s-demo` deploys them in that order, and why each
service is its own Helm release.

Bundling both services into one atomic release would technically avoid the
ordering question, and would also throw away the independent deployability that
contract testing exists to give you.

---

## Where the gate lives

Contract testing that only produces a report is advisory. A red CI build can be
merged anyway; someone can always run `helm upgrade` by hand.

So the check is attached to the deployment itself, in
[`charts/pact-contract-gate`](../charts/pact-contract-gate) — a Helm *library*
chart, shared by both services so they are gated by identical logic:

| Hook | Weight | What it does |
|---|---|---|
| `pre-install,pre-upgrade` | `-20` | create the broker credentials Secret |
| `pre-install,pre-upgrade` | `-10` | run `can-i-deploy`; **fail the release** if no |
| `post-install,post-upgrade` | `5` | `record-deployment` |

The credentials Secret has to be a hook too. Pre-install hooks run *before*
ordinary resources exist, so a plain Secret would not be there yet when the gate
needs it.

---

## What contract testing is not

- **Not a replacement for unit tests.** The consumer has both; see
  [`test/unit/order.test.ts`](../services/orders-web/test/unit/order.test.ts)
  next to the contract test. Contract tests cover the *conversation*; unit tests
  cover your logic.
- **Not functional testing of the provider.** Pact checks that the provider can
  produce the shapes its consumers rely on, not that its business rules are
  right. `ProductControllerTest` exists for that, and overlaps with verification
  on purpose: one describes what the provider *intends*, the other what its
  consumers *depend on*. Delete either and you get a green build with a broken
  integration.
- **Not a schema registry.** A contract is grounded in real recorded
  interactions between two named parties, not a standalone description of an
  API. That is why it can tell you *who* breaks.
- **Not useful for public APIs with unknown consumers.** Consumer-driven only
  works when you know who your consumers are.

---

## Glossary

| Term | Meaning |
|---|---|
| **Pacticipant** | An application known to the broker (`orders-web`, `product-service`) |
| **Pact / contract** | The recorded expectations between one consumer and one provider |
| **Interaction** | One request/response pair inside a contract |
| **Provider state** | A precondition the provider sets up before replaying an interaction |
| **Matcher** | A rule describing an acceptable value, rather than an exact one |
| **Verification** | Replaying a contract against a real provider |
| **Consumer version selector** | Which consumer versions a provider verifies against |
| **`can-i-deploy`** | The gate: is this version safe for this environment? |
| **Deployment record** | The broker's note that a version is live somewhere |
