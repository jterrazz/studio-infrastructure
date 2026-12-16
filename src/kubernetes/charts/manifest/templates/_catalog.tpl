{{- /* invariant: a Record is both the published offering and what the live cluster reports.
       Index only for rendering. Wildcard certificates are never network peers. */ -}}
{{- define "manifest.catalog" -}}
{{- if .Values.context.catalog -}}
{{- toYaml .Values.context.catalog -}}
{{- else -}}
{{- $units := dict -}}
{{- $capabilities := dict -}}
{{- range $record := .Files.Get "files/generated/catalog.yaml" | fromYamlArray -}}
{{- $name := $record.metadata.name -}}
{{- $spec := $record.spec -}}
{{- $offers := list -}}
{{- range $entry := $spec.exposes -}}
{{- if not $entry.certificate -}}
{{- $offers = append $offers $entry -}}
{{- with $entry.env -}}
{{- if hasKey $capabilities $entry.name }}{{ fail (printf "duplicate capability %s" $entry.name) }}{{ end -}}
{{- $_ := set $capabilities $entry.name (dict "unit" $name "env" .) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $_ := set $units $name (dict "capability" $spec.capability "namespace" $spec.namespace "selector" $spec.selector "exposes" $offers "volumes" $spec.volumePaths) -}}
{{- end -}}
{{- dict "units" $units "capabilities" $capabilities | toYaml -}}
{{- end -}}
{{- end -}}
