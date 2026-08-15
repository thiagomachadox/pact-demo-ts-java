{{/*
=============================================================================
pact-contract-gate — shared contract-testing templates
=============================================================================

A library chart: it renders nothing itself, it only exports named templates
that the service charts include. This is how both services get an identical
gate without copy-pasting a hundred lines of Job spec into each chart.
*/}}

{{/* Standard fullname: avoid "product-service-product-service". */}}
{{- define "pactGate.fullname" -}}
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

{{/*
The name this application is known by in the Pact Broker.

It must match the `consumer`/`provider` name baked into the tests exactly.
Defaulting it to the chart name keeps the two in step, but it is overridable
because broker names and chart names are not always the same thing.
*/}}
{{- define "pactGate.pacticipant" -}}
{{- .Values.pacticipantName | default .Chart.Name -}}
{{- end -}}

{{- define "pactGate.brokerUrl" -}}
{{- required "pactBroker.url is required" .Values.pactBroker.url | trimSuffix "/" -}}
{{- end -}}

{{- define "pactGate.brokerSecretName" -}}
{{- if .Values.pactBroker.existingSecret -}}
{{- .Values.pactBroker.existingSecret -}}
{{- else -}}
{{- printf "%s-broker-auth" (include "pactGate.fullname" .) -}}
{{- end -}}
{{- end -}}

{{- define "pactGate.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.appVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: pact-demo
{{- end -}}

{{- define "pactGate.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "pactGate.image" -}}
{{- $registry := .Values.image.registry | default "" -}}
{{- $tag := .Values.image.tag | default "dev" -}}
{{- if $registry -}}
{{- printf "%s/%s:%s" (trimSuffix "/" $registry) .Values.image.repository $tag -}}
{{- else -}}
{{- printf "%s:%s" .Values.image.repository $tag -}}
{{- end -}}
{{- end -}}

{{/*
Broker credentials, from a Secret so they do not show up in
`kubectl describe pod`.
*/}}
{{- define "pactGate.brokerEnv" -}}
- name: PACT_BROKER_BASE_URL
  value: {{ include "pactGate.brokerUrl" . | quote }}
- name: PACT_BROKER_USERNAME
  valueFrom:
    secretKeyRef:
      name: {{ include "pactGate.brokerSecretName" . }}
      key: username
- name: PACT_BROKER_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "pactGate.brokerSecretName" . }}
      key: password
{{- end -}}

{{/*
Blocks until the broker answers. Without it a hook Job can lose a race against
a broker that is still booting and fail a release for no good reason.
*/}}
{{- define "pactGate.waitForBroker" -}}
- name: wait-for-broker
  image: {{ .Values.pactBroker.cliImage | quote }}
  command:
    - sh
    - -c
    - |
      echo "waiting for broker at $PACT_BROKER_BASE_URL"
      until wget -qO- "$PACT_BROKER_BASE_URL/diagnostic/status/heartbeat" >/dev/null 2>&1; do
        sleep 3
      done
      echo "broker is up"
  env:
    - name: PACT_BROKER_BASE_URL
      value: {{ include "pactGate.brokerUrl" . | quote }}
  resources:
    requests:
      cpu: 10m
      memory: 32Mi
{{- end -}}

{{/*
Credentials Secret.

It is a hook, at an earlier weight than the gate, because pre-install hooks run
*before* ordinary resources — a plain Secret would not exist yet when the gate
needs it. `before-hook-creation` (rather than `hook-succeeded`) keeps it alive
for the post-install record-deployment hook too.
*/}}
{{- define "pactGate.secret" -}}
{{- if not .Values.pactBroker.existingSecret -}}
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "pactGate.brokerSecretName" . }}
  labels:
    {{- include "pactGate.labels" . | nindent 4 }}
  annotations:
    helm.sh/hook: pre-install,pre-upgrade
    helm.sh/hook-weight: "-20"
    helm.sh/hook-delete-policy: before-hook-creation
type: Opaque
stringData:
  username: {{ .Values.pactBroker.username | quote }}
  password: {{ .Values.pactBroker.password | quote }}
{{- end -}}
{{- end -}}

{{/*
=============================================================================
THE DEPLOYMENT GATE
=============================================================================

A pre-install/pre-upgrade hook Job running `pact-broker can-i-deploy`. If the
broker says no, the Job exits non-zero, Helm aborts the release, and the
breaking version never reaches a pod.

This is what turns contract testing from a report into a control. A red CI
build can be merged anyway; a failed pre-install hook cannot be deployed past.
*/}}
{{- define "pactGate.canIDeployJob" -}}
{{- if .Values.contractGate.enabled -}}
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ printf "%s-can-i-deploy" (include "pactGate.fullname" .) | trunc 63 | trimSuffix "-" }}
  labels:
    {{- include "pactGate.labels" . | nindent 4 }}
    app.kubernetes.io/component: contract-gate
  annotations:
    helm.sh/hook: pre-install,pre-upgrade
    # After the credentials Secret (-20), before everything else.
    helm.sh/hook-weight: "-10"
    # Keep the finished Job so `kubectl logs` can still explain a refusal.
    # The next release deletes it before recreating.
    helm.sh/hook-delete-policy: before-hook-creation
spec:
  backoffLimit: 0
  activeDeadlineSeconds: {{ .Values.contractGate.activeDeadlineSeconds }}
  template:
    metadata:
      labels:
        {{- include "pactGate.selectorLabels" . | nindent 8 }}
        app.kubernetes.io/component: contract-gate
    spec:
      restartPolicy: Never
      containers:
        - name: can-i-deploy
          image: {{ .Values.pactBroker.cliImage | quote }}
          args:
            - "broker"
            - "can-i-deploy"
            - "--pacticipant"
            - {{ include "pactGate.pacticipant" . | quote }}
            - "--version"
            - {{ .Values.appVersion | quote }}
            - "--to-environment"
            - {{ .Values.environment | quote }}
            # "unknown" is what the broker says while a verification is still
            # running in CI. Retrying beats failing a deploy over a race.
            - "--retry-while-unknown"
            - {{ .Values.contractGate.retryWhileUnknown | quote }}
            - "--retry-interval"
            - {{ .Values.contractGate.retryInterval | quote }}
          env:
            {{- include "pactGate.brokerEnv" . | nindent 12 }}
          resources:
            requests:
              cpu: 50m
              memory: 128Mi
            limits:
              memory: 256Mi
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
      # Runs as the image's own user. Overriding it with runAsUser breaks the
      # CLI: it resolves its bundled gems relative to HOME, and a user that
      # does not own /pact cannot read them.
      initContainers:
        {{- include "pactGate.waitForBroker" . | nindent 8 }}
{{- end -}}
{{- end -}}

{{/*
Records the deployment, post-install/post-upgrade — only after the release has
actually succeeded.

Skipping this is the quiet way to break everything else: `can-i-deploy` decides
whether you are safe by looking at what is *currently deployed*. With no
deployment records the broker's picture of an environment is empty, and its
answers are meaningless.
*/}}
{{- define "pactGate.recordDeploymentJob" -}}
{{- if .Values.recordDeployment.enabled -}}
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ printf "%s-record-deployment" (include "pactGate.fullname" .) | trunc 63 | trimSuffix "-" }}
  labels:
    {{- include "pactGate.labels" . | nindent 4 }}
    app.kubernetes.io/component: record-deployment
  annotations:
    helm.sh/hook: post-install,post-upgrade
    helm.sh/hook-weight: "5"
    helm.sh/hook-delete-policy: before-hook-creation
spec:
  backoffLimit: 2
  activeDeadlineSeconds: {{ .Values.recordDeployment.activeDeadlineSeconds }}
  template:
    metadata:
      labels:
        {{- include "pactGate.selectorLabels" . | nindent 8 }}
        app.kubernetes.io/component: record-deployment
    spec:
      restartPolicy: Never
      containers:
        - name: record-deployment
          image: {{ .Values.pactBroker.cliImage | quote }}
          args:
            - "broker"
            - "record-deployment"
            - "--pacticipant"
            - {{ include "pactGate.pacticipant" . | quote }}
            - "--version"
            - {{ .Values.appVersion | quote }}
            - "--environment"
            - {{ .Values.environment | quote }}
          env:
            {{- include "pactGate.brokerEnv" . | nindent 12 }}
          resources:
            requests:
              cpu: 50m
              memory: 128Mi
            limits:
              memory: 256Mi
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
      # Runs as the image's own user. Overriding it with runAsUser breaks the
      # CLI: it resolves its bundled gems relative to HOME, and a user that
      # does not own /pact cannot read them.
      initContainers:
        {{- include "pactGate.waitForBroker" . | nindent 8 }}
{{- end -}}
{{- end -}}
