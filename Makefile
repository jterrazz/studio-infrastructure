# outside: one k3s cluster on an OrbStack VM.
.DEFAULT_GOAL := help
VM_NAME := studio-infrastructure
# outside: the suite reaches the cluster and the node through OrbStack, with no tailnet;
# `CLUSTER_KUBECTL=` falls back to $$KUBECONFIG, then the kubectl default.
CLUSTER_KUBECTL ?= orb -m $(VM_NAME) -u root kubectl
HOST_SHELL ?= orb -m $(VM_NAME) -u root
export CLUSTER_KUBECTL HOST_SHELL

# outside: only the hosted internet job reads a snapshot without cluster access.
VANTAGE ?= isolated
ifeq ($(VANTAGE),auto)
override VANTAGE := $(shell tailscale status >/dev/null 2>&1 && echo tailnet || echo internet)
endif
SPECS_common := specs/policy specs/health specs/secrets specs/delivery
SPECS_internet := specs/api/routes/public specs/api/boundary $(if $(INGRESSROUTES_FILE),,specs/api/certificates/public $(SPECS_common))
SPECS_tailnet := specs/api/routes specs/api/certificates $(SPECS_common)
SPECS_node := specs/node
LAYER ?= site
REF ?= origin/main
CHART ?= src/kubernetes/charts/manifest
export VIEW LAYER MODE CONFIRM PHASE VANTAGE REF CHART FLEET APPLY

deploy: ## Configure the site or just the platform (LAYER=site|platform|check)
	@case "$$LAYER" in site) tools/deliver/deploy.sh ;; platform) tools/deliver/deploy.sh --platform ;; check) tools/deliver/deploy.sh --check ;; *) exit 2 ;; esac

destroy: ## Delete the VM after confirming its name (CONFIRM=studio-infrastructure)
	@test "$$CONFIRM" = "$(VM_NAME)" || { echo "Confirm the VM name with CONFIRM=$(VM_NAME)"; exit 2; }
	tools/deliver/deploy.sh --destroy

redeploy-apps: ## Save or replay a verified fleet (FLEET=file APPLY=yes)
	@python3 tools/deliver/redeploy-apps.py $(if $(FLEET),--from "$$FLEET") $(if $(filter yes,$(APPLY)),--apply)

specs/node_modules/.install: specs/package-lock.json
	cd specs && npm ci
	@touch $@

diff: ## Compare rendered releases to a git revision (REF=origin/main)
	@python3 tools/checks/render-diff.py "$$REF" $(ARGS)

diff-live: ## Compare the platform to the cluster
	tools/deliver/helmfile.sh diff

generate: ## Refresh derived files, verify them (ARGS=--check) or print a VIEW
ifeq ($(VIEW),alerts)
	@python3 tools/generate/alerts-reference.py
else ifneq ($(VIEW),)
	@python3 tools/generate/reference.py "$$VIEW"
else
	tools/checks/toolchain.sh $(if $(filter --check,$(ARGS)),--check,generate)
	tools/generate/generate.sh $(ARGS)
endif

chart-digest: ## Compute a package digest (CHART=path)
	@tools/deliver/chart.sh digest "$$CHART"

backup: ## Run a backup operation (MODE=export|snapshot|verify|restore-test)
ifeq ($(MODE),restore-test)
	@tools/data/restore-test.sh $(ARGS)
else
	@tools/data/backup.sh "--$$MODE"
endif

restore-test:
	@$(MAKE) backup MODE=restore-test

postgres-major: ## Upgrade a database (PHASE=prepare|restore ARGS="namespace deployment writer...")
	@tools/data/postgres-major.sh "$$PHASE" $(ARGS)

volumes: ## Prepare application storage (APP=... ENVIRONMENT=... MANIFEST=...)
	python3 tools/data/volumes.py

test: ## Test in isolation or from VANTAGE=auto|internet|tailnet|node
ifeq ($(VANTAGE),isolated)
	src/kubernetes/services/ai/cli-proxy-api/tests/management.sh
	python3 src/kubernetes/services/ai/agentgateway/tests/authorization.py
	src/ansible/roles/node_backup/tests/export-roundtrip.test.sh
	tools/data/tests/postgres-major.test.sh
	python3 src/kubernetes/services/telemetry/grafana/tests/engine.py
else
test: specs/node_modules/.install
	@case "$$VANTAGE" in internet|tailnet|node) ;; *) echo "Unknown vantage" >&2; exit 2 ;; esac
	cd specs && npx vitest --run $(if $(filter node,$(VANTAGE)),--no-file-parallelism) $(SPECS_$(VANTAGE))
endif

verify:
	@$(MAKE) test VANTAGE=$(if $(filter isolated,$(VANTAGE)),auto,$(VANTAGE))

rehearse: specs/node_modules/.install ## Install, upgrade and test a disposable cluster (REF=origin/main)
	tools/checks/rehearse.sh

doctor: ## Check the tools and their versions
	@tools/checks/doctor.sh

ci-tools:
	@tools/checks/toolchain.sh $(TOOLS)

ci-runtimes:
	@tools/checks/toolchain.sh runtimes

ci-publish:
	tools/deliver/chart.sh publish

check-generated:
	tools/generate/generate.sh --check

check-chart:
	tools/deliver/chart.sh check

check: check-versions check-alerts check-scripts check-yaml check-ansible check-charts check-workflows check-secrets check-docs check-specs ## Run the checks CI runs on the tree

check-versions:
	./tools/checks/toolchain.sh --check

# outside: the round trip needs Docker and runs under make test.
check-scripts:
	tools/checks/shell.sh
	ruff check tools src specs/specs/node
	ruff format --check tools src specs/specs/node
	hadolint $$(git ls-files '*/Dockerfile')
	@set -e; for proof in $$(find tools src/ansible -name '*.test.sh' ! -name export-roundtrip.test.sh ! -name postgres-major.test.sh | sort); do "$$proof"; done

check-yaml:
	yamllint --strict $$(git ls-files '*.yaml' '*.yml')

check-ansible:
	tools/checks/tests/ansible.sh
	ansible-lint --strict -c src/ansible/.ansible-lint src/ansible/
	cd src/ansible && ansible-playbook -i localhost, roles/controller_secrets/tests/registry.yml
	cd src/ansible && python3 roles/controller_dns/tests/check.py
	cd src/ansible && ansible-playbook playbooks/site.yml -i inventories/orbstack.yml --syntax-check
	cd src/ansible && ansible-playbook playbooks/platform.yml -i inventories/tailnet.yml --syntax-check

check-charts: check-generated check-names check-chart
	helm lint --strict src/kubernetes/charts/cluster
	helm unittest --strict src/kubernetes/charts/manifest src/kubernetes/charts/cluster
	@if test -d src/kubernetes/charts/cluster/tests/__snapshot__; then rmdir src/kubernetes/charts/cluster/tests/__snapshot__; fi
	@set -e; for proof in $$(find src/kubernetes -name '*.test.sh' | sort); do "$$proof"; done

check-workflows:
	actionlint
	zizmor --offline --pedantic --format github .github/workflows

# hazard: the history holds rotated credentials (ADR-020).
check-secrets:
	gitleaks detect --source . --no-git --no-banner --redact

# value: pinned, since `@latest` turns a green tree red the day a release adds rules.
# hazard: `--package` plus the bin name: npm infers `typescript` from the short form, which
# collides with a dependency (ADR-020).
check-docs:
	typescript=$$(jq -er '.devDependencies["@jterrazz/typescript"]' specs/package.json) && \
	documentation=$$(jq -er '.devDependencies["@jterrazz/documentation"]' specs/package.json) && \
		npx --yes --package="@jterrazz/typescript@$$typescript" --package="@jterrazz/documentation@$$documentation" -- typescript check

check-specs: specs/node_modules/.install
	cd specs && npm run schema && npx typescript check

help: ## List operator commands
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_-]+:.*##/ { printf "  \033[33m%-16s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

.PHONY: check-yaml
check-alerts:
	python3 tools/checks/alerts.py
	python3 tools/generate/alerts-reference.py --check

check-names:
	python3 tools/checks/host_secrets.py
	./tools/checks/rules.sh


.PHONY: deploy destroy redeploy-apps diff diff-live generate chart-digest backup restore-test postgres-major volumes test verify rehearse doctor ci-tools ci-runtimes ci-publish check-generated check-chart check check-versions check-scripts check-yaml check-ansible check-charts check-workflows check-secrets check-docs check-specs help check-alerts check-names
