{{/*
Resource name. The standard Helm idiom: when the release is already named after
the chart, do not stutter into "pact-broker-pact-broker".

Installing as `helm install pact-broker charts/pact-broker` therefore yields a
Service called plainly `pact-broker`, which is what the services' default
broker URL expects.
*/}}
{{- define "pactBroker.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := .Chart.Name -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "pactBroker.postgresName" -}}
{{- printf "%s-postgres" (include "pactBroker.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "pactBroker.authSecretName" -}}
{{- if .Values.auth.existingSecret -}}
{{- .Values.auth.existingSecret -}}
{{- else -}}
{{- printf "%s-auth" (include "pactBroker.fullname" .) -}}
{{- end -}}
{{- end -}}

{{- define "pactBroker.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: pact-demo
{{- end -}}

{{- define "pactBroker.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
