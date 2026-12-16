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
{{- /* invariant: the Applications granted `checked-units` (files/grants.yaml) are admitted on
everything this unit checks: a routed entry, an mcp entry, what `health.checks` names. Each is
`scope: shared`, so its namespace is its name, and its pods carry its unit label. */ -}}
{{- $grants := .Files.Get "files/grants.yaml" | fromYaml | default dict -}}
{{- $probers := list -}}
{{- range $app := index $grants "checked-units" | default list -}}
{{- $probers = append $probers (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" $app)) "podSelector" (dict "matchLabels" (dict "studio.jterrazz.com/unit" $app))) -}}
{{- end -}}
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
{{- $reads := dict -}}
{{- $admitted := dict -}}
{{- range $target := $targets -}}
{{- /* invariant: a unit is one trust zone: its own pods reach each other; k3s' own get no rule of ours. */ -}}
{{- $_ := set $ingress $target (ternary list (list (dict "from" (list $own))) (not (not $unit.bundled))) -}}
{{- $_ := set $egress $target (list $dns (dict "to" (list $own))) -}}
{{- $_ := set $env $target dict -}}
{{- $_ := set $reads $target false -}}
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
{{- /* hazard: temporary: an application namespace is tier `application`, `app` until its next
       deploy relabels it (studio-actions rollout.sh); both until the tier label is narrowed. */ -}}
{{- $peers = append $peers (dict "namespaceSelector" (dict "matchExpressions" (list (dict "key" "studio.jterrazz.com/tier" "operator" "In" "values" (list "app" "application"))))) -}}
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
{{- /* invariant: a scraped entry is offered to VictoriaMetrics by its own `to`, so the consent is
       written once, where the reader of the policy looks for it. */ -}}
{{- if and $entry.scrape $external -}}
{{- fail (printf "connections.exposes.%s: `scrape` annotates this chart's pods; an upstream chart's are annotated by its own values" $entry.name) -}}
{{- end -}}
{{- if and $entry.scrape (not (has "victoria-metrics" $entry.to)) -}}
{{- fail (printf "connections.exposes.%s: `scrape` asks VictoriaMetrics to read it, so its `to` names victoria-metrics" $entry.name) -}}
{{- end -}}
{{- $unchecked := and (eq $entry.kind "mcp") (hasKey $entry "smoke") (kindIs "bool" $entry.smoke) (not $entry.smoke) -}}
{{- if or (has $entry.name $checked) (and (eq $entry.kind "mcp") (not $unchecked)) $entry.host -}}
{{- $peers = concat $peers $probers -}}
{{- end -}}
{{- $byPort := index $admitted $target -}}
{{- $_ := set $byPort (toString $port) (concat (index $byPort (toString $port) | default list) $peers | uniq) -}}
{{- end -}}
{{- end -}}
{{- range $listener := $listeners -}}
{{- if not (hasKey $admitted $listener.target) -}}
{{- fail (printf "health.checks.%s: no workload %q in runtime (declared: %s)" $listener.check $listener.target (join ", " $targets)) -}}
{{- end -}}
{{- if $probers -}}
{{- $byPort := index $admitted $listener.target -}}
{{- $_ := set $byPort (toString $listener.port) (concat (index $byPort (toString $listener.port) | default list) $probers | uniq) -}}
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
{{- else if or (eq $name "records") (eq $name "checked-units") -}}
{{- /* hazard: a grant, never a word any Application may write: the portal and the prober alone
       (files/grants.yaml), each `scope: shared` so its ServiceAccount is <app>/<app>. */ -}}
{{- if not (has $unit.name (index $grants $name | default list)) -}}
{{- fail (printf "connections.consumes.%s: granted to %s alone (files/grants.yaml); %s is not" $name (index $grants $name | default list | join ", ") $unit.name) -}}
{{- end -}}
{{- if not (and $unit.isApp $unit.shared) -}}
{{- fail (printf "connections.consumes.%s: granted to a `scope: shared` Application, whose namespace and ServiceAccount are its name" $name) -}}
{{- end -}}
{{- if eq $name "records" -}}
{{- /* invariant: the Records' one reader path: the API server, whose ClusterIP a pod's packet
       reaches translated to the node's address on 6443, the port this rule names and no other. */ -}}
{{- $rules = list (dict "to" (list $everywhere) "ports" (list (dict "port" 6443 "protocol" "TCP"))) -}}
{{- range $target := $targets -}}
{{- if or (not $only) (has $target $only) }}{{ $_ := set $reads $target true }}{{ end -}}
{{- end -}}
{{- else -}}
{{- /* invariant: every namespace of the estate and Traefik's pod; each checked unit's own ingress
       then admits the prober on the ports it checks, and nothing else.
       hazard: temporary: the tier's old values (app, platform) beside its new ones (application,
       service) until every namespace carries a new one and the label is narrowed. */ -}}
{{- $rules = list (dict "to" (list
      (dict "namespaceSelector" (dict "matchExpressions" (list (dict "key" "studio.jterrazz.com/tier" "operator" "In" "values" (list "app" "application" "platform" "service")))))
      $traefik)) -}}
{{- end -}}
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
{{- /* invariant: one rule per port: two entries of one port open it once (a capability and its
       former name, during a rename). */ -}}
{{- $rules = $rules | uniq -}}
{{- if not $rules -}}
{{- fail (printf "connections.consumes: %s consumes %q, but %s exposes nothing to it; a flow takes both sides (add %s to an `exposes ... to:` of %s)" $unit.name $name $provider $unit.name $provider) -}}
{{- end -}}
{{- else -}}
{{- /* hazard: a typo must fail here: silently, it would be a consumer with no endpoint and no rule. */ -}}
{{- fail (printf "connections.consumes: unknown name %q (valid: internet, apiserver, anywhere, records, checked-units, a capability: %s; a unit: %s; an Application is `{application: <name>}`)" $name (keys $capabilities | sortAlpha | join ", ") (keys $units | sortAlpha | join ", ")) -}}
{{- end -}}
{{- end -}}
{{- range $target := $targets -}}
{{- if or (not $only) (has $target $only) -}}
{{- $_ := set $egress $target (concat (index $egress $target) $rules) -}}
{{- $_ := set $env $target (merge (index $env $target) $injected) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- dict "targets" $targets "ingress" $ingress "egress" $egress "env" $env "reads" $reads | toYaml -}}
{{- end -}}
