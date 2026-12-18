#!/usr/bin/env bash
# Provisiona a infraestrutura no Azure (rode no Azure Cloud Shell - Bash, ou com az CLI logado).
#   1. Resource Group
#   2. App Service Plan Linux B1 (o F1 gratuito não sustenta os 3 containers: worker fica 503)
#   3. Azure Database for PostgreSQL - Flexible Server (B1ms) + banco
#   4. Web App for Containers: nginx (proxy) principal + backend/redis sidecars (deploy-sidecars.sh)
#   5. Configurações de aplicativo (variáveis sensíveis)
#   6. Identidade gerenciada + credencial federada (OIDC) para o GitHub Actions fazer o deploy
#      sem nenhuma senha guardada no GitHub
#
# Custo: B1 é o menor plano pago (~US$ 13/mês, cobrado por hora). O PostgreSQL B1ms (32 GB)
# entra nos serviços gratuitos de 12 meses do Azure for Students.
#
# Uso:
#   export DB_PASSWORD='SenhaForte#2026' ADMIN_PASSWORD='OutraSenha#2026'
#   bash deploy/azure/provision.sh
set -euo pipefail

PREFIX="${PREFIX:-cinereserve}"
SUFFIX="${SUFFIX:-$RANDOM}"                 # nomes de App Service/Postgres são globais
LOCATION="${LOCATION:-centralus}"     # regiões dos EUA são as mais baratas
RG="${RG:-rg-$PREFIX}"
PLAN="${PLAN:-plan-$PREFIX}"
APP="${APP:-$PREFIX-$SUFFIX}"
PG="${PG:-pg-$PREFIX-$SUFFIX}"
PLAN_SKU="${PLAN_SKU:-B1}"
# Cota de App Service zerada nas regiões dos EUA no Azure for Students; mexicocentral tem.
PLAN_LOCATION="${PLAN_LOCATION:-mexicocentral}"
IDENTITY="${IDENTITY:-id-$PREFIX-github}"
GITHUB_REPO="${GITHUB_REPO:-pedrohcdsouza/CineReserve-API}"
GITHUB_ENV="${GITHUB_ENV:-production}"
DB_NAME="${DB_NAME:-cinereserve}"
DB_USER="${DB_USER:-cineadmin}"
DOCKERHUB_USER="${DOCKERHUB_USER:-pedrohcdsouza}"
TAG="${TAG:-v1.0.0}"
: "${DB_PASSWORD:?exporte DB_PASSWORD}"
: "${ADMIN_PASSWORD:?exporte ADMIN_PASSWORD}"
SECRET_KEY="${SECRET_KEY:-$(openssl rand -base64 48 | tr -d '\n/+=')}"

echo ">> Resource group $RG ($LOCATION)"
az group show -n "$RG" -o none 2>/dev/null || az group create -n "$RG" -l "$LOCATION" -o none

echo ">> PostgreSQL Flexible Server $PG (pode levar ~5 min)"
if ! az postgres flexible-server show -g "$RG" -n "$PG" -o none 2>/dev/null; then
  az postgres flexible-server create \
    -g "$RG" -n "$PG" -l "$LOCATION" \
    --tier Burstable --sku-name Standard_B1ms --storage-size 32 --version 16 \
    --admin-user "$DB_USER" --admin-password "$DB_PASSWORD" \
    --public-access 0.0.0.0 --yes -o none   # 0.0.0.0 = só serviços do Azure
fi
az postgres flexible-server db create --resource-group "$RG" --server-name "$PG" \
  --database-name "$DB_NAME" -o none 2>/dev/null \
  || az postgres flexible-server db create --resource-group "$RG" --server-name "$PG" --name "$DB_NAME" -o none 2>/dev/null \
  || echo "   (banco $DB_NAME já existe)"

echo ">> App Service Plan $PLAN (Linux $PLAN_SKU, $PLAN_LOCATION)"
az appservice plan show -g "$RG" -n "$PLAN" -o none 2>/dev/null \
  || az appservice plan create -g "$RG" -n "$PLAN" -l "$PLAN_LOCATION" --is-linux --sku "$PLAN_SKU" -o none

echo ">> Web App $APP (container principal + sidecars)"
az webapp show -g "$RG" -n "$APP" -o none 2>/dev/null \
  || az webapp create -g "$RG" -p "$PLAN" -n "$APP" --deployment-container-image-name nginx:alpine -o none

echo ">> Configurações de aplicativo (segredos)"
az webapp config appsettings set -g "$RG" -n "$APP" -o none --settings \
  WEBSITES_PORT=80 \
  DB_HOST="$PG.postgres.database.azure.com" DB_PORT=5432 DB_NAME="$DB_NAME" \
  DB_USER="$DB_USER" DB_PASSWORD="$DB_PASSWORD" DB_SSLMODE=require \
  SECRET_KEY="$SECRET_KEY" DEBUG=False \
  ALLOWED_HOSTS="$APP.azurewebsites.net,localhost,127.0.0.1,backend" \
  CSRF_TRUSTED_ORIGINS="https://$APP.azurewebsites.net" \
  BACKEND_HOST=localhost:8000 RUN_MIGRATIONS=true GUNICORN_WORKERS=2 \
  CELERY_BROKER_URL=redis://localhost:6379/1 CELERY_RESULT_BACKEND=redis://localhost:6379/1 \
  SEED_DATABASE=true ADMIN_PASSWORD="$ADMIN_PASSWORD"

az webapp log config -g "$RG" -n "$APP" --docker-container-logging filesystem -o none
az webapp update -g "$RG" -n "$APP" --https-only true -o none

echo ">> Containers (sidecars) com a tag $TAG"
bash "$(dirname "$0")/deploy-sidecars.sh" "$RG" "$APP" "$TAG" "$DOCKERHUB_USER"

echo ">> Identidade gerenciada $IDENTITY para o GitHub Actions (OIDC)"
az identity show -g "$RG" -n "$IDENTITY" -o none 2>/dev/null || az identity create -g "$RG" -n "$IDENTITY" -l "$LOCATION" -o none
CLIENT_ID="$(az identity show -g "$RG" -n "$IDENTITY" --query clientId -o tsv)"
PRINCIPAL_ID="$(az identity show -g "$RG" -n "$IDENTITY" --query principalId -o tsv)"
az identity federated-credential create -g "$RG" --identity-name "$IDENTITY" -n github-$GITHUB_ENV \
  --issuer https://token.actions.githubusercontent.com \
  --subject "repo:$GITHUB_REPO:environment:$GITHUB_ENV" \
  --audiences api://AzureADTokenExchange -o none
az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
  --role Contributor --scope "$(az group show -n "$RG" --query id -o tsv)" -o none

echo
echo "Pronto!"
echo "  URL:            https://$APP.azurewebsites.net"
echo "  Resource group: $RG"
echo "  Web App:        $APP   <- use no pipeline de Release"
echo "  Postgres:       $PG.postgres.database.azure.com"
echo
echo "Secrets/variáveis para o GitHub (repo → Settings → Secrets and variables → Actions):"
echo "  AZURE_CLIENT_ID=$CLIENT_ID"
echo "  AZURE_TENANT_ID=$(az account show --query tenantId -o tsv)"
echo "  AZURE_SUBSCRIPTION_ID=$(az account show --query id -o tsv)"
echo "  AZURE_RESOURCE_GROUP=$RG"
echo "  AZURE_WEBAPP_NAME=$APP"
