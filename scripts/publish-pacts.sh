#!/usr/bin/env bash
#
# Publishes the contracts produced by the consumer's test run to the broker.
#
# This is the handover point of the whole workflow: until a contract is in the
# broker, the provider has no way to know it exists.
#
# Usage: scripts/publish-pacts.sh

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

PACT_DIR="services/orders-web/pacts"

step "Publishing contracts to the Pact Broker"
info "consumer version : $GIT_COMMIT"
info "branch           : $GIT_BRANCH"
info "broker           : $PACT_BROKER_BASE_URL"

if [[ ! -d "$REPO_ROOT/$PACT_DIR" ]] || [[ -z "$(ls -A "$REPO_ROOT/$PACT_DIR" 2>/dev/null)" ]]; then
  fail "No contracts in $PACT_DIR. Generate them first with: make consumer-test"
fi

for pact in "$REPO_ROOT/$PACT_DIR"/*.json; do
  info "found $(basename "$pact")"
done

wait_for_broker

# --branch records which line of development this contract came from. It is
# what lets the provider ask for "the latest contract from the consumer's main
# branch" rather than verifying every contract that ever existed.
pact_cli broker publish "$PACT_DIR" \
  --consumer-app-version "$GIT_COMMIT" \
  --branch "$GIT_BRANCH"

ok "Contracts published as $CONSUMER_NAME version $GIT_COMMIT"
info "Browse them at $PACT_BROKER_BASE_URL"
