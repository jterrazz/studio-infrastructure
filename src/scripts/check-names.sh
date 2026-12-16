#!/usr/bin/env bash
# invariant: a service derives its name, namespace and volume root from its folder and the published grammar.
set -euo pipefail

cd "$(dirname "$0")/../.."
tree=src/kubernetes
files="$tree/charts/manifest/files"
names=$(yq -o=json '.' "$files/names.yaml")
catalog=$(yq -o=json '.' "$files/generated/catalog.yaml")
jq -en --argjson names "$names" --argjson catalog "$catalog" '
  ($names.zones.tailnet|endswith("." + $names.domain)) and
  ($names.registry.host|endswith("." + $names.zones.tailnet)) and
  ($names.labels|endswith("." + $names.domain)) and
  ($names.application.namespace == "%s-%s") and
  ($names.host.namespace == "host") and
  ($catalog|length > 0) and
  ($catalog|map(.metadata.name)|unique|length == ($catalog|length)) and
  all($catalog[];
    . as $r | .metadata.name as $unit | .spec.capability as $cap |
    .kind == "Record" and .spec.kind == "Service" and .metadata.namespace == .spec.namespace and
    .spec.namespace == (if $unit == "traefik" then "kube-system" else $names.service.namespace | sub("%s"; $cap) end) and
    (.spec.volumes|length) == (.spec.volumePaths|length) and
    all(.spec.volumes|to_entries[];
      ($names.service.volumes | sub("%s";$cap) | sub("%s";$unit)) as $root |
      ($r.spec.volumePaths[.key] == ((if $unit == "grafana" then ($root|sub("^/srv/";"/var/lib/")) else $root end) + "/" + .value))))' >/dev/null
diff -u <(find "$tree/services" -mindepth 3 -maxdepth 3 -name manifest.yaml | LC_ALL=C sort) \
    <(jq -r --arg tree "$tree" '.[]|$tree+"/services/"+.spec.capability+"/"+.metadata.name+"/manifest.yaml"' <<< "$catalog" | LC_ALL=C sort)
# outside: Ansible requires snake_case role names and group_vars. Helm owns the two snapshot directories.
diff -u <(printf '%s\n' src/ansible/inventories/group_vars src/ansible/roles/cluster_fixups src/ansible/roles/deploy_secrets \
    src/kubernetes/charts/cluster/tests/__snapshot__ src/kubernetes/charts/manifest/tests/__snapshot__) <(find src -name .ansible -prune -o -type d -name '*_*' -print | LC_ALL=C sort)
echo "Verified $(jq length <<< "$catalog") services."
