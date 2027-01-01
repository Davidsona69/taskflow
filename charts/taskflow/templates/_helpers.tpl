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
{{- if .Values.vault.enabled }}
- { name: DATABASE_URL_FILE, value: /vault/secrets/database-url }
{{- else }}
- name: DATABASE_URL
  value: postgresql://$(POSTGRES_USER):$(POSTGRES_PASSWORD)@{{ .Values.database.host }}:5432/$(POSTGRES_DB)
{{- end }}
{{- end -}}

{{/* Without Vault, the user and password come from a Kubernetes Secret, as environment variables. */}}
{{- define "taskflow.envFrom" -}}
{{- if not .Values.vault.enabled }}
envFrom: [{ secretRef: { name: {{ .Values.database.secretName }} } }]
{{- end }}
{{- end -}}

{{/* With Vault, a helper container next to ours fetches them, writes the file, and keeps it up to date. */}}
{{- define "taskflow.vault" -}}
vault.hashicorp.com/agent-inject: "true"
vault.hashicorp.com/role: {{ .Values.vault.role }}
vault.hashicorp.com/agent-service-account-token-volume-name: vault-token
vault.hashicorp.com/template-static-secret-render-interval: {{ .Values.vault.refresh }}
vault.hashicorp.com/agent-inject-secret-database-url: {{ .Values.vault.path }}
vault.hashicorp.com/agent-inject-template-database-url: |
  {{ printf "{{- with secret %q -}}" .Values.vault.path }}
  postgresql://{{ "{{ .Data.data.username }}:{{ .Data.data.password }}" }}@{{ .Values.database.host }}:5432/taskflow
  {{ "{{- end -}}" }}
{{- end -}}

{{/* The pod's proof of who it is, made for Vault alone. Kubernetes itself would not accept it. */}}
{{- define "taskflow.vaultVolumes" -}}
{{- if .Values.vault.enabled }}
volumes:
  - name: vault-token
    projected: { sources: [{ serviceAccountToken: { path: token, audience: vault, expirationSeconds: 7200 } }] }
{{- end }}
{{- end -}}
