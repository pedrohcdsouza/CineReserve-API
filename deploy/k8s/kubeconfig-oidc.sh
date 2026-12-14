#!/usr/bin/env bash
# Usado no GitHub Actions: monta um kubeconfig com um token OIDC de curta duração emitido pelo
# próprio GitHub para este job (permissions: id-token: write). Nenhum segredo fica no repositório:
# o cluster valida a assinatura do token e o RBAC (k8s/rbac.yaml) autoriza só o namespace cinereserve.
# Variáveis: K8S_SERVER (https://IP:6443), K8S_CA_B64 (CA pública do cluster), OIDC_AUDIENCE
set -euo pipefail
: "${K8S_SERVER:?}" "${K8S_CA_B64:?}" "${ACTIONS_ID_TOKEN_REQUEST_URL:?precisa de permissions: id-token: write}"
AUD="${OIDC_AUDIENCE:-cinereserve-k8s}"

TOKEN="$(curl -sSf -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
  "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=$AUD" | jq -r .value)"
echo "::add-mask::$TOKEN"

export KUBECONFIG="$RUNNER_TEMP/kubeconfig"
echo "$K8S_CA_B64" | base64 -d > "$RUNNER_TEMP/k8s-ca.crt"
kubectl config set-cluster k3s --server="$K8S_SERVER" --certificate-authority="$RUNNER_TEMP/k8s-ca.crt" --embed-certs >/dev/null
kubectl config set-credentials github-oidc --token="$TOKEN" >/dev/null
kubectl config set-context ci --cluster=k3s --user=github-oidc --namespace=cinereserve >/dev/null
kubectl config use-context ci >/dev/null
echo "KUBECONFIG=$KUBECONFIG" >> "$GITHUB_ENV"
kubectl auth whoami 2>/dev/null || true
