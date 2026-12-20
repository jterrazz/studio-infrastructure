{{/* invariant: `<n>Mi` or `<n>Gi` in MiB, else "", which every caller leaves alone. */}}
{{- define "manifest.memMi" -}}
{{- $mem := . | toString -}}
{{- if hasSuffix "Mi" $mem -}}
{{- trimSuffix "Mi" $mem | int -}}
{{- else if hasSuffix "Gi" $mem -}}
{{- mul (trimSuffix "Gi" $mem | int) 1024 -}}
{{- end -}}
{{- end -}}

{{/* invariant: memoryLimit, else twice the request in Mi. Input: the workload's resources. */}}
{{- define "manifest.memoryLimit" -}}
{{- if .memoryLimit -}}
{{- .memoryLimit -}}
{{- else -}}
{{- $mi := include "manifest.memMi" .memory -}}
{{- if $mi -}}
{{- printf "%dMi" (mul ($mi | int) 2) -}}
{{- else -}}
{{- .memory -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/* invariant: 75% of the request, and nothing below 512Mi, where the cap starved SSR boot.
Input: the workload's resources. */}}
{{- define "manifest.nodeMaxOldSpace" -}}
{{- $reqMi := include "manifest.memMi" .memory | default "0" | int -}}
{{- if ge $reqMi 512 -}}
{{- div (mul $reqMi 3) 4 -}}
{{- end -}}
{{- end -}}

{{/* invariant: an image on our registry gets the pull secret; nothing else does. Input dict: root, workload. */}}
{{- define "manifest.privateImage" -}}
{{- if hasPrefix (printf "%s/" (include "manifest.names" .root | fromYaml).registry.host) .workload.image -}}
true
{{- end -}}
{{- end -}}

{{/* invariant: the hardened defaults with the workload's securityContext merged over them; anything
past baseline Pod Security fails the render. Input dict: workload. */}}
{{- define "manifest.containerSecurityContext" -}}
{{- $defaults := dict
      "allowPrivilegeEscalation" false
      "capabilities" (dict "drop" (list "ALL"))
      "seccompProfile" (dict "type" "RuntimeDefault") -}}
{{- if not .workload.runAsRoot -}}
{{- $_ := set $defaults "runAsNonRoot" true -}}
{{- end -}}
{{- $override := .workload.securityContext | default dict -}}
{{- if .unit.isApp -}}
{{- if and (hasKey $override "readOnlyRootFilesystem") (not $override.readOnlyRootFilesystem) -}}
{{- fail "an application cannot opt out of its read-only root" -}}
{{- end -}}
{{- $_ := set $defaults "readOnlyRootFilesystem" true -}}
{{- end -}}
{{- $extraCaps := without (dig "capabilities" "add" (list) $override) "NET_BIND_SERVICE" -}}
{{- if or $override.privileged $override.allowPrivilegeEscalation $extraCaps -}}
{{- fail (printf "runtime.%s.securityContext may not set privileged, allowPrivilegeEscalation or add a capability other than NET_BIND_SERVICE: Pod Security refuses them, and this chart refuses them first, at render time" .workload.name) -}}
{{- end -}}
{{- toYaml (mergeOverwrite (deepCopy $defaults) $override) -}}
{{- end -}}

{{/* invariant: the env of one workload: PORT, its own, an Application's telemetry identity, what its
capabilities inject (its own value of the same name wins), the derived NODE_OPTIONS, its secrets.
Input dict: unit, workload, injected (the capabilities' env). */}}
{{- define "manifest.env" -}}
{{- $unit := .unit -}}
{{- $w := .workload -}}
{{- with $w.port }}
- name: PORT
  value: {{ . | quote }}
{{- end }}
{{- range $key, $value := $w.env }}
- name: {{ $key }}
  value: {{ $value | quote }}
{{- end }}
{{- if $unit.isApp }}
{{- if not (hasKey $w.env "OTEL_SERVICE_NAME") }}
- name: OTEL_SERVICE_NAME
  value: {{ $w.name }}
{{- end }}
{{- /* invariant: keep the collector's legacy environment key in sync with the OpenTelemetry attribute. */}}
{{- if not (hasKey $w.env "OTEL_RESOURCE_ATTRIBUTES") }}
- name: OTEL_RESOURCE_ATTRIBUTES
  value: "deployment.environment={{ $unit.environment }},deployment.environment.name={{ $unit.environment }}"
{{- end }}
{{- end }}
{{- range $key, $value := .injected }}
{{- if not (hasKey $w.env $key) }}
- name: {{ $key }}
  value: {{ $value | quote }}
{{- end }}
{{- end }}
{{- $nodeHeap := include "manifest.nodeMaxOldSpace" $w.resources }}
{{- if and $nodeHeap (not (hasKey $w.env "NODE_OPTIONS")) }}
- name: NODE_OPTIONS
  value: "--max-old-space-size={{ $nodeHeap }}"
{{- end }}
{{- range $w.secrets }}
- name: {{ . }}
  valueFrom:
    secretKeyRef:
      name: {{ $unit.secretName }}
      key: {{ . }}
{{- end }}
{{- end -}}

{{/* invariant: the Secret a `secretFiles` value names: `<secret>/<key>` is a Secret the deploy
writes itself, a bare KEY the unit's own synced one. Input dict: unit, value. Returns secret/key. */}}
{{- define "manifest.secretFile" -}}
{{- if contains "/" .value -}}
{{- .value -}}
{{- else -}}
{{- printf "%s/%s" .unit.secretName .value -}}
{{- end -}}
{{- end -}}

{{- define "manifest.fileKey" -}}
{{- . | trimPrefix "/" | replace "/" "_" -}}
{{- end -}}

{{/* Input dict: unit, workload. */}}
{{- define "manifest.volumeMounts" -}}
{{- $unit := .unit -}}
{{- range $volume, $path := .workload.mounts }}
- name: {{ $volume }}
  mountPath: {{ $path }}
{{- end }}
{{- range $path, $source := .workload.files }}
- name: files
  mountPath: {{ $path }}
  subPath: {{ include "manifest.fileKey" $path }}
  readOnly: true
{{- end }}
{{- range $index, $mount := (fromYaml (include "manifest.secretDirs" .)).dirs }}
- name: secret-files-{{ $index }}
  mountPath: {{ $mount.dir }}
  readOnly: true
{{- end }}
{{- if $unit.isApp }}
- name: runtime-tmp
  mountPath: /tmp
{{- end }}
{{- end -}}

{{/* invariant: `secretFiles` mounts DIRECTORIES: every file of one directory comes from one Secret,
as one volume holding the declared keys alone, each under its file's name.
hazard: never a subPath, which the kubelet does not refresh: a rotated key (the registry's
htpasswd) would reach the pod only at its next restart.
Input dict: unit, workload. Returns {dirs: [{dir, secret, items: [{key, path}]}]}. */}}
{{- define "manifest.secretDirs" -}}
{{- $unit := .unit -}}
{{- $w := .workload -}}
{{- $byDir := dict -}}
{{- range $path, $value := $w.secretFiles -}}
{{- $ref := splitn "/" 2 (include "manifest.secretFile" (dict "unit" $unit "value" $value)) -}}
{{- $dir := dir $path -}}
{{- $entry := index $byDir $dir | default (dict "dir" $dir "secret" $ref._0 "items" list) -}}
{{- if ne $entry.secret $ref._0 -}}
{{- fail (printf "runtime.%s.secretFiles: %s takes files from two Secrets (%s, %s); a directory is one volume" $w.name $dir $entry.secret $ref._0) -}}
{{- end -}}
{{- $_ := set $entry "items" (append $entry.items (dict "key" $ref._1 "path" (base $path))) -}}
{{- $_ := set $byDir $dir $entry -}}
{{- end -}}
{{- $dirs := list -}}
{{- range $dir := keys $byDir | sortAlpha -}}{{- $dirs = append $dirs (index $byDir $dir) -}}{{- end -}}
{{- dict "dirs" $dirs | toYaml -}}
{{- end -}}

{{/* Input dict: unit, workload. */}}
{{- define "manifest.volumes" -}}
{{- $unit := .unit -}}
{{- range $volume, $path := .workload.mounts }}
- name: {{ $volume }}
  persistentVolumeClaim:
    claimName: {{ (index $unit.storage $volume).claim }}
{{- end }}
{{- if .workload.files }}
- name: files
  configMap:
    name: {{ .workload.name }}-files
{{- end }}
{{- range $index, $mount := (fromYaml (include "manifest.secretDirs" .)).dirs }}
- name: secret-files-{{ $index }}
  secret:
    secretName: {{ $mount.secret }}
    items:
      {{- range $mount.items }}
      - key: {{ .key }}
        path: {{ .path }}
      {{- end }}
{{- end }}
{{- if $unit.isApp }}
- name: runtime-tmp
  emptyDir: {sizeLimit: 256Mi}
{{- end }}
{{- end -}}

{{/* invariant: `exec`, else httpGet on `ready` (`alive` for startup and liveness when set), else the
port accepting a connection; a workload with no port and no probe is not probed, never faked.
Input dict: workload, probe (the unit's health.probes entry), liveness. Returns "" for none. */}}
{{- define "manifest.probe" -}}
{{- $probe := .probe | default dict -}}
{{- if $probe.exec -}}
exec:
  command:
    {{- range $probe.exec }}
    - {{ . | quote }}
    {{- end }}
{{- else if and .workload.port (or $probe.ready $probe.alive) -}}
httpGet:
  path: {{ ternary $probe.alive ($probe.ready | default $probe.alive) (and .liveness (not (empty $probe.alive))) }}
  port: {{ .workload.port }}
{{- else if .workload.port -}}
tcpSocket:
  port: {{ .workload.port }}
{{- end -}}
{{- end -}}

{{/* invariant: one container shape for the workload and its startup task: same image, env,
secrets, volumes, securityContext and resources. Input dict: unit, workload, injected. */}}
{{- define "manifest.containerBase" -}}
image: {{ .workload.image }}
securityContext:
  {{- include "manifest.containerSecurityContext" . | nindent 2 }}
{{- end -}}

{{- define "manifest.containerTail" -}}
{{- $env := include "manifest.env" . | trim -}}
{{- if $env }}
env:
  {{- $env | nindent 2 }}
{{- end }}
{{- $mounts := include "manifest.volumeMounts" . | trim -}}
{{- if $mounts }}
volumeMounts:
  {{- $mounts | nindent 2 }}
{{- end }}
resources:
  requests:
    cpu: {{ .workload.resources.cpu }}
    memory: {{ .workload.resources.memory }}
  limits:
    memory: {{ include "manifest.memoryLimit" .workload.resources }}
{{- end -}}

{{/* invariant: the pod of a workload, shared by its Deployment and its CronJob.
Input dict: root, unit, workload, injected, probe, ports, job (bool). */}}
{{- define "manifest.podSpec" -}}
{{- $w := .workload -}}
{{- /* invariant: no token, unless the workload consumes `records`: then the unit's own
       ServiceAccount, the one record-reader binds (charts/cluster), and its token. */ -}}
{{- if .reads }}
serviceAccountName: {{ .unit.name }}
automountServiceAccountToken: true
{{- else }}
automountServiceAccountToken: false
{{- end }}
{{- if not $w.runAsRoot }}
securityContext:
  runAsUser: 1000
  runAsGroup: 1000
  fsGroup: 1000
{{- end }}
{{- if include "manifest.privateImage" (dict "root" .root "workload" $w) }}
imagePullSecrets:
  - name: registry-credentials
{{- end }}
{{- if .job }}
restartPolicy: OnFailure
{{- end }}
{{- with $w.hostAliases }}
hostAliases:
  {{- range $ip := keys . | sortAlpha }}
  - ip: {{ $ip | quote }}
    hostnames:
      {{- range index $w.hostAliases $ip }}
      - {{ . | quote }}
      {{- end }}
  {{- end }}
{{- end }}
{{- /* invariant: the startup task runs as the workload runs, as an argv (no shell, so a distroless
       image works). A failing one holds the new pod in Init (README.md, migrate). */}}
{{- with $w.migrate }}
initContainers:
  - name: migrate
    {{- include "manifest.containerBase" $ | nindent 4 }}
    command:
      {{- range . }}
      - {{ . | quote }}
      {{- end }}
    {{- include "manifest.containerTail" $ | trim | nindent 4 }}
{{- end }}
containers:
  - name: {{ $w.name }}
    {{- include "manifest.containerBase" . | nindent 4 }}
    {{- with $w.command }}
    command:
      {{- range . }}
      - {{ . | quote }}
      {{- end }}
    {{- end }}
    {{- with $w.args }}
    args:
      {{- range . }}
      - {{ . | quote }}
      {{- end }}
    {{- end }}
    {{- with .ports }}
    ports:
      {{- range . }}
      - containerPort: {{ . }}
      {{- end }}
    {{- end }}
    {{- if not .job }}
    {{- /* hazard: Traefik keeps routing to a terminating pod until its endpoint is removed; the
           sleep holds SIGTERM until it is, inside the default 30s grace period. */}}
    lifecycle:
      preStop:
        sleep:
          seconds: 5
    {{- end }}
    {{- include "manifest.containerTail" . | trim | nindent 4 }}
    {{- if not .job }}
    {{- /* value: 5s, not 1s: a Node app doing background work answers late; 30 x 10s of boot grace. */}}
    {{- with include "manifest.probe" (dict "workload" $w "probe" .probe "liveness" true) }}
    startupProbe:
      {{- . | nindent 6 }}
      timeoutSeconds: 5
      failureThreshold: 30
    livenessProbe:
      {{- . | nindent 6 }}
      timeoutSeconds: 5
    {{- end }}
    {{- with include "manifest.probe" (dict "workload" $w "probe" .probe "liveness" false) }}
    readinessProbe:
      {{- . | nindent 6 }}
      timeoutSeconds: 5
    {{- end }}
    {{- end }}
{{- with include "manifest.volumes" . | trim }}
volumes:
  {{- . | nindent 2 }}
{{- end }}
{{- end -}}

{{/* invariant: the ports a workload listens on: its own, then what `exposes` adds, then what a
check names on it (the prober dials the Service, never a pod). Input dict: unit, workload. */}}
{{- define "manifest.ports" -}}
{{- $ports := list -}}
{{- with .workload.port }}{{ $ports = append $ports (int .) }}{{ end -}}
{{- range $entry := .unit.exposes -}}
{{- if and $entry.port (eq (include "manifest.exposedWorkload" (dict "unit" $.unit "entry" $entry)) $.workload.name) -}}
{{- $ports = append $ports (int $entry.port) -}}
{{- end -}}
{{- end -}}
{{- range $check := .unit.checks -}}
{{- range $type := list "http" "tcp" -}}
{{- with index $check $type -}}
{{- if and (not .connection) (eq (.workload | default $.unit.name) $.workload.name) .port -}}
{{- $ports = append $ports (int .port) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $ports | uniq | toJson -}}
{{- end -}}
