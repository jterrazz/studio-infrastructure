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
    ((.spec | keys) - ["capability","namespace","selector","volumes","volumePaths","exposes"] == []) and
    .spec.namespace == (if $unit == "traefik" then "kube-system" else $names.service.namespace | sub("%s"; $cap) | sub("%s"; $unit) end) and
    (.spec.volumes|length) == (.spec.volumePaths|length) and
    all(.spec.volumes|to_entries[];
      ($names.service.volumes | sub("%s";$cap) | sub("%s";$unit)) as $root |
      ($r.spec.volumePaths[.key] == ((if $unit == "grafana" then ($root|sub("^/srv/";"/var/lib/")) else $root end) + "/" + .value))))' >/dev/null
# hazard: reject exact collisions before Ansible assigns an instance to a repository.
yq -o=json '.applications' "$tree/policy/applications.yaml" | jq -e --argjson catalog "$catalog" '
  [$catalog[].spec.namespace] as $reserved |
  [. | to_entries[] | .key as $app | .value.instances | keys[] | $app + "-" + .] as $apps |
  ($reserved | unique | length) == ($reserved | length) and
  all($apps[]; . as $ns | ($reserved | index($ns)) == null)' >/dev/null
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
find "$tree/services" -mindepth 3 -maxdepth 3 -name manifest.yaml | LC_ALL=C sort >"$work/files"
jq -r --arg tree "$tree" '.[]|$tree+"/services/"+.spec.capability+"/"+.metadata.name+"/manifest.yaml"' <<<"$catalog" | LC_ALL=C sort >"$work/declared"
diff -u "$work/files" "$work/declared"
# invariant: Ansible owns discovery and the prefix of each role's variables.
git ls-files -z --cached --others --exclude-standard -- ansible >"$work/paths"
while IFS= read -r -d '' path; do
    dir=${path%/*}
    while [[ $dir != ansible ]]; do
        name=${dir##*/}
        rule='^[a-z0-9]+(-[a-z0-9]+)*$'
        if [[ ${dir%/*} == ansible/roles ]]; then
            rule='^(controller|machine|node|platform)_[a-z][a-z0-9]*(_[a-z0-9]+)*$'
        elif [[ ${dir%/*} == ansible/inventories ]]; then
            rule='^(group_vars|host_vars|[a-z0-9]+(-[a-z0-9]+)*)$'
        fi
        if [[ ! $name =~ $rule ]]; then
            echo "Invalid Ansible directory: $dir" >&2
            exit 1
        fi
        dir=${dir%/*}
    done
done <"$work/paths"
for dir in ansible/roles/*; do
    [[ -s "$dir/meta/argument_specs.yml" ]] || {
        echo "$dir has no role argument specification." >&2
        exit 1
    }
done
count=$(jq length <<<"$catalog")
echo "Verified $count services."
