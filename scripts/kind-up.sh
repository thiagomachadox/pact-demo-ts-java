#!/usr/bin/env bash
#
# Creates (or reuses) the local kind cluster.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

CLUSTER="${KIND_CLUSTER:-pact-demo}"

require docker
require kind
require kubectl

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  ok "kind cluster '$CLUSTER' already exists"
else
  step "Creating kind cluster '$CLUSTER'"
  kind create cluster --name "$CLUSTER" --config "$REPO_ROOT/k8s/kind-cluster.yaml" --wait 120s
  ok "Cluster created"
fi

kubectl cluster-info --context "kind-$CLUSTER" >/dev/null
info "kubectl context: kind-$CLUSTER"
