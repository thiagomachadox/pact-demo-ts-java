#!/usr/bin/env bash
#
# Tells the broker that a version is now running in an environment.
#
# This is the step teams skip, and skipping it quietly breaks everything else:
# `can-i-deploy` decides whether you are safe by looking at what is *currently
# deployed*. If nobody records deployments, the broker's picture of production
# is empty and its answers are meaningless.
#
# Run it AFTER the deploy succeeds, never before.
#
# Usage: scripts/record-deployment.sh <pacticipant> [version] [environment]

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

PACTICIPANT="${1:-}"
VERSION="${2:-$GIT_COMMIT}"
ENVIRONMENT="${3:-$DEPLOY_ENVIRONMENT}"

[[ -n "$PACTICIPANT" ]] || fail "Usage: $0 <pacticipant> [version] [environment]"

step "Recording deployment: $PACTICIPANT @ $VERSION -> $ENVIRONMENT"

wait_for_broker

# The broker automatically marks the previously deployed version of this
# pacticipant in this environment as no longer current, so the "what is live
# right now" view stays accurate without any bookkeeping on our side.
pact_cli broker record-deployment \
  --pacticipant "$PACTICIPANT" \
  --version "$VERSION" \
  --environment "$ENVIRONMENT"

ok "$PACTICIPANT $VERSION is now recorded as deployed to $ENVIRONMENT"
