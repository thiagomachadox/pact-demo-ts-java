#!/usr/bin/env bash
#
# The contract-testing lifecycle, on Kubernetes.
#
# Same story as `make demo`, but the deployment step is a real `helm upgrade`
# whose pre-install hook refuses to proceed unless the broker says the version
# is safe. That hook is the whole point: a red CI build can be merged anyway,
# a failed pre-install hook cannot be deployed past.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$REPO_ROOT"

CLUSTER="${KIND_CLUSTER:-pact-demo}"
NAMESPACE="${K8S_NAMESPACE:-pact-demo}"
IMAGE_TAG="${IMAGE_TAG:-dev}"
BROKER_PORT=9292

require kind
require kubectl
require helm
require docker

PORT_FORWARD_PID=""
cleanup() {
  if [[ -n "$PORT_FORWARD_PID" ]] && kill -0 "$PORT_FORWARD_PID" 2>/dev/null; then
    kill "$PORT_FORWARD_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

banner() {
  printf '\n%s%s\n' "$C_BOLD" "────────────────────────────────────────────────────────────────"
  printf '  %s\n' "$1"
  printf '%s%s\n' "────────────────────────────────────────────────────────────────" "$C_RESET"
  [[ -n "${2:-}" ]] && printf '%s  %s%s\n' "$C_DIM" "$2" "$C_RESET"
  return 0
}

printf '\n%sPact on Kubernetes%s\n' "$C_BOLD" "$C_RESET"
info "cluster     : kind-$CLUSTER"
info "namespace   : $NAMESPACE"
info "app version : $GIT_COMMIT"

# -----------------------------------------------------------------------------
banner "1/7  Free up port $BROKER_PORT" \
  "The local compose broker and the cluster's port-forward cannot both own it."
if lsof -nP -iTCP:"$BROKER_PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  if docker compose ps --services --filter status=running 2>/dev/null | grep -qx pact-broker; then
    warn "Stopping the docker-compose broker so the cluster's broker can use :$BROKER_PORT"
    docker compose down
  else
    fail "Port $BROKER_PORT is in use by something that is not this demo. Free it and retry."
  fi
fi
ok "Port $BROKER_PORT is free"

# -----------------------------------------------------------------------------
banner "2/7  Cluster and images" \
  "kind has no registry, so images are side-loaded straight into the node."
./scripts/kind-up.sh

step "Building images"
docker build -q -t "pact-demo/product-service:$IMAGE_TAG" --target runtime services/product-service
docker build -q -t "pact-demo/orders-web:$IMAGE_TAG" --target runtime services/orders-web

step "Loading images into the cluster"
kind load docker-image "pact-demo/product-service:$IMAGE_TAG" --name "$CLUSTER"
kind load docker-image "pact-demo/orders-web:$IMAGE_TAG" --name "$CLUSTER"
# The hook Jobs pull this one; pre-loading keeps the gate from waiting on a pull.
docker pull -q "${PACT_CLI_IMAGE}" >/dev/null
kind load docker-image "${PACT_CLI_IMAGE}" --name "$CLUSTER"
ok "Images available in the cluster"

# -----------------------------------------------------------------------------
step "Resolving chart dependencies"
(cd charts/product-service && helm dependency build >/dev/null)
(cd charts/orders-web && helm dependency build >/dev/null)
ok "Library chart wired into both service charts"

banner "3/7  Deploy the Pact Broker" \
  "Its own release: shared infrastructure, and a release cannot gate itself on a broker it has not created yet."
# extraBaseUrls: the Pact CLI runs in a container and reaches the port-forward
# via host.docker.internal, so the broker must accept and advertise that name
# too — otherwise it hands back HAL links the CLI cannot follow.
helm upgrade --install pact-broker charts/pact-broker \
  --namespace "$NAMESPACE" --create-namespace \
  --set "extraBaseUrls[0]=http://host.docker.internal:$BROKER_PORT" \
  --wait --timeout 5m
ok "Broker deployed"

step "Port-forwarding the broker to localhost:$BROKER_PORT"
kubectl port-forward -n "$NAMESPACE" "svc/pact-broker" "$BROKER_PORT:9292" >/dev/null 2>&1 &
PORT_FORWARD_PID=$!
wait_for_broker 60

# -----------------------------------------------------------------------------
banner "4/7  Publish the contract" \
  "Consumer tests run on your machine; the contract goes to the cluster's broker."
(cd services/orders-web && bun run test:pact)
./scripts/publish-pacts.sh

# -----------------------------------------------------------------------------
banner "5/7  Verify the contract" \
  "The provider replays every interaction and publishes the result."
(cd services/product-service && ./gradlew --no-daemon --console=plain pactVerifyBroker)
ok "Verification published for product-service $GIT_COMMIT"

# -----------------------------------------------------------------------------
banner "6/7  Deploy through the gate — provider first" \
  "Each service is its own release. Helm's pre-install hook runs can-i-deploy; no green contract, no rollout."

info "Order matters. On a fresh environment the consumer's gate refuses until a"
info "verified provider is actually deployed and recorded — which is the correct"
info "answer, not a bug. Providers go first."
printf '\n'

step "Deploying product-service (the provider)"
helm upgrade --install product-service charts/product-service \
  --namespace "$NAMESPACE" \
  --set image.tag="$IMAGE_TAG" \
  --set appVersion="$GIT_COMMIT" \
  --set environment="$DEPLOY_ENVIRONMENT" \
  --wait --timeout 6m
ok "product-service deployed; its post-install hook recorded it in $DEPLOY_ENVIRONMENT"

step "Deploying orders-web (the consumer)"
info "Its gate can now find a verified, deployed provider to check against."
helm upgrade --install orders-web charts/orders-web \
  --namespace "$NAMESPACE" \
  --set image.tag="$IMAGE_TAG" \
  --set appVersion="$GIT_COMMIT" \
  --set environment="$DEPLOY_ENVIRONMENT" \
  --wait --timeout 6m
ok "orders-web deployed"

# -----------------------------------------------------------------------------
banner "7/7  Check it actually works"
kubectl get pods -n "$NAMESPACE" -o wide
printf '\n'

step "Calling orders-web from inside the cluster"
# A throwaway pod, so this proves real in-cluster service discovery rather than
# something that only works through a port-forward.
kubectl run curl-probe -n "$NAMESPACE" --rm -i --restart=Never \
  --image=curlimages/curl:8.11.1 --quiet -- \
  curl -fsS "http://orders-web:3000/orders/ORD-1001"
printf '\n\n'

ok "orders-web priced an order using product-service, in the cluster"

printf '\n'
info "Explore:"
info "  kubectl get all -n $NAMESPACE"
info "  kubectl logs -n $NAMESPACE job/orders-web-can-i-deploy         # the gate's verdict"
info "  kubectl logs -n $NAMESPACE job/orders-web-record-deployment    # the deployment record"
info "  kubectl port-forward -n $NAMESPACE svc/pact-broker 9292:9292   # the broker UI"
info "  make kind-down                                                 # tear it all down"
printf '\n'
