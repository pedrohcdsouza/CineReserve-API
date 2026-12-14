#!/usr/bin/env bash
# Executado NO nó server (como root, via "az vm run-command"; ver bootstrap-remote.sh).
# Cria o que só o administrador do cluster deve criar: namespace, RBAC dos pipelines e o Secret do backend.
# Variáveis esperadas: DB_USER, DB_PASSWORD, SECRET_KEY, ADMIN_PASSWORD, REPO_RAW (URL raw do repo)
set -euo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

echo ">> aguardando os 2 nós ficarem Ready"
for i in $(seq 1 60); do
  [ "$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready')" -ge 2 ] && break
  sleep 10
done
kubectl get nodes -o wide

kubectl apply -f "$REPO_RAW/k8s/namespace.yaml"
kubectl apply -f "$REPO_RAW/k8s/rbac.yaml"

kubectl -n cinereserve create secret generic backend-secrets \
  --from-literal=DB_USER="$DB_USER" --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=SECRET_KEY="$SECRET_KEY" --from-literal=ADMIN_PASSWORD="$ADMIN_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n cinereserve get secret backend-secrets

# CA do cluster (certificado público) -> variável K8S_CA_B64 do GitHub
echo "K8S_CA_B64=$(base64 -w0 /var/lib/rancher/k3s/server/tls/server-ca.crt)"
