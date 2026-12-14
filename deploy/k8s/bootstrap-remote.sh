#!/usr/bin/env bash
# Rode no Azure Cloud Shell depois de provision-cluster.sh. Os segredos são lidos/gerados aqui e
# passados direto ao nó server pelo canal do Azure (run-command): não aparecem na tela nem no Git.
set -euo pipefail
RG="${RG:-rg-cinereserve-k8s}"
APP_RG="${APP_RG:-rg-cinereserve}"; APP="${APP:-cinereserve-15443}"; PG="${PG:-pg-cinereserve-15443}"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/pedrohcdsouza/CineReserve-API/main}"

setting() { az webapp config appsettings list -g "$APP_RG" -n "$APP" --query "[?name=='$1'].value | [0]" -o tsv; }
DB_USER="$(setting DB_USER)"; DB_PASSWORD="$(setting DB_PASSWORD)"
SECRET_KEY="$(openssl rand -base64 48 | tr -d '\n/+=')"; ADMIN_PASSWORD="Ad$(openssl rand -hex 8)#9"

echo ">> banco cinereserve_k8s no PostgreSQL $PG"
az postgres flexible-server db create --resource-group "$APP_RG" --server-name "$PG" \
  --database-name cinereserve_k8s -o none 2>/dev/null || echo "   (já existe)"

echo ">> bootstrap no nó server"
az vm run-command invoke -g "$RG" -n k8s-server --command-id RunShellScript \
  --scripts "curl -sfL $REPO_RAW/deploy/k8s/bootstrap.sh -o /tmp/bootstrap.sh && \
DB_USER='$DB_USER' DB_PASSWORD='$DB_PASSWORD' SECRET_KEY='$SECRET_KEY' ADMIN_PASSWORD='$ADMIN_PASSWORD' \
REPO_RAW='$REPO_RAW' bash /tmp/bootstrap.sh; rm -f /tmp/bootstrap.sh" \
  --query "value[0].message" -o tsv
