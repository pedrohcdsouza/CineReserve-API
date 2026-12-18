#!/usr/bin/env bash
# Implanta os 3 containers no Azure App Service como "sidecars" (substituto do modo Docker Compose,
# que a Microsoft está aposentando e que não subiu nesta assinatura).
#
#   nginx (proxy, principal, porta 80)  ── proxy ──► backend (gunicorn, localhost:8000)
#                                                             └──► redis (localhost:6379)
#
# Todos compartilham a mesma rede (localhost); só o nginx recebe tráfego público.
# A aplicação é só a API: a raiz / abre a documentação (/api/doc/).
# Os segredos continuam nas "Configurações de aplicativo" e são referenciados pelo nome
# (o valor nunca aparece aqui nem no GitHub).
#
# Uso: deploy-sidecars.sh <resource_group> <web_app> <tag vX.Y.Z> <dockerhub_user>
set -euo pipefail

RG="${1:?resource group}"
APP="${2:?nome do web app}"
TAG="${3:?tag (ex.: v1.0.0)}"
DOCKERHUB_USER="${4:?usuário do Docker Hub}"
API="2024-04-01"

if [[ ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Tag '$TAG' não é semântica (vX.Y.Z). Abortando." >&2
  exit 1
fi

SITE_ID="$(az webapp show -g "$RG" -n "$APP" --query id -o tsv)"

# Variáveis do container -> referência a uma Configuração de aplicativo de mesmo nome
env_refs() {
  local out="" n
  for n in "$@"; do out+="{\"name\":\"$n\",\"value\":\"$n\"},"; done
  echo "[${out%,}]"
}

put_container() { # nome imagem porta is_main env_json
  echo ">> container $1 -> $2"
  az rest --method put -o none \
    --url "https://management.azure.com${SITE_ID}/sitecontainers/$1?api-version=$API" \
    --body "{\"properties\":{\"image\":\"$2\",\"targetPort\":\"$3\",\"isMain\":$4,\"authType\":\"Anonymous\",\"environmentVariables\":$5}}"
}

# O container principal se chamava "frontend" (quando havia site); remove se ainda existir,
# senão o App Service fica com dois containers principais.
if az rest --method get -o none \
     --url "https://management.azure.com${SITE_ID}/sitecontainers/frontend?api-version=$API" 2>/dev/null; then
  echo ">> removendo o container antigo frontend"
  az rest --method delete -o none \
    --url "https://management.azure.com${SITE_ID}/sitecontainers/frontend?api-version=$API"
fi

put_container nginx "docker.io/$DOCKERHUB_USER/cinereserve-nginx:$TAG" 80 true \
  "$(env_refs BACKEND_HOST)"

put_container backend "docker.io/$DOCKERHUB_USER/cinereserve-api:$TAG" 8000 false \
  "$(env_refs DB_HOST DB_PORT DB_NAME DB_USER DB_PASSWORD DB_SSLMODE SECRET_KEY DEBUG \
      ALLOWED_HOSTS CSRF_TRUSTED_ORIGINS CELERY_BROKER_URL CELERY_RESULT_BACKEND \
      RUN_MIGRATIONS SEED_DATABASE ADMIN_PASSWORD GUNICORN_WORKERS)"

put_container redis "docker.io/library/redis:7-alpine" 6379 false "[]"

echo ">> ativando o modo sidecar e reiniciando"
az webapp config set -g "$RG" -n "$APP" --linux-fx-version "SITECONTAINERS" -o none
az webapp restart -g "$RG" -n "$APP"
echo "Implantado $TAG em https://$APP.azurewebsites.net"
