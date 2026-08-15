#!/usr/bin/env bash
#
# The whole contract-testing lifecycle, in order, with commentary.
#
# Run this once and you have seen everything the tooling does. Each step is a
# single Make target, so afterwards you can replay any stage on its own.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$REPO_ROOT"

banner() {
  printf '\n%s%s\n' "$C_BOLD" "────────────────────────────────────────────────────────────────"
  printf '  %s\n' "$1"
  printf '%s%s\n' "────────────────────────────────────────────────────────────────" "$C_RESET"
  [[ -n "${2:-}" ]] && printf '%s  %s%s\n' "$C_DIM" "$2" "$C_RESET"
  return 0
}

printf '\n%sPact contract-testing walkthrough%s\n' "$C_BOLD" "$C_RESET"
info "application version : $GIT_COMMIT"
info "branch              : $GIT_BRANCH"
info "environment         : $DEPLOY_ENVIRONMENT"

# -----------------------------------------------------------------------------
banner "1/6  Start the Pact Broker" \
  "The system of record for contracts and verification results."
docker compose up -d
wait_for_broker

# -----------------------------------------------------------------------------
banner "2/6  Consumer tests  (TypeScript / Bun)" \
  "Runs orders-web's real HTTP client against a Pact mock. The contract is a by-product."
(cd services/orders-web && bun run test:pact)
ok "Contract written to services/orders-web/pacts/"

# -----------------------------------------------------------------------------
banner "3/6  Publish the contract" \
  "Until this happens, the provider has no way to know the contract exists."
./scripts/publish-pacts.sh

# -----------------------------------------------------------------------------
banner "4/6  Provider verification  (Java / Spring Boot)" \
  "Replays every interaction against a real product-service and reports back."
(cd services/product-service && ./gradlew --no-daemon --console=plain pactVerifyBroker)
ok "Verification results published for $PROVIDER_NAME $GIT_COMMIT"

# -----------------------------------------------------------------------------
banner "5/6  The deployment gate" \
  "can-i-deploy refuses to say yes unless every relevant contract is verified."
./scripts/can-i-deploy.sh "$PROVIDER_NAME" "$GIT_COMMIT" "$DEPLOY_ENVIRONMENT"
./scripts/record-deployment.sh "$PROVIDER_NAME" "$GIT_COMMIT" "$DEPLOY_ENVIRONMENT"

./scripts/can-i-deploy.sh "$CONSUMER_NAME" "$GIT_COMMIT" "$DEPLOY_ENVIRONMENT"
./scripts/record-deployment.sh "$CONSUMER_NAME" "$GIT_COMMIT" "$DEPLOY_ENVIRONMENT"

# -----------------------------------------------------------------------------
banner "6/6  Done"
ok "Both applications are verified and recorded as deployed to $DEPLOY_ENVIRONMENT"
printf '\n'
info "Explore the result:"
info "  $PACT_BROKER_BASE_URL          the broker UI (login: pact / pact)"
info "  make break-contract            watch Pact catch a breaking change"
info "  make up                        run both services for real"
info "  make k8s-demo                  do all of this on Kubernetes"
printf '\n'
