# Local equivalent of .github/workflows/terramantle.yml.
#
# The point is that `make ci` runs the SAME gates, in the same order, with the
# same flags as the pipeline — so a change that passes here passes there, and a
# CI failure is reproducible without pushing. Where the two differ it is noted
# inline; the differences are LocalStack (CI has none) and credentials (CI mints
# an OIDC token, you use whatever `terramantle auth env` gives you).
#
# Stack selection mirrors the workflow exactly:
#   on the default branch  -> diff against HEAD^
#   on any other branch    -> diff against merge-base with origin/<default>
#   ALL=1                  -> every stack, the bootstrap escape hatch
#   BASE=<ref>             -> diff against something specific
#
#   make plan              # changed stacks only
#   make plan ALL=1        # every stack
#   make plan BASE=HEAD~3  # against an explicit ref
#
# NB: GNU make runs each recipe LINE in its own shell, and macOS ships make 3.81
# (no .ONESHELL). Anything that needs the auth exports and tofu in one shell is
# therefore a single logical line continued with backslashes — splitting it
# would silently drop TF_HTTP_PASSWORD.

SHELL := /bin/bash
.DEFAULT_GOAL := help

DEFAULT_BRANCH := main
COMPOSE_DIR    := stacks
TFLINT_CONFIG  := $(CURDIR)/.tflint.hcl

# Pinned to the same versions the workflow installs, so a local pass means the
# same thing as a CI pass.
TOFU_VERSION      := 1.13.2
TERRAMATE_VERSION := 0.17.3

# The backend ignores the username, but OpenTofu only sends the Authorization
# header when one is set. `terramantle auth env --terraform` does not set it.
TF_HTTP_USERNAME ?= terramantle-ci

ALL  ?= 0
BASE ?=

# Terramate refuses to `run` when the working tree has untracked or uncommitted
# files. That safeguard is right in CI — a pipeline must act on exactly what was
# reviewed — but it makes local iteration impossible, because editing a stack is
# precisely what you are doing. So the local targets disable the two git
# safeguards and CI deliberately does not. Set SAFEGUARDS=1 to run the CI
# behaviour and confirm your tree is clean enough for the pipeline.
SAFEGUARDS ?= 0
ifeq ($(SAFEGUARDS),1)
RUN_FLAGS :=
else
RUN_FLAGS := --disable-safeguards=git-untracked,git-uncommitted
endif

export TF_IN_AUTOMATION := 1
export TF_INPUT         := 0

# Resolve the Terramate scope flags, mirroring the workflow's change base.
# Leaves $$scope set for the command that follows on the same line.
SCOPE_SH = scope=""; \
	if [ "$(ALL)" = "1" ]; then \
	  echo "==> every stack (ALL=1)"; \
	elif [ -n "$(BASE)" ]; then \
	  scope="--changed --git-change-base $(BASE)"; \
	  echo "==> changed since $(BASE)"; \
	elif [ "$$(git rev-parse --abbrev-ref HEAD)" = "$(DEFAULT_BRANCH)" ]; then \
	  git rev-parse --verify HEAD^ >/dev/null 2>&1 || { \
	    echo "ERROR: HEAD has no parent to diff against. Use ALL=1 to select every stack."; exit 1; }; \
	  scope="--changed --git-change-base $$(git rev-parse HEAD^)"; \
	  echo "==> changed since HEAD^ (on $(DEFAULT_BRANCH), as CI does)"; \
	else \
	  git rev-parse --verify origin/$(DEFAULT_BRANCH) >/dev/null 2>&1 || { \
	    echo "ERROR: origin/$(DEFAULT_BRANCH) is missing; fetch it first."; exit 1; }; \
	  scope="--changed --git-change-base $$(git merge-base origin/$(DEFAULT_BRANCH) HEAD)"; \
	  echo "==> changed since merge-base with origin/$(DEFAULT_BRANCH)"; \
	fi

# Export the credentials tofu needs. Must stay on the same line as the command
# that uses them — see the .ONESHELL note above.
AUTH_SH = eval "$$(terramantle auth env --terraform)" || { \
	  echo "ERROR: not authenticated. Run 'terramantle auth login' (or set TERRAMANTLE_TOKEN)."; exit 1; }; \
	export TF_HTTP_USERNAME="$(TF_HTTP_USERNAME)"; \
	[ -n "$${TF_HTTP_PASSWORD:-}" ] || { \
	  echo "ERROR: TF_HTTP_PASSWORD was not exported by 'terramantle auth env --terraform'."; exit 1; }

.PHONY: help up down logs generate check fmt lint list changed plan apply \
        publish doctor ci clean destroy tools

help: ## Show this help
	@echo "Local equivalent of the terramantle CI pipeline."
	@echo
	@grep -E '^[a-z-]+:.*?## .*$$' $(MAKEFILE_LIST) \
	  | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'
	@echo
	@echo "  Scope: ALL=1 for every stack, BASE=<ref> for an explicit diff base."

tools: ## Check the pinned toolchain is present
	@fail=0; \
	for t in terramate tofu terramantle; do \
	  command -v $$t >/dev/null || { echo "MISSING $$t"; fail=1; }; \
	done; \
	[ $$fail -eq 0 ] || { echo "Install the missing tools and retry."; exit 1; }; \
	terramate version | grep -qxF "$(TERRAMATE_VERSION)" \
	  || echo "WARN: terramate $$(terramate version) != CI's $(TERRAMATE_VERSION)"; \
	tofu version | head -1 | grep -qF "$(TOFU_VERSION)" \
	  || echo "WARN: $$(tofu version | head -1) != CI's v$(TOFU_VERSION)"; \
	echo "toolchain ok"

# ── LocalStack ───────────────────────────────────────────────────────────────
# CI has no equivalent: the pipeline only plans against the real state backend,
# it never needs an AWS endpoint, because a plan does not call the provider's
# apply path. Locally you need it for `make apply`.

up: ## Start LocalStack (needed for apply)
	cd $(COMPOSE_DIR) && docker compose up -d
	@echo "waiting for the healthcheck..."
	@until [ "$$(docker inspect -f '{{.State.Health.Status}}' tf-tests-localstack 2>/dev/null)" = "healthy" ]; do sleep 2; done
	@echo "LocalStack healthy on :4566"

down: ## Stop LocalStack and throw the fake account away
	cd $(COMPOSE_DIR) && docker compose down -v

logs: ## Tail LocalStack logs
	cd $(COMPOSE_DIR) && docker compose logs -f

# ── Gates (the `checks` + `discover` jobs) ───────────────────────────────────

generate: ## Regenerate each stack's _backend.tf from terramate.tm.hcl
	terramate generate

check: fmt generate-check lint ## Everything CI checks before it plans
	@echo "all gates passed"

fmt: ## Formatting gate (terramate fmt + tofu fmt), as CI runs it
	@set -o pipefail; terramate fmt --detailed-exit-code; rc=$$?; \
	if [ $$rc -eq 2 ]; then \
	  echo "ERROR: terramate files were not formatted (now fixed) — commit the result."; \
	  git --no-pager diff --stat; exit 1; \
	elif [ $$rc -ne 0 ]; then exit $$rc; fi; \
	echo "terramate fmt ok"
	tofu fmt -check -recursive -no-color .
	@echo "tofu fmt ok"

.PHONY: generate-check
generate-check: ## Fail if a committed _backend.tf has drifted from the root config
	@terramate generate --detailed-exit-code; rc=$$?; \
	if [ $$rc -eq 2 ]; then \
	  echo "ERROR: generated code was stale (now regenerated) — commit the result."; \
	  git --no-pager diff --stat; exit 1; \
	elif [ $$rc -ne 0 ]; then exit $$rc; fi; \
	echo "generated code is up to date"

lint: ## tflint across every stack, as CI runs it
	@command -v tflint >/dev/null || { \
	  echo "SKIP: tflint is not installed (CI installs v0.65.0). brew install tflint"; exit 0; }; \
	test -f "$(TFLINT_CONFIG)" || { echo "ERROR: .tflint.hcl is missing at the repo root"; exit 1; }; \
	tflint --recursive --init --config "$(TFLINT_CONFIG)" && \
	tflint --recursive --config "$(TFLINT_CONFIG)" --format compact

# ── Stack selection ──────────────────────────────────────────────────────────

list: ## List every stack
	@terramate list

changed: ## List the stacks this change touches (the set CI would act on)
	@$(SCOPE_SH); \
	if [ -z "$$scope" ]; then terramate list; else terramate list $$scope; fi \
	  | sed 's/^/  /'; \
	n=$$( { if [ -z "$$scope" ]; then terramate list; else terramate list $$scope; fi; } | grep -c . ); \
	echo "  ($$n stack(s))"; \
	[ "$$n" != "0" ] || echo "  nothing selected — use ALL=1 to plan everything"

# ── Plan / apply (the `plan` + `apply` jobs) ─────────────────────────────────

plan: ## Init, validate and plan the selected stacks, saving tfplan in each
	@$(SCOPE_SH); $(AUTH_SH); \
	terramate run $(RUN_FLAGS) $$scope -- tofu init -input=false -no-color && \
	terramate run $(RUN_FLAGS) $$scope -- tofu validate -no-color && \
	terramate run $(RUN_FLAGS) $$scope -- tofu plan -input=false -lock-timeout=300s -no-color -out=tfplan
	@echo "plans saved. 'make apply' applies exactly these."

apply: ## Apply the saved plans (run `make plan` first), in dependency order
	@$(SCOPE_SH); \
	missing=0; \
	for d in $$( { if [ -z "$$scope" ]; then terramate list; else terramate list $$scope; fi; } ); do \
	  [ -f "$$d/tfplan" ] || { echo "ERROR: no saved plan in $$d"; missing=1; }; \
	done; \
	[ $$missing -eq 0 ] || { echo "Run 'make plan' first (same scope)."; exit 1; }; \
	$(AUTH_SH); \
	terramate run $(RUN_FLAGS) $$scope -- tofu init -input=false -no-color && \
	terramate run $(RUN_FLAGS) $$scope -- tofu apply -input=false -lock-timeout=300s -no-color tfplan
	@echo "applied. Terramantle will scan the new state asynchronously."

destroy: ## Destroy the selected stacks (CONFIRM=1 required; pushes a new serial)
	@[ "$(CONFIRM)" = "1" ] || { echo "Refusing without CONFIRM=1 — this writes to real Terramantle state."; exit 1; }
	@$(SCOPE_SH); $(AUTH_SH); \
	terramate run $(RUN_FLAGS) $$scope -- tofu init -input=false -no-color && \
	terramate run $(RUN_FLAGS) $$scope -- tofu destroy -input=false -auto-approve -lock-timeout=300s -no-color

# ── Publish (the `publish` job) ──────────────────────────────────────────────

publish: ## Upload each stack's lock file and run the provider posture gate
	@missing=0; \
	while IFS= read -r d; do \
	  [ -n "$$d" ] || continue; \
	  [ -f "$$d/.terraform.lock.hcl" ] \
	    || { echo "ERROR: $$d has no committed .terraform.lock.hcl — publish would skip it"; missing=1; }; \
	done < <(terramate list); \
	[ $$missing -eq 0 ] || exit 1; \
	terramantle state publish --ci --fail-on-atrisk

doctor: ## Check the repo is wired up correctly (scaffold, backends, trust)
	terramantle doctor

# ── Aggregate ────────────────────────────────────────────────────────────────

ci: check plan ## Everything a pull request runs
	@echo
	@echo "PR gates passed. On merge, CI applies these saved plans and publishes lock files."

clean: ## Remove saved plans and local .terraform dirs
	find . -name tfplan -delete
	find . -name tfplan.sha -delete
	find . -type d -name .terraform -prune -exec rm -rf {} +
