# =============================================================================
# orders-web — the TypeScript consumer
# =============================================================================
# Debian, not Alpine, on purpose. Pact's engine is a Rust library loaded through
# N-API and its prebuilt binaries are linked against glibc; on musl they fail at
# require() time with a confusing "cannot open shared object file". The runtime
# stage does not need Pact at all, but keeping both stages on the same libc
# means "works in test, works in prod".

# ---- deps -------------------------------------------------------------------
FROM oven/bun:1.3.9-debian AS deps
WORKDIR /app

# Only the manifests, so this layer is reused until dependencies actually change.
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile

# ---- test -------------------------------------------------------------------
# Runs the consumer contract tests and leaves the generated pact in /app/pacts.
# Build with `--target test` to run the suite inside Docker, or extract the
# contract with `docker build --target test --output type=local,dest=./out .`
FROM deps AS test
COPY tsconfig.json ./
COPY src ./src
COPY test ./test
RUN bun test

# ---- runtime ----------------------------------------------------------------
FROM oven/bun:1.3.9-debian AS runtime
WORKDIR /app

ENV NODE_ENV=production \
    PORT=3000 \
    PRODUCT_SERVICE_URL=http://product-service:8080

# Production dependencies only. orders-web currently has none at runtime —
# Bun's built-in fetch and Bun.serve cover everything — so this resolves to an
# empty tree, and the image stays tiny. It is here so adding a real dependency
# later does not silently break the image.
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile --production && rm -rf /root/.bun/install/cache

COPY tsconfig.json ./
COPY src ./src

# The base image ships a non-root `bun` user. Running as root in Kubernetes is
# the kind of thing that shows up in a security review two weeks before launch.
USER bun

EXPOSE 3000

HEALTHCHECK --interval=15s --timeout=3s --start-period=5s --retries=3 \
    CMD bun --eval "fetch('http://127.0.0.1:'+(Bun.env.PORT??3000)+'/health/live').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

CMD ["bun", "run", "src/index.ts"]
