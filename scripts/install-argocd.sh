#!/usr/bin/env bash

set -euo pipefail

CHART_VERSION="10.20.9"
NAMESPACE="argocd"
RELEASE_NAME="argocd"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VALUES_FILE="${SCRIPT_DIR}/../platform/argocd/values.yaml"

CONTEXT="${1:?Usage: $0 <kubernetes-context>}"

for command in helm kubectl; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "Error: $command is required."
        exit 1
    fi
done

if [[ ! -f "$VALUES_FILE" ]]; then
    echo "Error: Helm values file not found."
    exit 1
fi

echo "Checking Kubernetes connectivity..."

kubectl --context "$CONTEXT" get nodes

echo "Installing Argo CD..."

helm upgrade --install "$RELEASE_NAME" argo-cd \
    --repo https://argoproj.github.io/argo-helm \
    --version "$CHART_VERSION" \
    --namespace "$NAMESPACE" \
    --create-namespace \
    --kube-context "$CONTEXT" \
    --values "$VALUES_FILE" \
    --wait \
    --timeout 10m

echo "Verifying Argo CD deployment..."

kubectl --context "$CONTEXT" \
    --namespace "$NAMESPACE" \
    rollout status deployment/argocd-server \
    --timeout=300s

SERVICE_TYPE="$(kubectl --context "$CONTEXT" \
    --namespace "$NAMESPACE" \
    get service argocd-server \
    -o jsonpath='{.spec.type}')"

if [[ "$SERVICE_TYPE" != "ClusterIP" ]]; then
    echo "Error: Argo CD server must use ClusterIP."
    exit 1
fi

echo "Argo CD installed successfully."
echo "Server service type: $SERVICE_TYPE"