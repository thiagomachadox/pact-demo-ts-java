#!/usr/bin/env bash
# Blocks until the Pact Broker answers its heartbeat.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

wait_for_broker "${1:-60}"
