{{/* invariant: every flow of the unit, resolved once: per workload (the unit itself for a `chart`
or `bundled` runtime) its ingress rules, its egress rules and the env its capabilities inject.
A flow exists when both sides declare it: the provider's `exposes ... to:` renders the ingress
half here, the consumer's `consumes` the egress half, and a consumer the provider does not admit
fails the render instead of timing out at runtime (README.md, Connections).
hazard: ports are POD ports, never Service ports, and a hostNetwork client (the API server, the
kubelet) matches only an ipBlock.
invariant: a peer in another namespace is named by its namespace first: a bare pod label would
let any workload in the cluster claim the identity (ADR-029). */}}
{{- define "manifest.flows" -}}
{{- $unit := fromYaml (include "manifest.unit" .) -}}
{{- $catalog := fromYaml (include "manifest.catalog" .) -}}
{{- $units := $catalog.units | default dict -}}
{{- $capabilities := $catalog.capabilities | default dict -}}
{{- $namespaces := list -}}
{{- range $units -}}{{- $namespaces = append $namespaces .namespace -}}{{- end -}}
{{- $external := or $unit.chart $unit.bundled -}}
{{- $targets := ternary (list $unit.name) (keys $unit.workloads | sortAlpha) (not (not $external)) -}}
{{- $own := dict "podSelector" (dict "matchLabels" $unit.selector) -}}
{{- $dns := dict "to" (list (dict "namespaceSelector" dict)) "ports" (list (dict "port" 53 "protocol" "UDP") (dict "port" 53)) -}}
{{- /* invariant: Traefik's pod, never its namespace: every pod of kube-system would otherwise be admitted wherever a route is. */ -}}
{{- $traefik := dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" "kube-system")) "podSelector" (dict "matchLabels" (dict "app.kubernetes.io/name" "traefik")) -}}
{{- $everywhere := dict "ipBlock" (dict "cidr" "0.0.0.0/0") -}}
{{- /* invariant: the prober, a unit of platform-telemetry, is admitted on everything it checks (a
routed entry, an mcp entry, what `health.checks` names) once it exists (context.prober.enabled): a
peer that matches no pod is a rule nobody can prove. */ -}}
{{- $prober := dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" "platform-telemetry")) "podSelector" (dict "matchLabels" (dict "studio.jterrazz.com/unit" "prober")) -}}
{{- $checked := list -}}
{{- $listeners := list -}}
{{- range $check := $unit.checks -}}
{{- range $type := list "http" "tcp" "mcp" -}}
{{- with index $check $type -}}
{{- if .connection -}}
{{- $checked = append $checked .connection -}}
{{- else -}}
{{- $listeners = append $listeners (dict "check" $check.name "target" (ternary $unit.name (.workload | default $unit.name) (not (not $external))) "port" (include "manifest.listenerPort" (dict "unit" $unit "check" $check.name "target" .) | int)) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- $ingress := dict -}}
{{- $egress := dict -}}
{{- $env := dict -}}
{{- $admitted := dict -}}
{{- range $target := $targets -}}
{{- /* invariant: a unit is one trust zone: its own pods reach each other; k3s' own get no rule of ours. */ -}}
{{- $_ := set $ingress $target (ternary list (list (dict "from" (list $own))) (not (not $unit.bundled))) -}}
{{- $_ := set $egress $target (list $dns (dict "to" (list $own))) -}}
{{- $_ := set $env $target dict -}}
{{- $_ := set $admitted $target dict -}}
{{- end -}}

{{- range $entry := $unit.exposes -}}
{{- if not (hasPrefix "*." ($entry.host | default "")) -}}
{{- $target := ternary $unit.name (include "manifest.exposedWorkload" (dict "unit" $unit "entry" $entry)) (not (not $external)) -}}
{{- if not (hasKey $ingress $target) -}}
{{- fail (printf "connections.exposes.%s: no workload %q in runtime (declared: %s)" $entry.name $target (join ", " $targets)) -}}
{{- end -}}
{{- $port := include "manifest.exposedPort" (dict "unit" $unit "entry" $entry) | int -}}
{{- $peers := list -}}
{{- range $to := $entry.to -}}
{{- if has $to (list "internet" "tailnet") -}}
{{- if not $entry.host -}}
{{- fail (printf "connections.exposes.%s is exposed to %s, which reaches it through Traefik: it needs a `host`" $entry.name $to) -}}
{{- end -}}
{{- $peers = append $peers $traefik -}}
{{- else if eq $to "applications" -}}
{{- $peers = append $peers (dict "namespaceSelector" (dict "matchLabels" (dict "studio.jterrazz.com/tier" "app"))) -}}
{{- else if eq $to "apiserver" -}}
{{- $peers = append $peers $everywhere -}}
{{- else if hasKey $units $to -}}
{{- $peer := index $units $to -}}
{{- $peers = append $peers (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" $peer.namespace)) "podSelector" (dict "matchLabels" $peer.selector)) -}}
{{- else if has (printf "platform-%s" $to) $namespaces -}}
{{- $peers = append $peers (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" (printf "platform-%s" $to)))) -}}
{{- else -}}
{{- /* invariant: a name the catalog does not hold is an Application: its namespaces state it. */ -}}
{{- $peers = append $peers (dict "namespaceSelector" (dict "matchLabels" (dict "studio.jterrazz.com/app" $to))) -}}
{{- end -}}
{{- end -}}
{{- if and $.Values.context.prober.enabled (or (has $entry.name $checked) (eq $entry.kind "mcp") $entry.host) -}}
{{- $peers = append $peers $prober -}}
{{- end -}}
{{- $byPort := index $admitted $target -}}
{{- $_ := set $byPort (toString $port) (concat (index $byPort (toString $port) | default list) $peers | uniq) -}}
{{- end -}}
{{- end -}}
{{- range $listener := $listeners -}}
{{- if not (hasKey $admitted $listener.target) -}}
{{- fail (printf "health.checks.%s: no workload %q in runtime (declared: %s)" $listener.check $listener.target (join ", " $targets)) -}}
{{- end -}}
{{- if $.Values.context.prober.enabled -}}
{{- $byPort := index $admitted $listener.target -}}
{{- $_ := set $byPort (toString $listener.port) (append (index $byPort (toString $listener.port) | default list) $prober | uniq) -}}
{{- end -}}
{{- end -}}
{{- /* invariant: one rule per port, so two routes to one port never repeat their peers. */ -}}
{{- range $target, $byPort := $admitted -}}
{{- range $port := keys $byPort | sortAlpha -}}
{{- $_ := set $ingress $target (append (index $ingress $target) (dict "from" (index $byPort $port) "ports" (list (dict "port" (int $port))))) -}}
{{- end -}}
{{- end -}}

{{- range $consumed := $unit.consumes -}}
{{- $name := $consumed -}}
{{- $only := list -}}
{{- $address := "" -}}
{{- $application := false -}}
{{- if kindIs "map" $consumed -}}
{{- $name = $consumed.name | default $consumed.application -}}
{{- $application = hasKey $consumed "application" -}}
{{- $only = $consumed.workloads | default list -}}
{{- $address = $consumed.address | default "" -}}
{{- end -}}
{{- range $only -}}
{{- if not (has . $targets) -}}
{{- fail (printf "connections.consumes.%s: no workload %q in runtime (declared: %s)" $name . (join ", " $targets)) -}}
{{- end -}}
{{- end -}}
{{- $rules := list -}}
{{- $injected := dict -}}
{{- /* hazard: an Application writes its own policies, so the ownership policy refuses it any address
block but the public internet (charts/cluster): what it would refuse at admission fails here. */ -}}
{{- if and $unit.isApp (or $address (has $name (list "apiserver" "anywhere"))) -}}
{{- fail (printf "connections.consumes.%s: an Application dials named units, capabilities and the public internet; an address, `apiserver` and `anywhere` are a Service's" $name) -}}
{{- end -}}
{{- if $application -}}
{{- /* invariant: an Application is in no catalog: its namespaces state its name, its own policy admits the caller. */ -}}
{{- $ports := list -}}
{{- range $consumed.ports -}}{{- $ports = append $ports (dict "port" (int .)) -}}{{- end -}}
{{- $rules = list (dict "to" (list (dict "namespaceSelector" (dict "matchLabels" (dict "studio.jterrazz.com/app" $name)))) "ports" $ports) -}}
{{- else if $address -}}
{{- if not (regexMatch "^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$" $address) -}}
{{- fail (printf "connections.consumes.%s: %q is not one IPv4 address" $name $address) -}}
{{- end -}}
{{- $ports := list -}}
{{- range $consumed.ports -}}{{- $ports = append $ports (dict "port" (int .)) -}}{{- end -}}
{{- $rules = list (dict "to" (list (dict "ipBlock" (dict "cidr" (printf "%s/32" $address)))) "ports" $ports) -}}
{{- else if eq $name "internet" -}}
{{- /* invariant: also excepts the tailnet, OrbStack's machine network and link-local. */ -}}
{{- $ports := list -}}
{{- if kindIs "map" $consumed -}}{{- range $consumed.ports -}}{{- $ports = append $ports (dict "port" (int .)) -}}{{- end -}}{{- end -}}
{{- $rules = list (dict "to" (list (dict "ipBlock" (dict "cidr" "0.0.0.0/0" "except" (list "10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16" "100.64.0.0/10" "198.19.0.0/16" "169.254.0.0/16")))) "ports" $ports) -}}
{{- else if eq $name "apiserver" -}}
{{- /* hazard: no `except`: the API server is RFC1918 (10.43.0.1:443 -> node:6443) (ADR-011). */ -}}
{{- $rules = list (dict "to" (list $everywhere) "ports" (list (dict "port" 443) (dict "port" 6443))) -}}
{{- else if eq $name "anywhere" -}}
{{- $rules = list (dict "to" (list $everywhere)) -}}
{{- else -}}
{{- $provider := $name -}}
{{- if hasKey $capabilities $name -}}
{{- $provider = (index $capabilities $name).unit -}}
{{- $injected = (index $capabilities $name).env | default dict -}}
{{- end -}}
{{- if hasKey $units $provider -}}
{{- $offer := index $units $provider -}}
{{- range $entry := $offer.exposes -}}
{{- if or (has $unit.name $entry.to) (and $unit.isApp (has "applications" $entry.to)) (and (not $unit.isApp) (has $unit.capability $entry.to)) -}}
{{- $rules = append $rules (dict "to" (list (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" $offer.namespace)) "podSelector" (dict "matchLabels" $entry.selector))) "ports" (list (dict "port" (int $entry.port)))) -}}
{{- end -}}
{{- end -}}
{{- if not $rules -}}
{{- fail (printf "connections.consumes: %s consumes %q, but %s exposes nothing to it; a flow takes both sides (add %s to an `exposes ... to:` of %s)" $unit.name $name $provider $unit.name $provider) -}}
{{- end -}}
{{- else -}}
{{- /* hazard: a typo must fail here: silently, it would be a consumer with no endpoint and no rule. */ -}}
{{- fail (printf "connections.consumes: unknown name %q (valid: internet, apiserver, anywhere, a capability: %s; a unit: %s; an Application is `{application: <name>}`)" $name (keys $capabilities | sortAlpha | join ", ") (keys $units | sortAlpha | join ", ")) -}}
{{- end -}}
{{- end -}}
{{- range $target := $targets -}}
{{- if or (not $only) (has $target $only) -}}
{{- $_ := set $egress $target (concat (index $egress $target) $rules) -}}
{{- $_ := set $env $target (merge (index $env $target) $injected) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- dict "targets" $targets "ingress" $ingress "egress" $egress "env" $env | toYaml -}}
{{- end -}}
