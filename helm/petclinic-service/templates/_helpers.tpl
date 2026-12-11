{{/*
Effective values: top-level values with the `environments.<environment>` block of the
per-service file merged on top. This is how per-service, per-environment settings
(prod replicas, HPA bounds, PDB) live next to the service they belong to.
Note: mergeOverwrite does not let an empty/false value override a non-empty one, so
environment blocks may only switch things ON or set non-zero numbers.
Usage in templates: {{- $v := include "petclinic.values" . | fromYaml }}
*/}}
{{- define "petclinic.values" -}}
{{- $envs := .Values.environments | default dict -}}
{{- $override := index $envs (.Values.environment | default "") | default dict -}}
{{- mergeOverwrite (deepCopy (omit .Values "environments")) (deepCopy $override) | toYaml -}}
{{- end -}}

{{- define "petclinic.name" -}}
{{- required "values: `name` (the service name) is required" .Values.name -}}
{{- end -}}

{{- define "petclinic.namespace" -}}
{{- .Values.namespace | default .Release.Namespace -}}
{{- end -}}

{{/* Selector labels: kept to `name` only so they match the existing Deployments (selectors are immutable). */}}
{{- define "petclinic.selectorLabels" -}}
app.kubernetes.io/name: {{ include "petclinic.name" . }}
{{- end -}}

{{/* Common labels. Pass a dict: (dict "ctx" . "component" "<component>") */}}
{{- define "petclinic.labels" -}}
app.kubernetes.io/name: {{ include "petclinic.name" .ctx }}
app.kubernetes.io/instance: {{ .ctx.Release.Name }}
app.kubernetes.io/part-of: petclinic
app.kubernetes.io/managed-by: {{ .ctx.Release.Service }}
app.kubernetes.io/component: {{ .component }}
helm.sh/chart: {{ printf "%s-%s" .ctx.Chart.Name .ctx.Chart.Version | quote }}
{{- end -}}

{{/* Image reference. A full `image.repository` wins; otherwise registry/project/name. */}}
{{- define "petclinic.image" -}}
{{- $i := .image -}}
{{- $repo := $i.repository | default (printf "%s/%s/%s" $i.registry $i.project $i.name) -}}
{{- printf "%s:%s" $repo ($i.tag | toString) -}}
{{- end -}}

{{/* HTTP probe. Pass the probe map; `path` becomes httpGet, everything else is passed through. */}}
{{- define "petclinic.probe" -}}
httpGet:
  path: {{ .path }}
  port: http
{{- with (omit . "path") }}
{{ toYaml . }}
{{- end }}
{{- end -}}
