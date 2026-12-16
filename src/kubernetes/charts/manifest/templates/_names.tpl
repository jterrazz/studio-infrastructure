{{- define "manifest.names" -}}
{{- .Files.Get "files/names.yaml" -}}
{{- end -}}
