#!/usr/bin/env bash
# Provisiona a infraestrutura no Azure (rode no Azure Cloud Shell - Bash, ou com az CLI logado).
#   1. Resource Group
#   2. App Service Plan Linux (B1)
#   3. Azure Database for PostgreSQL - Flexible Server (B1ms) + banco
#   4. Web App for Containers (multi-container / Docker Compose)
#   5. Configurações de aplicativo (variáveis sensíveis)
#
# Uso:
#   export DB_PASSWORD='SenhaForte#2026' ADMIN_PASSWORD='OutraSenha#2026'
#   bash deploy/azure/provision.sh
set -euo pipefail

PREFIX="${PREFIX:-cinereserve}"
SUFFIX="${SUFFIX:-$RANDOM}"                 # nomes de App Service/Postgres são globais
LOCATION="${LOCATION:-brazilsouth}"
RG="${RG:-rg-$PREFIX}"
PLAN="${PLAN:-plan-$PREFIX}"
APP="${APP:-$PREFIX-$SUFFIX}"
PG="${PG:-pg-$PREFIX-$SUFFIX}"
DB_NAME="${DB_NAME:-cinereserve}"
DB_USER="${DB_USER:-cineadmin}"
DOCKERHUB_USER="${DOCKERHUB_USER:-pedrohcdsouza}"
TAG="${TAG:-v1.0.0}"
: "${DB_PASSWORD:?exporte DB_PASSWORD}"
: "${ADMIN_PASSWORD:?exporte ADMIN_PASSWORD}"
SECRET_KEY="${SECRET_KEY:-$(openssl rand -base64 48 | tr -d '\n/+=')}"

echo ">> Resource group $RG ($LOCATION)"
az group create -n "$RG" -l "$LOCATION" -o none

echo ">> PostgreSQL Flexible Server $PG (pode levar ~5 min)"
az postgres flexible-server create \
  -g "$RG" -n "$PG" -l "$LOCATION" \
  --tier Burstable --sku-name Standard_B1ms --storage-size 32 --version 16 \
  --admin-user "$DB_USER" --admin-password "$DB_PASSWORD" \
  --public-access 0.0.0.0 --yes -o none     # 0.0.0.0 = só serviços do Azure
az postgres flexible-server db create -g "$RG" -s "$PG" -d "$DB_NAME" -o none

echo ">> App Service Plan $PLAN (Linux B1)"
az appservice plan create -g "$RG" -n "$PLAN" --is-linux --sku B1 -o none

echo ">> Web App $APP (multi-container)"
bash "$(dirname "$0")/render-compose.sh" "$TAG" "$DOCKERHUB_USER" /tmp/compose.generated.yml > /dev/null
az webapp create -g "$RG" -p "$PLAN" -n "$APP" \
  --multicontainer-config-type compose \
  --multicontainer-config-file /tmp/compose.generated.yml -o none

echo ">> Configurações de aplicativo (segredos)"
az webapp config appsettings set -g "$RG" -n "$APP" -o none --settings \
  WEBSITES_PORT=80 \
  DB_HOST="$PG.postgres.database.azure.com" DB_PORT=5432 DB_NAME="$DB_NAME" \
  DB_USER="$DB_USER" DB_PASSWORD="$DB_PASSWORD" DB_SSLMODE=require \
  SECRET_KEY="$SECRET_KEY" DEBUG=False \
  ALLOWED_HOSTS="$APP.azurewebsites.net,localhost,127.0.0.1,backend" \
  CSRF_TRUSTED_ORIGINS="https://$APP.azurewebsites.net" \
  CELERY_BROKER_URL=redis://redis:6379/1 CELERY_RESULT_BACKEND=redis://redis:6379/1 \
  SEED_DATABASE=true ADMIN_PASSWORD="$ADMIN_PASSWORD"

az webapp log config -g "$RG" -n "$APP" --docker-container-logging filesystem -o none
az webapp update -g "$RG" -n "$APP" --https-only true -o none

echo
echo "Pronto!"
echo "  URL:            https://$APP.azurewebsites.net"
echo "  Resource group: $RG"
echo "  Web App:        $APP   <- use no pipeline de Release"
echo "  Postgres:       $PG.postgres.database.azure.com"
