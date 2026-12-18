#!/usr/bin/env bash
# Valida a implantação: espera o App Service responder /api/health/ com status "ok".
# Uso: smoke-test.sh https://<app>.azurewebsites.net [tentativas] [versão esperada, ex.: v1.0.1]
# Com a versão, só aceita quando o /api/health/ responder essa versão: o restart do App Service
# é assíncrono e, sem isso, o teste pode passar na instância antiga.
set -euo pipefail

URL="${1:?informe a URL pública}"
ATTEMPTS="${2:-30}"
EXPECTED="${3:-}"

for i in $(seq 1 "$ATTEMPTS"); do
  body="$(curl -fsS --max-time 15 "$URL/api/health/" || true)"
  if echo "$body" | grep -q '"status":"ok"' \
     && { [ -z "$EXPECTED" ] || echo "$body" | grep -q "\"version\":\"$EXPECTED\""; }; then
    echo "OK ($i): $body"
    curl -fsSL --max-time 15 "$URL/" | grep -qi "swagger" && echo "Documentação (/ -> /api/doc/) OK"
    exit 0
  fi
  echo "Tentativa $i/$ATTEMPTS: ainda não saudável (${body:-sem resposta}). Aguardando 20s..."
  sleep 20
done

echo "A aplicação não ficou saudável em $URL" >&2
exit 1
