# =============================================================================
# Pact contract-testing demo — one entry point for everything
# =============================================================================
#
#   make            list every target
#   make demo       the whole happy path, start to finish
#   make k8s-demo   the same thing, deployed to a local Kubernetes cluster
#
SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# ---- Identity ---------------------------------------------------------------
# Every contract and verification result in the broker is filed under an
# application version. The git SHA is what makes `can-i-deploy` able to reason
# about a specific build. Override on the command line to simulate a new
# release:  make demo GIT_COMMIT=v2
GIT_COMMIT ?= $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo dev-local)
GIT_BRANCH ?= $(shell git branch --show-current 2>/dev/null || echo main)
DEPLOY_ENVIRONMENT ?= production
PACT_BROKER_BASE_URL ?= http://localhost:9292

export GIT_COMMIT GIT_BRANCH DEPLOY_ENVIRONMENT PACT_BROKER_BASE_URL

CONSUMER := orders-web
PROVIDER := product-service

CONSUMER_DIR := services/orders-web
PROVIDER_DIR := services/product-service

IMAGE_TAG ?= dev
KIND_CLUSTER ?= pact-demo
K8S_NAMESPACE ?= pact-demo

GRADLEW := ./gradlew --no-daemon --console=plain

# =============================================================================
# Help
# =============================================================================
.PHONY: help
help: ## Show this help
	@echo ""
	@echo "  Pact contract-testing demo"
	@echo "  version: $(GIT_COMMIT)   branch: $(GIT_BRANCH)"
	@echo ""
	@awk 'BEGIN {FS = ":.*?## "} \
		/^# ==== / {printf "\n\033[1m%s\033[0m\n", substr($$0, 8)} \
		/^[a-zA-Z0-9_-]+:.*?## / {printf "  \033[36m%-24s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@echo ""

# ==== Setup
.PHONY: install
install: ## Install consumer dependencies
	cd $(CONSUMER_DIR) && bun install

.PHONY: check-tools
check-tools: ## Verify the tools this demo needs are installed
	@missing=0; \
	for t in docker bun java git; do \
	  command -v $$t >/dev/null 2>&1 || { echo "  MISSING: $$t"; missing=1; }; \
	done; \
	for t in kubectl helm kind; do \
	  command -v $$t >/dev/null 2>&1 || echo "  optional (Kubernetes targets only): $$t"; \
	done; \
	docker info >/dev/null 2>&1 || { echo "  Docker daemon is not running"; missing=1; }; \
	[ $$missing -eq 0 ] && echo "  All required tools present." || exit 1

# ==== Pact Broker
.PHONY: broker-up
broker-up: ## Start the Pact Broker + Postgres
	docker compose up -d
	@./scripts/wait-for-broker.sh

.PHONY: broker-down
broker-down: ## Stop the broker (keeps its data)
	docker compose down

.PHONY: broker-clean
broker-clean: ## Stop the broker and DELETE all contracts and results
	docker compose down -v

.PHONY: broker-logs
broker-logs: ## Tail the broker logs
	docker compose logs -f pact-broker

.PHONY: broker-open
broker-open: ## Open the broker UI in a browser
	@echo "Opening $(PACT_BROKER_BASE_URL) (login: pact / pact)"
	@open $(PACT_BROKER_BASE_URL) 2>/dev/null || xdg-open $(PACT_BROKER_BASE_URL) 2>/dev/null || true

# ==== Consumer side (TypeScript)
.PHONY: consumer-unit
consumer-unit: ## Run the consumer's plain unit tests
	cd $(CONSUMER_DIR) && bun run test:unit

.PHONY: consumer-test
consumer-test: ## Run the consumer contract tests -> writes the pact file
	cd $(CONSUMER_DIR) && bun run test:pact
	@echo ""
	@echo "  Contract written to $(CONSUMER_DIR)/pacts/"

.PHONY: publish
publish: ## Publish the consumer's contracts to the broker
	./scripts/publish-pacts.sh

# ==== Provider side (Java)
.PHONY: provider-test
provider-test: ## Run the provider's plain unit tests
	cd $(PROVIDER_DIR) && $(GRADLEW) test

.PHONY: provider-verify-local
provider-verify-local: ## Verify the pact file on disk (no broker needed)
	cd $(PROVIDER_DIR) && $(GRADLEW) pactVerifyLocal

.PHONY: provider-verify
provider-verify: ## Verify contracts from the broker and publish results
	cd $(PROVIDER_DIR) && $(GRADLEW) pactVerifyBroker

# ==== Deployment gating
.PHONY: can-i-deploy-consumer
can-i-deploy-consumer: ## Ask the broker whether the consumer is safe to deploy
	./scripts/can-i-deploy.sh $(CONSUMER) $(GIT_COMMIT) $(DEPLOY_ENVIRONMENT)

.PHONY: can-i-deploy-provider
can-i-deploy-provider: ## Ask the broker whether the provider is safe to deploy
	./scripts/can-i-deploy.sh $(PROVIDER) $(GIT_COMMIT) $(DEPLOY_ENVIRONMENT)

.PHONY: record-consumer
record-consumer: ## Record the consumer as deployed
	./scripts/record-deployment.sh $(CONSUMER) $(GIT_COMMIT) $(DEPLOY_ENVIRONMENT)

.PHONY: record-provider
record-provider: ## Record the provider as deployed
	./scripts/record-deployment.sh $(PROVIDER) $(GIT_COMMIT) $(DEPLOY_ENVIRONMENT)

# ==== Containers
.PHONY: images
images: ## Build both service images
	docker build -t pact-demo/$(PROVIDER):$(IMAGE_TAG) --target runtime $(PROVIDER_DIR)
	docker build -t pact-demo/$(CONSUMER):$(IMAGE_TAG) --target runtime $(CONSUMER_DIR)

.PHONY: up
up: ## Run the whole stack locally (broker + both services)
	docker compose --profile apps up -d --build
	@echo ""
	@echo "  orders-web       http://localhost:3000/orders/ORD-1001"
	@echo "  product-service  http://localhost:8080/products"
	@echo "  pact broker      $(PACT_BROKER_BASE_URL)"

.PHONY: down
down: ## Stop the whole stack
	docker compose --profile apps down

.PHONY: ps
ps: ## Show stack status
	docker compose --profile apps ps

# ==== The demo
.PHONY: demo
demo: ## Run the complete contract-testing lifecycle end to end
	@./scripts/demo.sh

.PHONY: break-contract
break-contract: ## Introduce a breaking provider change and watch Pact catch it
	@./scripts/break-contract.sh break

.PHONY: fix-contract
fix-contract: ## Undo the breaking change
	@./scripts/break-contract.sh fix

# ==== Kubernetes
.PHONY: kind-up
kind-up: ## Create the local kind cluster
	./scripts/kind-up.sh

.PHONY: kind-load
kind-load: images ## Build images and load them into the kind cluster
	kind load docker-image pact-demo/$(PROVIDER):$(IMAGE_TAG) --name $(KIND_CLUSTER)
	kind load docker-image pact-demo/$(CONSUMER):$(IMAGE_TAG) --name $(KIND_CLUSTER)
	docker pull -q pactfoundation/pact-cli:1.5.0.5
	kind load docker-image pactfoundation/pact-cli:1.5.0.5 --name $(KIND_CLUSTER)

.PHONY: helm-deps
helm-deps: ## Resolve the charts' library-chart dependency
	cd charts/product-service && helm dependency build
	cd charts/orders-web && helm dependency build

.PHONY: helm-lint
helm-lint: helm-deps ## Lint and render every chart
	@for c in pact-broker product-service orders-web; do \
	  helm lint charts/$$c || exit 1; \
	  helm template $$c charts/$$c > /dev/null || exit 1; \
	done; echo "  all charts lint and render cleanly"

.PHONY: helm-broker
helm-broker: ## Install the Pact Broker into the cluster
	helm upgrade --install pact-broker charts/pact-broker \
		--namespace $(K8S_NAMESPACE) --create-namespace \
		--set "extraBaseUrls[0]=http://host.docker.internal:9292" \
		--wait --timeout 5m

.PHONY: helm-install
helm-install: helm-deps ## Deploy both services, provider first (each gated)
	helm upgrade --install product-service charts/product-service \
		--namespace $(K8S_NAMESPACE) \
		--set image.tag=$(IMAGE_TAG) --set appVersion=$(GIT_COMMIT) \
		--set environment=$(DEPLOY_ENVIRONMENT) --wait --timeout 6m
	helm upgrade --install orders-web charts/orders-web \
		--namespace $(K8S_NAMESPACE) \
		--set image.tag=$(IMAGE_TAG) --set appVersion=$(GIT_COMMIT) \
		--set environment=$(DEPLOY_ENVIRONMENT) --wait --timeout 6m

.PHONY: helm-uninstall
helm-uninstall: ## Remove the service releases (leaves the broker)
	-helm uninstall orders-web --namespace $(K8S_NAMESPACE)
	-helm uninstall product-service --namespace $(K8S_NAMESPACE)

.PHONY: k8s-demo
k8s-demo: ## Full Kubernetes walkthrough: cluster -> images -> contracts -> deploy
	@./scripts/k8s-demo.sh

.PHONY: k8s-status
k8s-status: ## Show what is running in the cluster
	kubectl get pods,svc -n $(K8S_NAMESPACE)

.PHONY: kind-down
kind-down: ## Delete the kind cluster
	kind delete cluster --name $(KIND_CLUSTER)

# ==== Housekeeping
.PHONY: clean
clean: ## Remove build output and generated contracts
	rm -rf $(CONSUMER_DIR)/pacts $(CONSUMER_DIR)/node_modules
	cd $(PROVIDER_DIR) && $(GRADLEW) clean || true

.PHONY: clean-all
clean-all: clean broker-clean ## Everything above, plus the broker's data
	@echo "  Clean."
