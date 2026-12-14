#!/usr/bin/env bash
# Valida a implantação: espera o App Service responder /api/health/ com status "ok".
# Uso: smoke-test.sh https://<app>.azurewebsites.net [tentativas]
set -euo pipefail

URL="${1:?informe a URL pública}"
ATTEMPTS="${2:-30}"

for i in $(seq 1 "$ATTEMPTS"); do
  body="$(curl -fsS --max-time 15 "$URL/api/health/" || true)"
  if echo "$body" | grep -q '"status":"ok"'; then
    echo "OK ($i): $body"
    curl -fsS --max-time 15 "$URL/" | grep -q "CineReserve" && echo "Frontend OK"
    exit 0
  fi
  echo "Tentativa $i/$ATTEMPTS: ainda não saudável (${body:-sem resposta}). Aguardando 20s..."
  sleep 20
done

echo "A aplicação não ficou saudável em $URL" >&2
exit 1
