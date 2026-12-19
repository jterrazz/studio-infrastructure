{{/* invariant: every check of the unit, resolved to what the prober dials and judges; the chart
writes the record, the prober is another unit (README.md, Health).
- a check a manifest writes: `http`, `tcp`, `mcp` on a connection of `exposes` (or, for a listener
  `exposes` does not name, a `workload` and `port`), or `metric`, a query and its threshold;
- a route with no `http` check of its own gets one from its smoke contract, at the service level:
  what specs/specs/api asserts from outside once a day, the prober asserts from inside each minute;
- a `kind: mcp` connection with no `mcp` check of its own gets one.
invariant: `internal` goes through the Service and `host` is the Host header to send with it, always.
Input dict: root, unit, connections (name -> the catalog record's entry). Returns {checks: [...]}. */}}
{{/* invariant: the port of a check that names a listener instead of a connection: its own, else
its workload's. Input dict: unit, check (the name), target (the http or tcp block). */}}
{{- define "manifest.listenerPort" -}}
{{- $workload := .target.workload | default .unit.name -}}
{{- $port := .target.port | default (dig $workload "port" "" .unit.workloads) -}}
{{- if not $port -}}
{{- fail (printf "health.checks.%s names no `port`, and workload %s declares none" .check $workload) -}}
{{- end -}}
{{- $port -}}
{{- end -}}

{{- define "manifest.checks" -}}
{{- $unit := .unit -}}
{{- $byName := .connections -}}
{{- $namespace := .root.Release.Namespace -}}
{{- $external := or $unit.chart $unit.bundled -}}
{{- $checks := list -}}
{{- $names := list -}}
{{- $routed := list -}}
{{- $probed := list -}}
{{- range $check := $unit.checks -}}
{{- if has $check.name $names -}}
{{- fail (printf "health.checks: two checks are named %q" $check.name) -}}
{{- end -}}
{{- $names = append $names $check.name -}}
{{- $resolved := dict "name" $check.name "level" ($check.level | default "service") "severity" ($check.severity | default "warning") "for" ($check.for | default "5m") -}}
{{- range $type := list "http" "tcp" "mcp" -}}
{{- with index $check $type -}}
{{- $_ := set $resolved "type" $type -}}
{{- if .connection -}}
{{- if not (hasKey $byName .connection) -}}
{{- fail (printf "health.checks.%s: no connection %q in `exposes` (declared: %s)" $check.name .connection (keys $byName | sortAlpha | join ", ")) -}}
{{- end -}}
{{- $target := index $byName .connection -}}
{{- if not $target.address -}}
{{- fail (printf "health.checks.%s: connection %q is a certificate, not an endpoint" $check.name .connection) -}}
{{- end -}}
{{- $_ := set $resolved "connection" .connection -}}
{{- if eq $type "tcp" -}}
{{- $_ := set $resolved "address" $target.address -}}
{{- else -}}
{{- if and (eq $type "mcp") (ne $target.kind "mcp") -}}
{{- fail (printf "health.checks.%s: connection %q is `kind: %s`; an mcp check names a `kind: mcp` connection" $check.name .connection $target.kind) -}}
{{- end -}}
{{- if not $target.internal -}}
{{- fail (printf "health.checks.%s: connection %q is `kind: tcp`; check it with `tcp`" $check.name .connection) -}}
{{- end -}}
{{- $_ := set $resolved "internal" (ternary (printf "http://%s%s" $target.address .path) $target.internal (not (empty .path))) -}}
{{- with $target.host }}{{ $_ := set $resolved "host" . }}{{ end -}}
{{- with $target.url }}{{ $_ := set $resolved "url" . }}{{ end -}}
{{- if eq $type "http" }}{{ $routed = append $routed .connection }}{{ else }}{{ $probed = append $probed .connection }}{{ end -}}
{{- end -}}
{{- else -}}
{{- /* invariant: a listener `exposes` does not name is dialled through its workload's own
       Service, which carries the port (manifest.ports): the prober dials a Service, never a pod,
       and resolves nothing by label (it holds no right to list pods). */ -}}
{{- if $external -}}
{{- fail (printf "health.checks.%s: an upstream chart's or k3s' pods are no Service of this chart; name a `connection` of `exposes`" $check.name) -}}
{{- end -}}
{{- $workload := .workload | default $unit.name -}}
{{- if not (hasKey $unit.workloads $workload) -}}
{{- fail (printf "health.checks.%s: no workload %q in runtime (declared: %s)" $check.name $workload (keys $unit.workloads | sortAlpha | join ", ")) -}}
{{- end -}}
{{- $address := printf "%s.%s.svc.cluster.local:%d" $workload $namespace (include "manifest.listenerPort" (dict "unit" $unit "check" $check.name "target" .) | int) -}}
{{- if eq $type "tcp" -}}
{{- $_ := set $resolved "address" $address -}}
{{- else -}}
{{- $_ := set $resolved "internal" (printf "http://%s%s" $address (.path | default "/")) -}}
{{- end -}}
{{- end -}}
{{- if eq $type "http" -}}
{{- $_ := set $resolved "expect" (.expect | default "200") -}}
{{- range $key := list "method" "contentType" "match" "maxAge" -}}
{{- with index $check.http $key }}{{ $_ := set $resolved $key . }}{{ end -}}
{{- end -}}
{{- end -}}
{{- if eq $type "mcp" -}}
{{- with .requiredTools }}{{ $_ := set $resolved "requiredTools" . }}{{ end -}}
{{- with .minTools }}{{ $_ := set $resolved "minTools" (int .) }}{{ end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- with $check.metric -}}
{{- $_ := set $resolved "type" "metric" -}}
{{- $_ := set $resolved "query" .query -}}
{{- if hasKey . "below" }}{{ $_ := set $resolved "below" .below }}{{ end -}}
{{- if hasKey . "above" }}{{ $_ := set $resolved "above" .above }}{{ end -}}
{{- $_ := set $resolved "absent" (.absent | default "fail") -}}
{{- end -}}
{{- $checks = append $checks $resolved -}}
{{- end -}}

{{- range $entry := $unit.exposes -}}
{{- $target := index $byName $entry.name -}}
{{- /* invariant: the smoke contract of routes.yaml, restated for the inside: same path past the
       prefix Traefik strips, same codes; a redirect and an opted-out route have none. */ -}}
{{- if and $entry.host $target.internal (not $entry.redirectTo) (ne $entry.kind "mcp") (not (has $entry.name $routed)) (not (has $entry.name $names)) -}}
{{- $path := $entry.path | default "/" -}}
{{- $strip := "" -}}
{{- if ne $path "/" -}}
{{- $strip = $path -}}
{{- if hasKey $entry "stripPrefix" -}}
{{- if kindIs "bool" $entry.stripPrefix }}{{ $strip = ternary $path "" $entry.stripPrefix }}{{ else }}{{ $strip = toString $entry.stripPrefix }}{{ end -}}
{{- end -}}
{{- end -}}
{{- $workload := include "manifest.exposedWorkload" (dict "unit" $unit "entry" $entry) -}}
{{- $inner := dig $workload "ready" "/" $unit.probes -}}
{{- $probe := not (and (ne $path "/") (ne $strip $path)) -}}
{{- $expect := "200" -}}
{{- $method := "" -}}
{{- if hasKey $entry "smoke" -}}
{{- if kindIs "bool" $entry.smoke -}}
{{- $probe = $entry.smoke -}}
{{- else -}}
{{- $probe = true -}}
{{- with $entry.smoke.path }}{{ $inner = ternary (trimPrefix $strip .) . (and (ne $strip "") (hasPrefix $strip .)) }}{{ end -}}
{{- with $entry.smoke.expect }}{{ $expect = toString . }}{{ end -}}
{{- with $entry.smoke.method }}{{ $method = . }}{{ end -}}
{{- end -}}
{{- end -}}
{{- /* invariant: a check is read-only by construction: a route whose smoke contract writes
       (POST) is proved from outside alone, never by the prober. */ -}}
{{- if and $probe (ne $method "POST") -}}
{{- $derived := dict "name" $entry.name "level" "service" "severity" "warning" "for" "5m" "type" "http" "connection" $entry.name
      "internal" (printf "http://%s%s" $target.address ($inner | default "/")) "host" $entry.host "url" $target.url "expect" $expect -}}
{{- with $method }}{{ $_ := set $derived "method" . }}{{ end -}}
{{- $checks = append $checks $derived -}}
{{- end -}}
{{- end -}}
{{- /* invariant: `smoke: false` on an mcp entry is a server that answers no one without a
       credential, which the prober never holds: its check is the gateway's (ADR-038). */ -}}
{{- if and (eq $entry.kind "mcp") (not (has $entry.name $probed)) (not (and (hasKey $entry "smoke") (kindIs "bool" $entry.smoke) (not $entry.smoke))) -}}
{{- $checks = append $checks (merge (dict "name" (printf "%s-mcp" $entry.name) "level" "service" "severity" "warning" "for" "5m" "type" "mcp" "connection" $entry.name) (pick $target "internal" "host" "url")) -}}
{{- end -}}
{{- end -}}
{{- dict "checks" $checks | toYaml -}}
{{- end -}}
