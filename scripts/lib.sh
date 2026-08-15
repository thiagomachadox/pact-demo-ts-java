#!/usr/bin/env bash
# Shared configuration and helpers for every script in this directory.
# Source it, do not execute it.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Optional local overrides. See .env.example.
if [[ -f "$REPO_ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.env"
  set +a
fi

# ---- Participants -----------------------------------------------------------
# "Pacticipant" is Pact's word for an application in the broker. The names must
# match the ones baked into the tests, or the broker silently grows duplicates.
CONSUMER_NAME="${CONSUMER_NAME:-orders-web}"
PROVIDER_NAME="${PROVIDER_NAME:-product-service}"

# ---- Broker -----------------------------------------------------------------
PACT_BROKER_BASE_URL="${PACT_BROKER_BASE_URL:-http://localhost:9292}"
PACT_BROKER_USERNAME="${PACT_BROKER_USERNAME:-pact}"
PACT_BROKER_PASSWORD="${PACT_BROKER_PASSWORD:-pact}"
PACT_CLI_IMAGE="${PACT_CLI_IMAGE:-pactfoundation/pact-cli:1.5.0.5}"

DEPLOY_ENVIRONMENT="${DEPLOY_ENVIRONMENT:-production}"

# ---- Version identity -------------------------------------------------------
# Every pact and every verification result is filed under an application
# version. Using the git SHA is what lets `can-i-deploy` reason about a
# *specific build* instead of a hand-wavy "latest".
_git() { git -C "$REPO_ROOT" "$@" 2>/dev/null; }

# Take the first line and strip whitespace. Several git commands print a
# placeholder on stdout *and* exit non-zero (a repo with no commits yet answers
# `rev-parse --abbrev-ref HEAD` with the literal "HEAD"), which would otherwise
# smuggle a newline into a broker version and produce very confusing errors.
_clean() { head -n 1 | tr -d '[:space:]'; }

if [[ -z "${GIT_COMMIT:-}" ]]; then
  GIT_COMMIT="$(_git rev-parse --short=12 HEAD | _clean || true)"
  GIT_COMMIT="${GIT_COMMIT:-dev-local}"
fi

if [[ -z "${GIT_BRANCH:-}" ]]; then
  # `branch --show-current` is the only one of these that behaves on a fresh
  # repo: it prints the branch name and exits 0 even with no commits, and
  # prints nothing at all when HEAD is detached.
  GIT_BRANCH="$(_git branch --show-current | _clean || true)"
  GIT_BRANCH="${GIT_BRANCH:-main}"
fi

# ---- Output -----------------------------------------------------------------
if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_BLUE=$'\033[34m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""
fi

step() { printf '\n%s==> %s%s\n' "$C_BOLD$C_BLUE" "$*" "$C_RESET"; }
info() { printf '%s    %s%s\n' "$C_DIM" "$*" "$C_RESET"; }
ok()   { printf '%s  ✓ %s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
warn() { printf '%s  ! %s%s\n' "$C_YELLOW" "$*" "$C_RESET"; }
fail() { printf '%s  ✗ %s%s\n' "$C_RED" "$*" "$C_RESET" >&2; exit 1; }

require() {
  command -v "$1" >/dev/null 2>&1 || fail "'$1' is required but not on PATH."
}

# ---- Pact CLI ---------------------------------------------------------------
# Runs the Pact CLI in Docker so nobody has to install Ruby to follow along.
#
# The URL rewrite matters: inside the CLI container, "localhost" is the
# container itself, not your machine. Rewriting to host.docker.internal makes
# the container reach whatever is published on the host's port — which works
# identically whether that port belongs to the docker-compose broker or to a
# `kubectl port-forward` into a cluster. (Docker Desktop provides that hostname
# natively; --add-host is what makes it resolve on Linux.)
#
# Point PACT_BROKER_BASE_URL at a real host — PactFlow, a shared broker — and
# this rewrite gets out of the way entirely.
pact_cli() {
  require docker

  local url="$PACT_BROKER_BASE_URL"
  local -a docker_args=(--rm)

  if [[ "$url" =~ ^https?://(localhost|127\.0\.0\.1)(:|/|$) ]]; then
    url="${url/\/\/localhost///host.docker.internal}"
    url="${url/\/\/127.0.0.1///host.docker.internal}"
    docker_args+=(--add-host "host.docker.internal:host-gateway")
  fi

  docker_args+=(
    -v "$REPO_ROOT:/work" -w /work
    -e PACT_BROKER_BASE_URL="$url"
    -e PACT_BROKER_USERNAME="$PACT_BROKER_USERNAME"
    -e PACT_BROKER_PASSWORD="$PACT_BROKER_PASSWORD"
  )
  if [[ -n "${PACT_BROKER_TOKEN:-}" ]]; then
    docker_args+=(-e PACT_BROKER_TOKEN="$PACT_BROKER_TOKEN")
  fi

  docker run "${docker_args[@]}" "$PACT_CLI_IMAGE" "$@"
}

# Blocks until the broker answers its heartbeat, so scripts do not race a
# still-booting container.
wait_for_broker() {
  local attempts="${1:-60}"
  local url="$PACT_BROKER_BASE_URL/diagnostic/status/heartbeat"

  for ((i = 1; i <= attempts; i++)); do
    if curl -fsS --max-time 3 "$url" >/dev/null 2>&1; then
      ok "Pact Broker is up at $PACT_BROKER_BASE_URL"
      return 0
    fi
    [[ $i -eq 1 ]] && info "Waiting for the broker at $PACT_BROKER_BASE_URL ..."
    sleep 2
  done
  fail "Broker did not become healthy after $((attempts * 2))s. Try: make broker-logs"
}
