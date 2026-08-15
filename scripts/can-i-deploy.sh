#!/usr/bin/env bash
#
# The deployment gate.
#
# Asks the broker: "if I put THIS version of THIS application into THAT
# environment, will every contract it participates in still hold?" The broker
# answers by cross-referencing the versions already deployed there against the
# verification results it has on file.
#
# A non-zero exit means: do not deploy. Wire this into your pipeline right
# before the deploy step and contract breakage stops being a production
# incident and starts being a red build.
#
# Usage: scripts/can-i-deploy.sh <pacticipant> [version] [environment]

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

PACTICIPANT="${1:-}"
VERSION="${2:-$GIT_COMMIT}"
ENVIRONMENT="${3:-$DEPLOY_ENVIRONMENT}"

[[ -n "$PACTICIPANT" ]] || fail "Usage: $0 <pacticipant> [version] [environment]"

step "can-i-deploy: $PACTICIPANT @ $VERSION -> $ENVIRONMENT"

wait_for_broker

# --retry-while-unknown handles the ordering race in a real pipeline: the
# consumer may have published a contract seconds ago and the provider's
# verification job may still be running. Rather than failing on "unknown", wait
# a bounded time for a real answer.
if pact_cli broker can-i-deploy \
  --pacticipant "$PACTICIPANT" \
  --version "$VERSION" \
  --to-environment "$ENVIRONMENT" \
  --retry-while-unknown 6 \
  --retry-interval 10; then
  ok "$PACTICIPANT $VERSION is safe to deploy to $ENVIRONMENT"
else
  printf '\n'
  fail "$PACTICIPANT $VERSION must NOT be deployed to $ENVIRONMENT.
    Some contract it participates in is unverified or failing.
    The table above shows exactly which pair is at fault."
fi
