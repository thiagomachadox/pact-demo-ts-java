# Helm charts

Four charts, three of them installable:

| Chart | Type | What it is |
|---|---|---|
| `pact-broker` | application | The broker and its Postgres. Shared infrastructure. |
| `pact-contract-gate` | **library** | The `can-i-deploy` gate. Renders nothing on its own. |
| `product-service` | application | The Java provider, gated. |
| `orders-web` | application | The TypeScript consumer, gated. |

## Install

```bash
# Once, as infrastructure
helm install pact-broker charts/pact-broker -n pact-demo --create-namespace --wait

# Resolve the library chart into the service charts
(cd charts/product-service && helm dependency build)
(cd charts/orders-web     && helm dependency build)

# Provider first — see below
helm upgrade --install product-service charts/product-service -n pact-demo \
  --set appVersion=$(git rev-parse --short=12 HEAD) --wait
helm upgrade --install orders-web charts/orders-web -n pact-demo \
  --set appVersion=$(git rev-parse --short=12 HEAD) --wait
```

Or just `make helm-broker helm-install`.

## Three releases, not one umbrella

Each service is deployed independently, and that is the point rather than an
oversight.

- **The broker is separate** because it is infrastructure that outlives any
  service — and because a release cannot gate itself on a broker that the same
  release has not created yet. Helm runs pre-install hooks *before* ordinary
  resources, so a bundled broker would not exist when the gate ran.
- **The services are separate** because independent deployability is exactly
  what contract testing buys you. Bundling them into one atomic release would
  technically dodge the ordering question and quietly give that up.

**Providers deploy first.** On a fresh environment the consumer's gate refuses
until a verified provider version is recorded as deployed. That is the correct
answer — a consumer expecting a response nobody is there to give is a broken
deploy.

## The gate

`pact-contract-gate` is a Helm library chart: it exports named templates and
renders nothing itself. Both service charts depend on it, so they are gated by
identical logic instead of two drifting copies of a Job spec.

| Hook | Weight | Purpose |
|---|---|---|
| `pre-install,pre-upgrade` | `-20` | broker credentials Secret |
| `pre-install,pre-upgrade` | `-10` | `can-i-deploy` — **fails the release** if the answer is no |
| `post-install,post-upgrade` | `5` | `record-deployment` |

The Secret is a hook too, at an earlier weight: pre-install hooks run before
ordinary resources exist, so a plain Secret would not be there when the gate
needs it.

Disable the gate with `--set contractGate.enabled=false` (useful for a first
bootstrap of a brand-new environment).

## Values you will actually change

```yaml
appVersion: dev-local              # MUST match the version published to the broker
environment: production            # the broker environment being deployed to

image:
  registry: ghcr.io/your-org       # empty for local/kind images
  tag: dev

pactBroker:
  url: http://pact-broker:9292
  existingSecret: ""               # use this instead of username/password
```

`appVersion` is the one that catches people out. `can-i-deploy` matches it
exactly against the broker; deploying `v2` when the broker only knows `v1` is
not "unverified", it is "never heard of it", and the gate refuses either way.

## Production notes

These charts are demo-shaped but not toy-shaped. Already included: non-root
containers, dropped capabilities, read-only root filesystems with a writable
`/tmp`, resource requests and limits, liveness/readiness/startup probes, and
graceful shutdown.

Before using them for real:

- Set `pactBroker.existingSecret` and stop shipping `pact`/`pact` in values.
- Turn on `postgres.persistence.enabled` for the broker, or point it at a
  managed database.
- Add a PodDisruptionBudget and anti-affinity if you care about availability.
- Put the broker behind TLS and use a token instead of basic auth.
