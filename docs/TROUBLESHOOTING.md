# Troubleshooting

Every error in this document was hit while building this repo. The fixes are
already applied — this is here so that when you hit them in your own project,
you recognise them.

---

## `ECONNREFUSED localhost:9292` from the Pact CLI, when the broker is clearly up

```
ERROR: Error making request - Errno::ECONNREFUSED
Failed to open TCP connection to localhost:9292 (Connection refused)
```

…even though `curl http://localhost:9292` works fine, and even though you
passed `--broker-base-url http://pact-broker:9292` explicitly.

**Cause.** The Pact CLI is HAL-driven: it fetches the broker's index and then
*follows the links the broker returns*. The broker stamps its own
`PACT_BROKER_BASE_URL` into every link. If that says `http://localhost:9292` and
the CLI is running inside a container, "localhost" is the container itself.

Your `--broker-base-url` is only used for the first request. Every hop after it
comes from the broker.

**Fix.** `PACT_BROKER_BASE_URL` on the broker accepts a space-separated
allow-list; the broker echoes back whichever entry matches the request's `Host`
header. List every name the broker is reachable by:

```yaml
PACT_BROKER_BASE_URL: "http://localhost:9292 http://pact-broker:9292 http://host.docker.internal:9292"
```

In the Helm chart this is `extraBaseUrls`. Verify it:

```console
$ curl -s localhost:9292/diagnostic/status/heartbeat
{"ok":true,"_links":{"self":{"href":"http://localhost:9292/..."}}}

$ docker run --rm --add-host host.docker.internal:host-gateway --entrypoint sh \
    pactfoundation/pact-cli:1.5.0.5 \
    -c "wget -qO- http://host.docker.internal:9292/diagnostic/status/heartbeat"
{"ok":true,"_links":{"self":{"href":"http://host.docker.internal:9292/..."}}}
```

The link should change with the host you asked from. If it does not, the
allow-list is wrong.

---

## `Consumer version selector methods must be public and static`

```
java.lang.IllegalAccessException: Consumer version selector methods must be
public and static. Method consumerVersionSelectors is not accessible.
```

**Cause.** pact-jvm looks the method up reflectively. Package-private is not
enough, and nothing else about the test class requires `public`, so it is easy
to write it the "clean" way and be wrong.

**Fix.** Both the method and its declaring class:

```java
public class BrokerPactVerificationTest extends AbstractProviderContractTest {
    @PactBrokerConsumerVersionSelectors
    public static SelectorBuilder consumerVersionSelectors() { … }
}
```

---

## `Invoking state change method '…' failed` / no state method found

**Cause.** The `given(...)` string in the consumer and the `@State("...")`
string in the provider do not match **exactly**. They are compared as strings;
a trailing space or different capitalisation is a mismatch.

**Fix.** Copy-paste them. In a real codebase, put the state names in a shared
constants file if both sides live in one repo.

---

## Pact verification is skipped because Gradle thinks it is up to date

You change the contract, re-run `./gradlew pactVerifyLocal`, and Gradle reports
`UP-TO-DATE` without verifying anything.

**Cause.** The contract on disk changed but no Java source did, and Gradle's
up-to-date check does not know the contract is an input.

**Fix.** Already applied in `build.gradle.kts`:

```kotlin
tasks.register<Test>("pactVerifyLocal") {
    outputs.upToDateWhen { false }
}
```

---

## `can-i-deploy` refuses the consumer on a fresh environment

```
There is no verified pact between version dev-local of orders-web and a version
of product-service currently in production (no version is currently recorded as
deployed/released in this environment)
```

**This is not a bug.** The broker is telling you there is no provider deployed
for the consumer to be compatible *with*.

**Fix.** Deploy the provider first, record it, then deploy the consumer. See
[CONCEPTS.md](CONCEPTS.md#why-providers-deploy-first). If you are seeing this in
a pipeline, the pipeline has the two services in the wrong order.

A related case: `can-i-deploy` for a **provider** on an empty environment says
*yes* ("no missing dependencies"), because nothing depends on it yet. That is
also correct.

---

## `No pacts or verifications have been published for version X`

**Cause.** The version string you are gating on is not the version you
published under. `can-i-deploy` does exact matching — "never heard of it" is a
different answer from "unverified", and both fail.

**Fix.** Make one variable the source of truth for the version and pass it to
every step: consumer publish, provider verification (`pact.provider.version`),
`can-i-deploy`, and the chart's `appVersion`. In this repo that is
`GIT_COMMIT`, exported once by the Makefile.

---

## `bundler: command not found: /tmp/bin/pact`

**Cause.** Someone set `HOME=/tmp` on the `pactfoundation/pact-cli` container —
usually to work around this harmless warning:

```
error: could not lock config file /pact/.gitconfig: Permission denied
```

The CLI resolves its bundled gems relative to `HOME`, so moving `HOME` breaks it
entirely.

**Fix.** Do not override `HOME`, and do not override the container's user. The
gitconfig warning only appears when you run the image as a user that does not
own `/pact`, and it does not affect the result — the command still runs and
still gives the right answer.

---

## kind: `failed to remove control plane taint`

```
ERROR: failed to create cluster: failed to remove control plane taint:
error: taint "node-role.kubernetes.io/control-plane" not found
```

**Cause.** A `kubeadmConfigPatches` block setting `taints: []`. kind already
removes that taint on a single-node cluster; patching it away first means kind's
own removal step has nothing to remove and errors.

**Fix.** Delete the patch. A bare `- role: control-plane` schedules workloads
fine.

---

## Pact fails to load on Alpine

```
Error: cannot open shared object file
```

**Cause.** Pact's engine is a Rust library loaded through N-API, and its
prebuilt binaries link against glibc. Alpine uses musl.

**Fix.** Use a glibc base image for anything that runs Pact —
`oven/bun:1.3.9-debian` here, not `-alpine`.

---

## Port 9292 already in use

The compose broker and a `kubectl port-forward` of the in-cluster broker both
want it.

**Fix.** `make down` before `make k8s-demo`. (`scripts/k8s-demo.sh` detects this
and stops the compose broker for you, telling you it did.)

---

## The broker version is `dev-local` instead of a git SHA

**Cause.** The repo has no commits yet, so `git rev-parse HEAD` fails and the
scripts fall back to `dev-local`.

Related trap, already fixed in `scripts/lib.sh`: `git rev-parse --abbrev-ref
HEAD` prints the literal string `HEAD` **on stdout** *and* exits non-zero on a
fresh repo, so the obvious `$(git rev-parse --abbrev-ref HEAD || echo main)`
yields `"HEAD\nmain"` — a two-line branch name that produces spectacular
downstream errors. Use `git branch --show-current`, which exits 0 and prints
nothing useful-but-wrong.

---

## Verification passes locally but fails in CI

Usual suspects, in order of likelihood:

1. **Different consumer versions.** Locally you verify the contract on disk; CI
   verifies whatever the broker selectors pull in, which may include a contract
   from another branch or an older deployed version.
2. **Non-deterministic provider data.** A state handler that seeds
   `Instant.now()` while the contract pins a format, or an auto-increment id
   that differs between runs. `ProductRepository.resetToDefaults()` uses a fixed
   `SEED_TIME` for exactly this reason.
3. **Timezone.** A provider serialising local time instead of UTC passes on a
   laptop in UTC and fails on a CI runner that is not.

---

## Useful commands when stuck

```bash
make broker-logs                      # broker container logs
docker compose ps                     # what is actually running

# Ask the broker directly
curl -s -u pact:pact localhost:9292/pacticipants | python3 -m json.tool
curl -s -u pact:pact localhost:9292/environments | python3 -m json.tool

# Kubernetes
kubectl get pods -n pact-demo
kubectl logs -n pact-demo job/orders-web-can-i-deploy      # why a deploy was refused
kubectl describe job -n pact-demo orders-web-can-i-deploy

# Turn up Pact's own logging
PACT_LOG_LEVEL=debug bun run test:pact                     # consumer side
./gradlew pactVerifyLocal --info                           # provider side
```
