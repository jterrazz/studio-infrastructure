{{/* invariant: the unit being rendered, resolved once: every template reads this and nothing else
of `.Values` but `context`. Maps deep-merge with the environment winning, lists are replaced
(README.md, Merge semantics).
hazard: an environment the manifest does not declare fails here; an empty render would be applied
by `helm upgrade` as a delete of everything. */}}
{{- define "manifest.unit" -}}
{{- $v := .Values -}}
{{- $ctx := $v.context -}}
{{- $name := $v.identity.name | required "identity.name is required" -}}
{{- $isApp := eq $v.kind "Application" -}}
{{- $shared := eq $v.scope "shared" -}}
{{- $env := "" -}}
{{- $instance := $name -}}
{{- $overlay := dict -}}
{{- if $isApp -}}
{{- $env = $ctx.environment | required (printf "context.environment is required: the deployer names the environment of %s to render" $name) -}}
{{- if $shared -}}
{{- if ne $env "shared" -}}
{{- fail (printf "%s is `scope: shared`: its one environment is `shared`, got %q" $name $env) -}}
{{- end -}}
{{- else -}}
{{- if not (hasKey $v.environments $env) -}}
{{- fail (printf "environment %q is not declared by %s (declared: %s); an undeclared one would render an empty release" $env $name (keys $v.environments | sortAlpha | join ", ")) -}}
{{- end -}}
{{- $overlay = omit (index $v.environments $env) "deploy" -}}
{{- $instance = printf "%s-%s" $name $env -}}
{{- end -}}
{{- else -}}
{{- $_ := $ctx.capability | required (printf "context.capability is required: the deployer names the capability %s is filed under" $name) -}}
{{- end -}}
{{- /* invariant: the level is the deployer's, read from where the unit sits in the tree: `host` for
src/kubernetes/host/, the unit of what no service owns (the node, the cluster, the ingress), which
the platform's host layer and Infisical's /host also name; nothing for a Service of services/. An
Application has no level (ADR-041). */ -}}
{{- $level := $ctx.level | default "" -}}
{{- if and $level $isApp -}}
{{- fail (printf "context.level %q: a level is where a Service of the platform's tree sits; %s is an Application" $level $name) -}}
{{- end -}}
{{- $base := dict "runtime" $v.runtime "storage" $v.storage "connections" $v.connections "health" $v.health -}}
{{- $m := mergeOverwrite (deepCopy $base) (deepCopy $overlay) -}}

{{- /* invariant: the derived secrets folder is the final one; the overrides map it to today's. */ -}}
{{- $secretsPath := ternary (printf "/applications/%s" $name) (printf "/services/%s/%s" $ctx.capability $name) $isApp -}}
{{- $overrides := $ctx.secretsPathOverrides | default (.Files.Get "files/secrets-path-overrides.yaml" | fromYaml) | default dict -}}
{{- $overridden := hasKey $overrides $secretsPath -}}
{{- if $overridden -}}
{{- $secretsPath = index $overrides $secretsPath -}}
{{- end -}}

{{- $workloads := dict -}}
{{- range $w, $spec := omit $m.runtime "chart" "bundled" -}}
{{- $resolved := mergeOverwrite (deepCopy $v.defaults.workload) (deepCopy $spec) -}}
{{- $image := $resolved.image | default $ctx.image -}}
{{- if not $image -}}
{{- fail (printf "runtime.%s.image is required: a Service pins it, an Application's CI sets context.image to the digest it built" $w) -}}
{{- end -}}
{{- $_ := set $resolved "image" $image -}}
{{- $_ := set $resolved "name" $w -}}
{{- range $volume, $path := $resolved.mounts -}}
{{- if not (hasKey $m.storage $volume) -}}
{{- fail (printf "runtime.%s.mounts.%s: no such volume in `storage` (declared: %s)" $w $volume (keys $m.storage | sortAlpha | join ", ")) -}}
{{- end -}}
{{- end -}}
{{- $_ := set $workloads $w $resolved -}}
{{- end -}}
{{- $chart := $m.runtime.chart | default dict -}}
{{- $bundled := $m.runtime.bundled | default dict -}}
{{- if and (or $chart $bundled) $workloads -}}
{{- fail (printf "runtime of %s mixes workloads with `chart` or `bundled`; a unit is one or the other" $name) -}}
{{- end -}}

{{- /* invariant: the labels another unit's policy selects this unit's pods by. */ -}}
{{- $selector := dict "studio.jterrazz.com/unit" $name -}}
{{- /* outside: every upstream chart labels its pods with the release, which is the unit's name. */ -}}
{{- if $chart -}}{{- $selector = $chart.selector | default (dict "app.kubernetes.io/instance" $name) -}}{{- end -}}
{{- if $bundled -}}{{- $selector = $bundled.selector -}}{{- end -}}

{{- /* hazard: the one place a mistake loses data. A directory is always written, never derived: a
derived one that differs from where the data is starts the workload on an empty directory, and
nothing fails. A Service names its directory in full; an Application names one inside its own,
/var/lib/k8s-data/<app>[-<environment>], which is all the ownership policy admits (charts/cluster). */ -}}
{{- $storage := dict -}}
{{- $root := printf "/var/lib/k8s-data/%s" $instance -}}
{{- range $volume := keys $m.storage | sortAlpha -}}
{{- $spec := index $m.storage $volume -}}
{{- $size := $spec.size | required (printf "storage.%s.size is required" $volume) -}}
{{- $declared := $spec.path | required (printf "storage.%s.path is required: a volume's directory is always written, since a derived one that differs from where its data is would start %s on an empty directory" $volume $name) -}}
{{- $path := $declared -}}
{{- if $isApp -}}
{{- if hasPrefix "/" $declared -}}
{{- fail (printf "storage.%s.path: an Application's volume stays under its own directory, %s; %q is absolute" $volume $root $declared) -}}
{{- end -}}
{{- $path = ternary $root (printf "%s/%s" $root $declared) (eq $declared ".") -}}
{{- else if not (hasPrefix "/" $declared) -}}
{{- fail (printf "storage.%s.path: a Service names its volume's directory in full (/var/lib/k8s-data/...); %q is relative" $volume $declared) -}}
{{- end -}}
{{- range $other, $taken := $storage -}}
{{- if or (eq $taken.path $path) (hasPrefix (printf "%s/" $taken.path) $path) (hasPrefix (printf "%s/" $path) $taken.path) -}}
{{- fail (printf "storage.%s and storage.%s share a directory (%s, %s); two volumes never do" $volume $other $path $taken.path) -}}
{{- end -}}
{{- end -}}
{{- $_ := set $storage $volume (dict "size" $size "path" $path "backup" ($spec.backup | default "") "pv" (printf "%s-%s" $instance $volume) "claim" (printf "%s-%s" $name $volume)) -}}
{{- end -}}

{{- /* invariant: a client is a Service's caller from outside the cluster, a ServiceAccount with no
       pod; an Application's identities are its pods' own (ADR-038). */ -}}
{{- $clients := $m.connections.clients | default list -}}
{{- if and $clients $isApp -}}
{{- fail (printf "connections.clients: a Service's callers from outside the cluster; %s is an Application, whose callers are units that consume it" $name) -}}
{{- end -}}
{{- if has $name $clients -}}
{{- fail (printf "connections.clients: %q is the unit's own name, the ServiceAccount its pods may carry; a client is named apart" $name) -}}
{{- end -}}

{{- dict
      "name" $name
      "kind" $v.kind
      "isApp" $isApp
      "shared" $shared
      "environment" $env
      "instance" $instance
      "capability" $ctx.capability
      "level" $level
      "primary" (or (not $isApp) $shared (eq $env "prod"))
      "secretsPath" $secretsPath
      "secretsOverridden" $overridden
      "secretsEnv" (ternary $env "prod" (and $isApp (not $shared)))
      "secretName" (printf "%s-secrets" $name)
      "workloads" $workloads
      "chart" $chart
      "bundled" $bundled
      "selector" $selector
      "storage" $storage
      "storageRoot" $root
      "exposes" $m.connections.exposes
      "consumes" $m.connections.consumes
      "clients" $clients
      "probes" $m.health.probes
      "checks" $m.health.checks
    | toYaml -}}
{{- end -}}

{{/* invariant: the keys this estate invents live under studio.jterrazz.com/ (ADR-029).
Input dict: root, unit, and `name`, the workload (the unit itself for what belongs to no workload). */}}
{{- define "manifest.labels" -}}
app.kubernetes.io/name: {{ .name | default .unit.name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
app.kubernetes.io/part-of: {{ .unit.name }}
studio.jterrazz.com/unit: {{ .unit.name }}
{{- if .unit.isApp }}
studio.jterrazz.com/environment: {{ .unit.environment }}
{{- else }}
studio.jterrazz.com/capability: {{ .unit.capability }}
{{- end }}
{{- end -}}

{{/* hazard: a Deployment's selector is immutable: changing it is a delete and recreate. An
Application's is the one the app chart wrote, so its Deployment upgrades in place. */}}
{{- define "manifest.selectorLabels" -}}
app.kubernetes.io/name: {{ .name }}
{{- if .unit.isApp }}
studio.jterrazz.com/environment: {{ .unit.environment }}
{{- else }}
studio.jterrazz.com/unit: {{ .unit.name }}
{{- end }}
{{- end -}}

{{/* invariant: the one catalog of what the tree's units expose, generated from their manifests
(src/scripts/catalog.sh) and published inside the chart, so `helm template` sees what a deploy
sees; `context.catalog` replaces it in the unit tests. */}}
{{- define "manifest.catalog" -}}
{{- if .Values.context.catalog -}}
{{- toYaml .Values.context.catalog -}}
{{- else -}}
{{- .Files.Get "files/catalog.yaml" -}}
{{- end -}}
{{- end -}}

{{/* invariant: the workload an `exposes` entry targets: the one it names, else the one named after the unit, else its only one.
Input dict: unit, entry. */}}
{{- define "manifest.exposedWorkload" -}}
{{- if .entry.workload -}}
{{- .entry.workload -}}
{{- else if or .unit.chart .unit.bundled (hasKey .unit.workloads .unit.name) -}}
{{- .unit.name -}}
{{- else if eq (len .unit.workloads) 1 -}}
{{- keys .unit.workloads | first -}}
{{- else -}}
{{- fail (printf "connections.exposes.%s names no `workload`, and %s has %d" .entry.name .unit.name (len .unit.workloads)) -}}
{{- end -}}
{{- end -}}

{{/* invariant: the POD port of an `exposes` entry: its own, else its workload's. Input dict: unit, entry. */}}
{{- define "manifest.exposedPort" -}}
{{- $w := include "manifest.exposedWorkload" . -}}
{{- $port := .entry.port | default (dig $w "port" "" .unit.workloads) -}}
{{- if not $port -}}
{{- fail (printf "connections.exposes.%s has no `port`, and its workload %s declares none" .entry.name $w) -}}
{{- end -}}
{{- $port -}}
{{- end -}}
