# dev-wksp — build, push, and upgrade the toolchain image.
# See README.md and scripts/ for details.

SHELL := /bin/bash
.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

# --- paths / registry -------------------------------------------------------
DOCKERFILE := Dockerfile
SCRIPTS    := scripts

OWNER     ?= photodialectic
IMAGE     ?= dev-wksp
REGISTRY  ?= ghcr.io
REPO      ?= $(REGISTRY)/$(OWNER)/$(IMAGE)
TAG       ?= latest
PLATFORMS ?= linux/amd64,linux/arm64
DOCKER    ?= docker

# --- current pinned versions (read straight from the Dockerfile) -------------
CURRENT_NODE := $(shell awk '/^ARG NODE_VERSION=/{sub(/^ARG NODE_VERSION=/,"");print}' $(DOCKERFILE))
CURRENT_GO   := $(shell awk '/^ARG GO_VERSION=/{sub(/^ARG GO_VERSION=/,"");print}' $(DOCKERFILE))
CURRENT_TMUX := $(shell awk '/^ARG TMUX_VERSION=/{sub(/^ARG TMUX_VERSION=/,"");print}' $(DOCKERFILE))
CURRENT_HADOLINT := $(shell sed -nE 's|.*hadolint/hadolint/releases/download/(v[0-9.]+)/.*|\1|p' $(DOCKERFILE) | head -1)
CURRENT_NPM := $(shell python3 -c "import json;d=json.load(open('package.json'))['dependencies'];print(' '.join(f'{k}@{v}' for k,v in d.items()))")

# APPLY=1 writes changes; BUILD=1 writes changes and then builds the image.
_APPLY := $(if $(filter 1,$(BUILD)),1,$(APPLY))

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "Usage: make <target> [VAR=value]\n\n"} /^[a-zA-Z0-9_-]+:.*##/ {printf "  \033[1;36m%-14s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@printf "\nPinned versions (Dockerfile):\n"
	@printf "  Node   v%s\n" "$(CURRENT_NODE)"
	@printf "  Go     go%s\n" "$(CURRENT_GO)"
	@printf "  tmux   %s\n" "$(CURRENT_TMUX)"
	@printf "  hadolint %s\n" "$(CURRENT_HADOLINT)"
	@printf "  npm     %s\n" "$(CURRENT_NPM)"
	@printf "  python  %s\n" "$(shell tr '\n' ' ' < requirements.txt)"
	@printf "\nCommon knobs:\n"
	@printf "  VERSION=x    pin a target version (default: latest)\n"
	@printf "  APPLY=1      write changes (default: dry-run only)\n"
	@printf "  BUILD=1      write changes and build locally\n"
	@printf "  TAG=         image tag (default: latest)\n"
	@printf "  PLATFORMS=   buildx platforms (default: linux/amd64,linux/arm64)\n"

.PHONY: build
build: ## Build natively for the local arch (plain docker build, no buildx)
	$(DOCKER) build -t $(REPO):$(TAG) -f $(DOCKERFILE) .

.PHONY: buildx
buildx: ## Multi-arch build (local, no push)
	$(DOCKER) buildx build --platform $(PLATFORMS) -t $(REPO):$(TAG) -f $(DOCKERFILE) .

.PHONY: push
push: ## Multi-arch build and push to the registry
	$(DOCKER) buildx build --platform $(PLATFORMS) --push -t $(REPO):$(TAG) -f $(DOCKERFILE) .

.PHONY: login
login: ## Log in to the registry (uses GH_TOKEN or CR_PAT)
	@test -n "$${GH_TOKEN:-$${CR_PAT:-}}" || { echo "set GH_TOKEN or CR_PAT" >&2; exit 1; }
	@echo "$${GH_TOKEN:-$$CR_PAT}" | $(DOCKER) login $(REGISTRY) -u $(OWNER) --password-stdin

.PHONY: verify
verify: ## Check required tools are available
	@command -v python3 >/dev/null || echo "missing: python3"
	@command -v curl    >/dev/null || echo "missing: curl"
	@command -v jq      >/dev/null || echo "missing: jq"
	@command -v $(DOCKER) >/dev/null || echo "missing: $(DOCKER)"
	@$(DOCKER) buildx version >/dev/null 2>&1 || echo "note: buildx not available (needed for buildx/push)"
	@echo "verify ok"

.PHONY: upgrade
upgrade: ## Dry-run all six pinned upgrades (APPLY=1 write; BUILD=1 write+build)
	@VERSION="" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-node.sh"
	@VERSION="" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-go.sh"
	@VERSION="" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-tmux.sh"
	@VERSION="" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-hadolint.sh"
	@APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-npm.sh"
	@APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-python.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-node
upgrade-node: ## Upgrade Node.js + SHAs (VERSION=x to pin; APPLY=1 write; BUILD=1 write+build)
	VERSION="$(VERSION)" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-node.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-go
upgrade-go: ## Upgrade Go + SHAs (VERSION=x to pin; APPLY=1 write; BUILD=1 write+build)
	VERSION="$(VERSION)" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-go.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-tmux
upgrade-tmux: ## Upgrade tmux + tarball SHA (VERSION=x; APPLY=1 write; BUILD=1 write+build)
	VERSION="$(VERSION)" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-tmux.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-hadolint
upgrade-hadolint: ## Upgrade hadolint + SHAs (VERSION=x; APPLY=1 write; BUILD=1 write+build)
	VERSION="$(VERSION)" APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-hadolint.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-npm
upgrade-npm: ## Upgrade pinned npm globals in package.json (APPLY=1 write; BUILD=1 write+build)
	APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-npm.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)

.PHONY: upgrade-python
upgrade-python: ## Upgrade pinned Python tools in requirements.txt (APPLY=1 write; BUILD=1 write+build)
	APPLY="$(_APPLY)" "$(SCRIPTS)/upgrade-python.sh"
	$(if $(filter 1,$(BUILD)),$(MAKE) build)
