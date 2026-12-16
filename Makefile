# outside: one k3s cluster on an OrbStack VM on this Mac; src/scripts/deploy.sh is the entry point.

.DEFAULT_GOAL := help
.PHONY: check-names help deploy deploy-platform destroy redeploy-apps kubeconfig diff render-diff generate check-generated chart backup export-drill test-export smoke test-host test test-admission check-tools test-upgrade check check-ansible check-scripts check-charts check-workflows check-secrets lint check-docs check-specs check-versions tools

VM_NAME := studio-infrastructure
KUBECONFIG_FILE := kubeconfig.yaml
NODE_FQDN := $(shell awk '/ansible_host:/ {print $$2; exit}' src/ansible/inventories/tailnet.yml)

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

render-diff: ## What the tree changes against a git ref, without a cluster (REF=origin/main ARGS="--keep DIR")
	@./src/scripts/render-diff.sh $(or $(REF),origin/main) $(ARGS)

generate: ## Refresh the catalog and both kubeconform schemas
	./src/scripts/generate.sh

check-generated: ## Verify the packaged catalog and schemas without writing
	./src/scripts/generate.sh --check

chart: ## Check the chart pin or compute its digest (ARGS="digest <chart>")
	./src/scripts/chart.sh $(or $(ARGS),check)

backup: ## Snapshot every persistent volume now (ARGS=--export exports them hot instead, --verify decrypts the newest snapshot)
	@./src/scripts/backup.sh $(ARGS)

export-drill: ## Restore the newest night's exports into throwaway containers and compare row counts (ARGS="--night <stamp>" | "--only postgres,sqlite")
	@./src/scripts/export-drill.sh $(ARGS)

# outside: needs docker, and pulls the PostgreSQL and ClickHouse images the cluster runs.
test-export: ## The export and its drill, end to end, against real engines in docker (no cluster)
	./src/ansible/roles/backup/tests/studio-export.test.sh
	./src/scripts/tests/postgres-major.test.sh
	./src/ansible/roles/backup/tests/export-roundtrip.test.sh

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
	@for tool in ansible ansible-lint kubectl orbctl helm helmfile kubeconform shellcheck actionlint gitleaks node jq yq sqlite3 age; do \
		command -v $$tool >/dev/null 2>&1 && echo "✓ $$tool" || echo "✗ $$tool"; \
	done

# hazard: impersonation and writes belong only on the upgrade job's disposable cluster.
test-upgrade: specs/node_modules/.install
	@test -n "$(KUBECONFIG)"
	cd specs && CLUSTER_KUBECTL= npx vitest --run --no-file-parallelism specs/cluster specs/admission

check: check-versions check-alerts check-reference check-scripts check-ansible check-charts check-workflows check-secrets check-docs check-specs ## Run the checks CI runs on the tree

tools: ## Refresh pip and Galaxy inputs after editing versions.yaml
	./src/scripts/tools.sh generate

check-versions: ## Reject stale tool requirements
	./src/scripts/tools.sh --check

# outside: the round trip needs Docker and runs under test-export.
check-scripts: ## Lint shell scripts and run the offline script and role tests
	shellcheck src/scripts/*.sh src/scripts/lib/*.sh src/ansible/roles/backup/files/*.sh $$(find src -name '*.test.sh')
	@set -e; for proof in $$(find src/scripts src/ansible -name '*.test.sh' ! -name export-roundtrip.test.sh | sort); do "$$proof"; done

check-ansible: ## Lint roles, exercise the registry and check both playbooks
	ansible-lint -c src/ansible/.ansible-lint src/ansible/
	cd src/ansible && ansible-playbook -i localhost, roles/deploy_secrets/tests/registry.yml
	cd src/ansible && ansible-playbook playbooks/site.yml -i inventories/orbstack.yml --syntax-check
	cd src/ansible && ansible-playbook playbooks/platform.yml -i inventories/tailnet.yml --syntax-check

check-charts: check-generated check-names chart ## Test both charts, their fixtures, services and the complete helmfile
	helm lint src/kubernetes/charts/cluster
	helm lint src/kubernetes/charts/manifest -f src/kubernetes/charts/manifest/ci/test-values.yaml
	helm unittest --strict src/kubernetes/charts/manifest src/kubernetes/charts/cluster
	@set -e; for proof in $$(find src/kubernetes -name '*.test.sh' | sort); do "$$proof"; done

check-workflows: ## Lint GitHub Actions workflows
	actionlint

# hazard: the history holds rotated credentials (ADR-020).
check-secrets: ## Scan the working tree for credentials
	gitleaks detect --source . --no-git --no-banner --redact

# value: pinned, since `@latest` turns a green tree red the day a release adds rules.
# hazard: `--package` plus the bin name: npm infers `typescript` from the short form, which
# collides with a dependency (ADR-020).
check-docs: ## Check the repository as content (manual layout, Markdown, comments, names, secrets)
	version=$$(jq -er '.devDependencies["@jterrazz/typescript"]' specs/package.json) && \
		npx --yes --package="@jterrazz/typescript@$$version" -- typescript check

check-specs: specs/node_modules/.install ## Check the specs project (types, lint, format, test conventions)
	cd specs && npx typescript check

# invariant: `lint` is the name every app repo's CI interface uses.
lint: check

help:
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_-]+:.*##/ { printf "  \033[33m%-16s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

.PHONY: check-alerts
check-alerts: ## Replay Grafana thresholds and pending periods on synthetic time series
	python3 src/scripts/check-alerts.py
	python3 src/scripts/alerts-reference.py --check

.PHONY: alerts-reference
alerts-reference: ## Render the alert index from the owners and their Records
	python3 src/scripts/alerts-reference.py

.PHONY: test-alert-engine
test-alert-engine: ## Exercise provisioning, evaluation and webhook delivery in isolated containers
	python3 src/kubernetes/services/telemetry/grafana/tests/engine.py

check-names: ## Compare the service tree and its Records with the published grammar
	./src/scripts/check-names.sh

.PHONY: reference check-reference
reference: ## Rewrite the generated regions of docs/reference from their source files
	python3 src/scripts/reference.py

check-reference: ## Refuse a reference page that is behind its source
	python3 src/scripts/reference.py --check

.PHONY: init-app-volumes
init-app-volumes: ## Prepare a new application's data on the Mac (APP=... ENVIRONMENT=... MANIFEST=...)
	python3 src/kubernetes/host/init-app-volumes.py
