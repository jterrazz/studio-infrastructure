# outside: one k3s cluster on an OrbStack VM on this Mac; src/scripts/deploy.sh is the entry point.

.DEFAULT_GOAL := help
.PHONY: help deploy deploy-platform destroy redeploy-apps kubeconfig diff render-diff catalog image backup export-drill test-export smoke test-host test test-admission check-tools check lint check-docs check-specs print-helm-unittest-version

VM_NAME := studio-infrastructure
KUBECONFIG_FILE := kubeconfig.yaml
NODE_FQDN := $(shell awk '/ansible_host:/ {print $$2; exit}' src/ansible/inventories/ci.yml)
# invariant: snapshots reproduce only against the helm-unittest that wrote them; check.yaml
# reads this pin through `make print-helm-unittest-version`.
HELM_UNITTEST_VERSION := v1.2.1

# outside: the suite reaches the cluster and the node through OrbStack, with no tailnet;
# `CLUSTER_KUBECTL=` falls back to $$KUBECONFIG, then ./kubeconfig.yaml.
CLUSTER_KUBECTL ?= orb -m $(VM_NAME) -u root kubectl
HOST_SHELL ?= orb -m $(VM_NAME) -u root
export CLUSTER_KUBECTL HOST_SHELL

# invariant: the Mac is the internet vantage unless its Tailscale is up, read off tailscale itself,
# since the boundary spec run from the tailnet fails on every private host (docs/guides/test.md).
VANTAGE ?= $(shell tailscale status >/dev/null 2>&1 && echo tailnet || echo internet)
SPECS_internet := specs/api/routes/public specs/api/certificates/public specs/api/boundary specs/cluster specs/health
SPECS_tailnet := specs/api/routes specs/api/certificates specs/cluster specs/health

deploy: ## Create the VM if absent, then configure it (Ansible site.yml)
	./src/scripts/deploy.sh

deploy-platform: ## Re-run the platform layer only (Ansible platform.yml)
	./src/scripts/deploy.sh --platform

destroy: ## Delete the VM (the data on the Mac stays)
	./src/scripts/deploy.sh --destroy

redeploy-apps: ## Trigger every app's CI to rebuild and redeploy (ARGS=--dry-run | "--from FILE")
	@./src/scripts/redeploy-apps.sh $(ARGS)

specs/node_modules/.install: specs/package-lock.json
	cd specs && npm ci
	@touch specs/node_modules/.install

# invariant: k3s writes the address it binds, the node's; the MagicDNS rewrite makes the file
# usable from a tailnet client.
kubeconfig: ## Regenerate ./kubeconfig.yaml from the VM (server = MagicDNS name)
	@orb -m $(VM_NAME) -u root cat /etc/rancher/k3s/k3s.yaml \
		| sed -E 's#https://[^/:]+:6443#https://$(NODE_FQDN):6443#' > $(KUBECONFIG_FILE)
	@chmod 600 $(KUBECONFIG_FILE)
	@grep -q 'server: https://$(NODE_FQDN):6443' $(KUBECONFIG_FILE) \
		|| { echo "✗ server address not rewritten in $(KUBECONFIG_FILE)"; exit 1; }
	@echo "✓ $(KUBECONFIG_FILE) points at https://$(NODE_FQDN):6443 (needs the tailnet)"

diff: ## Preview what a platform deploy would change (helmfile diff, read-only)
	./src/scripts/helmfile.sh diff

render-diff: ## What the tree changes against a git ref, without a cluster (REF=pre-restructure ARGS="--applications DIR")
	@./src/scripts/render-diff.sh $(or $(REF),pre-restructure) $(ARGS)

catalog: ## Regenerate the catalog the manifest chart ships (charts/manifest/files/catalog.yaml)
	@./src/scripts/catalog.sh

image: ## Build and scan an image this tree builds, from this Mac (UNIT=openknowledge ARGS=--push)
	@./src/scripts/image.sh $(UNIT) $(ARGS)

backup: ## Snapshot every persistent volume now (ARGS=--export exports them hot instead, --verify decrypts the newest snapshot)
	@./src/scripts/backup.sh $(ARGS)

export-drill: ## Restore the newest night's exports into throwaway containers and compare row counts (ARGS="--night <stamp>" | "--only postgres,sqlite")
	@./src/scripts/export-drill.sh $(ARGS)

# outside: needs docker, and pulls the PostgreSQL and ClickHouse images the cluster runs.
test-export: ## The export and its drill, end to end, against real engines in docker (no cluster)
	./src/scripts/tests/studio-export.test.sh
	./src/scripts/tests/export-roundtrip.test.sh

smoke: specs/node_modules/.install ## The platform contract from this Mac, from the vantage its Tailscale gives it
	cd specs && npx vitest --run $(SPECS_$(VANTAGE))

test-host: specs/node_modules/.install ## The node itself: sshd, the nft guard, upgrades, k3s
	cd specs && npx vitest --run specs/host

test: smoke test-host ## Everything this Mac can prove of the live platform

# hazard: the admission specs create namespaces and impersonate app identities: a throwaway
# cluster only, so CLUSTER_KUBECTL is cleared and KUBECONFIG must name it.
# hazard: one file at a time: the ownership files share their fixtures, and each removes them.
test-admission: specs/node_modules/.install ## The admission policies' cases: app-deployer ownership, host access (KUBECONFIG=<k3d kubeconfig>)
	@test -n "$(KUBECONFIG)" || { echo "✗ KUBECONFIG must name a throwaway cluster"; exit 1; }
	cd specs && CLUSTER_KUBECTL= npx vitest --run --no-file-parallelism specs/admission

check-tools: ## Check the required tools are installed
	@for tool in ansible ansible-lint kubectl orbctl helm helmfile shellcheck node jq sqlite3 age; do \
		command -v $$tool >/dev/null 2>&1 && echo "✓ $$tool" || echo "✗ $$tool"; \
	done

# invariant: a missing tool fails; actionlint, helm-unittest and node are soft skips only
# because check.yaml runs them unconditionally.
check: ## Run the checks CI runs on the tree
	shellcheck src/scripts/*.sh src/scripts/lib/*.sh src/scripts/tests/*.sh src/ansible/roles/backup/files/*.sh
	./src/scripts/tests/studio-export.test.sh
	./src/scripts/tests/cutover-order.test.sh
	./src/scripts/tests/cutover-gate.test.sh
	./src/scripts/tests/alert-relay-port.test.sh
	./src/scripts/tests/application-hosts.test.sh
	./src/scripts/tests/mcp-gateway.test.sh
	./src/scripts/tests/helmfile-passes.test.sh
	ansible-lint -c src/ansible/.ansible-lint src/ansible/
	helm lint src/kubernetes/charts/cluster
	helm lint src/kubernetes/charts/manifest -f src/kubernetes/charts/manifest/ci/test-values.yaml
	./src/scripts/catalog.sh --check
	./src/scripts/tests/record-schema.test.sh
	./src/scripts/tests/chart-pin.test.sh
	@if helm plugin list 2>/dev/null | awk '$$1 == "unittest" { found = 1 } END { exit !found }'; then \
		helm unittest --strict src/kubernetes/charts/manifest src/kubernetes/charts/cluster; \
	else \
		echo "⚠ helm-unittest skipped: helm plugin install https://github.com/helm-unittest/helm-unittest --version $(HELM_UNITTEST_VERSION) --verify=false"; \
	fi
	@if command -v actionlint >/dev/null 2>&1; then actionlint; else echo "⚠ actionlint skipped: brew install actionlint"; fi
	@if command -v npx >/dev/null 2>&1; then $(MAKE) --no-print-directory check-docs check-specs; else echo "⚠ check-docs and check-specs skipped: no node"; fi

# value: pinned, since `@latest` turns a green tree red the day a release adds rules.
# hazard: `--package` plus the bin name: npm infers `typescript` from the short form, which
# collides with a dependency (ADR-020).
check-docs: ## Check the repository as content (manual layout, Markdown, comments, names, secrets)
	npx --yes --package=@jterrazz/typescript@12.0.0 -- typescript check

check-specs: specs/node_modules/.install ## Check the specs project (types, lint, format, test conventions)
	cd specs && npx typescript check

# invariant: `lint` is the name every app repo's CI interface uses.
lint: check

help:
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_-]+:.*##/ { printf "  \033[33m%-16s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

print-helm-unittest-version:
	@echo $(HELM_UNITTEST_VERSION)
