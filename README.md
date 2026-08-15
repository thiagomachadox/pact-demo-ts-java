# Pact contract testing — a working demo

A complete, runnable example of [Pact](https://docs.pact.io) contract testing
across two languages, with a Pact Broker, Docker images, Helm charts and a
Kubernetes deployment that **refuses to roll out a service whose contract is
not verified**.

Built for teaching. Every moving part is real — no mocked-out broker, no
hand-written contract files, no "imagine this is deployed". If a command is in
this README, it has been run.

```
orders-web  (TypeScript / Bun)          product-service  (Java / Spring Boot)
     the CONSUMER            ───────▶            the PROVIDER
```

---

## The idea in ninety seconds

Integration testing two services usually means standing both of them up
together. That is slow, flaky, and gets exponentially worse as you add
services.

Contract testing splits that one expensive test into two cheap ones:

1. **The consumer** writes a test describing what it sends and what it needs
   back. It runs against a mock. The passing test produces a *contract*.
2. **The provider** replays that contract against a real instance of itself and
   proves it can satisfy it.

Neither test ever needs the other service running. The two halves are joined by
a **Pact Broker**, which stores the contracts and the verification results, and
can answer the only question that really matters:

> Is it safe to deploy this version right now?

That question is called `can-i-deploy`, and in this repo it is wired into the
Helm chart as a pre-install hook — so a breaking version cannot be deployed even
by someone running `helm upgrade` by hand.

---

## Architecture

```mermaid
flowchart LR
    subgraph consumer["orders-web · TypeScript + Bun"]
        CT["Consumer test<br/>(pact-js, runs against a mock)"]
        CA["ProductClient<br/>the code under test"]
    end

    subgraph provider["product-service · Java + Spring Boot"]
        PV["Provider verification<br/>(pact-jvm, replays the contract)"]
        PA["ProductController<br/>the real application"]
    end

    B[("Pact Broker<br/>contracts + verification results<br/>+ deployment records")]

    CT -->|"1 . publishes the contract"| B
    B -->|"2 . provider fetches it"| PV
    PV -->|"3 . publishes the result"| B
    B -->|"4 . can-i-deploy ? "| GATE{{"Helm pre-install hook"}}
    GATE -->|"yes"| K8S["rollout proceeds"]
    GATE -->|"no"| STOP["release aborted"]

    CT -.exercises.-> CA
    PV -.replays against.-> PA
```

At runtime the two services talk over plain HTTP. At *build* time they never
meet — only their contract does.

---

## What you need

| Tool | Why | Required |
|---|---|---|
| Docker | broker, images, the Pact CLI | yes |
| [Bun](https://bun.sh) ≥ 1.3 | the TypeScript consumer | yes |
| JDK 17+ | to launch the Gradle wrapper (it provisions JDK 21 itself) | yes |
| `kubectl`, `helm`, `kind` | the Kubernetes walkthrough only | no |

```bash
make check-tools
```

---

## Quick start

```bash
git clone <this repo> && cd pact-contract-testing
make demo
```

`make demo` runs the entire lifecycle end to end: starts a broker, runs the
consumer's contract tests, publishes the contract, verifies it against the real
Java service, gates both applications on `can-i-deploy`, and records them as
deployed. It takes a couple of minutes on a cold cache.

Then see it fail on purpose:

```bash
make break-contract     # renames a field; Pact fails the build and says who breaks
make fix-contract       # puts it back
```

And on Kubernetes:

```bash
make k8s-demo           # kind cluster + Helm + the gate, for real
```

---

## The lifecycle, one step at a time

Each step below is also a Make target, so you can replay any stage on its own.

### 1. The consumer writes a contract

```bash
make consumer-test
```

[`services/orders-web/test/pact/product-client.pact.test.ts`](services/orders-web/test/pact/product-client.pact.test.ts)
starts a Pact mock server, points the **real** `ProductClient` at it, and
asserts five interactions. The contract is a by-product of the test passing —
never a file anyone edits.

The result lands in `services/orders-web/pacts/` and describes:

| Interaction | Provider state |
|---|---|
| `GET /products` → 200, a list | `products exist` |
| `GET /products` → 200, empty | `no products exist` |
| `GET /products/10` → 200 | `a product with the given id exists` (`id: 10`) |
| `GET /products/999` → 404 | `a product with the given id does not exist` (`id: 999`) |
| `POST /products` → 201 + `Location` | `the catalogue accepts new products` |

No Docker, no network, about a second.

### 2. Publish it

```bash
make broker-up
make publish
```

The contract is filed under an application **version** (the git SHA) and a
**branch**. Both matter later: the version is what `can-i-deploy` reasons
about, and the branch is how the provider decides which contracts are worth
verifying.

Browse it at <http://localhost:9292> — login `pact` / `pact`.

### 3. The provider verifies it

```bash
make provider-verify
```

[`BrokerPactVerificationTest`](services/product-service/src/test/java/com/example/products/BrokerPactVerificationTest.java)
pulls the contract from the broker and, for every interaction:

1. calls the `@State` method matching the consumer's `given(...)`,
2. replays the recorded request against a real Spring Boot instance,
3. checks the real response satisfies the consumer's matchers,

then publishes the result back to the broker.

Working offline? `make provider-verify-local` does the same thing straight from
the contract file on disk, no broker involved.

### 4. Ask before deploying

```bash
make can-i-deploy-provider
make record-provider

make can-i-deploy-consumer
make record-consumer
```

`can-i-deploy` cross-references what is already live in an environment against
the verification results on file, and exits non-zero if the combination is
unsafe. `record-deployment` then tells the broker what actually went live.

**Recording deployments is not optional.** `can-i-deploy` answers by looking at
what is *currently deployed*; with no deployment records the broker's picture of
production is empty and its answers are worthless.

---

## Watch it catch a real break

```bash
make break-contract
```

It renames the `name` field to `title` in the provider's JSON — a one-line
Jackson annotation, the kind of change that sails through review. Then it shows
you:

- the provider's own unit tests still **pass** (nothing there knows anyone
  depends on that field being called `name`),
- the code compiles,
- and Pact fails the build anyway:

```
Failures:
1) Verifying a pact between orders-web and product-service
   - a request to create a product has a matching body
   1.1) body: $  Actual map is missing the following keys: name
```

It names the consumer, the interaction, and the exact field. Run
`make fix-contract` to revert.

---

## Kubernetes: the gate with teeth

```bash
make k8s-demo
```

This creates a kind cluster, side-loads the images, deploys the broker, runs
the full contract loop against it, and then deploys both services with Helm.

The interesting part is what happens on a bad version:

```console
$ helm upgrade --install orders-web charts/orders-web --set appVersion=v99-unverified ...

Error: UPGRADE FAILED: pre-upgrade hooks failed:
  resource Job/pact-demo/orders-web-can-i-deploy not ready. status: Failed

$ kubectl logs -n pact-demo job/orders-web-can-i-deploy
Computer says no ¯\_(ツ)_/¯
No pacts or verifications have been published for version v99-unverified of orders-web
```

The rollout never starts, and the previously verified pods keep serving. A red
CI build can be merged anyway; a failed pre-install hook cannot be deployed
past.

Each service is **its own Helm release**, deployed provider-first. That is not
an accident — see [docs/CONCEPTS.md](docs/CONCEPTS.md#why-providers-deploy-first).

---

## Repository map

```
services/
  orders-web/                  TypeScript consumer (Bun)
    src/clients/product-client.ts     ← the code the contract is about
    test/pact/…pact.test.ts           ← START HERE: the consumer test
  product-service/             Java provider (Spring Boot + Gradle)
    src/main/java/…/web/ProductController.java
    src/test/java/…/AbstractProviderContractTest.java   ← the @State handlers
    src/test/java/…/BrokerPactVerificationTest.java     ← broker-driven verification
    src/test/java/…/LocalPactFilesVerificationTest.java ← offline verification

charts/
  pact-broker/                 the broker, as its own release
  pact-contract-gate/          Helm *library* chart: the can-i-deploy gate
  product-service/             provider chart (gated)
  orders-web/                  consumer chart (gated)

scripts/                       every step of the lifecycle, as small scripts
docs/                          concepts, a hands-on lab, troubleshooting
.github/workflows/             CI that runs this whole thing on every push
docker-compose.yml             broker + postgres (+ both services, profile "apps")
Makefile                       the entry point for everything
```

### Suggested reading order

1. [`product-client.pact.test.ts`](services/orders-web/test/pact/product-client.pact.test.ts) — what a contract test looks like
2. [`AbstractProviderContractTest.java`](services/product-service/src/test/java/com/example/products/AbstractProviderContractTest.java) — the other half
3. [`docs/CONCEPTS.md`](docs/CONCEPTS.md) — why any of it is shaped this way
4. [`charts/pact-contract-gate/templates/_gate.tpl`](charts/pact-contract-gate/templates/_gate.tpl) — turning a check into a control
5. [`docs/LAB.md`](docs/LAB.md) — exercises to do yourself

---

## Common commands

```bash
make                      # list every target
make up                   # run both services + broker locally
make down

make consumer-test        # contract tests → writes the pact
make provider-verify-local  # verify it, no broker needed
make provider-verify      # verify from the broker, publish results

make broker-open          # the broker UI
make broker-clean         # wipe all contracts and results

make helm-lint            # lint + render every chart
make k8s-demo             # the whole thing on Kubernetes
make kind-down            # delete the cluster

make clean-all
```

Simulate a new release by overriding the version:

```bash
make demo GIT_COMMIT=v2
```

---

## Where things run

| | URL | Notes |
|---|---|---|
| Pact Broker | <http://localhost:9292> | `pact` / `pact`; browsing is open |
| orders-web | <http://localhost:3000/orders/ORD-1001> | after `make up` |
| product-service | <http://localhost:8080/products> | after `make up` |

`ORD-1003` deliberately references a product that does not exist, so you can see
the 404 path end to end.

---

## Further reading

- [docs/CONCEPTS.md](docs/CONCEPTS.md) — matchers, provider states, versioning,
  `can-i-deploy`, and the mistakes that bite first
- [docs/LAB.md](docs/LAB.md) — guided exercises
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) — every error we hit
  building this, and its cause
- [Pact documentation](https://docs.pact.io)

---

## A note on the credentials in this repo

The broker username and password are `pact` / `pact`, in plain text, in git.
That is deliberate: they are demo credentials for a broker that only ever runs
on your laptop, and having them visible means nobody is tempted to reuse a real
one. For anything else, use `pactBroker.existingSecret` in the charts and a
token in CI — both are already wired up.
