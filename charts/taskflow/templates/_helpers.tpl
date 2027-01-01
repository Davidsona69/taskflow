{{/* The exact image. A digest wins over a tag. */}}
{{- define "taskflow.image" -}}
{{- if .Values.image.digest -}}
{{ .Values.image.repository }}@{{ .Values.image.digest }}
{{- else -}}
{{ .Values.image.repository }}:{{ .Values.image.tag }}
{{- end -}}
{{- end -}}

{{- define "taskflow.labels" -}}
app.kubernetes.io/name: taskflow
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.image.tag | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{/* Security settings shared by the API and the worker. */}}
{{- define "taskflow.podSecurity" -}}
runAsNonRoot: true
runAsUser: 10001
runAsGroup: 10001
seccompProfile: { type: RuntimeDefault }
{{- end -}}

{{- define "taskflow.containerSecurity" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities: { drop: ["ALL"] }
{{- end -}}

{{/* Settings shared by the API and the worker. $(NAME) is filled in by Kubernetes from the Secret. */}}
{{- define "taskflow.env" -}}
- { name: LOG_LEVEL, value: {{ .Values.env.logLevel | quote }} }
- { name: APP_VERSION, value: {{ .Values.image.tag | quote }} }
- { name: REDIS_URL, value: {{ .Values.redis.url | quote }} }
- name: DATABASE_URL
  value: postgresql://$(POSTGRES_USER):$(POSTGRES_PASSWORD)@{{ .Values.database.host }}:5432/$(POSTGRES_DB)
{{- end -}}
