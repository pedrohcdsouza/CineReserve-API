#!/usr/bin/env bash
# Gera um certificado autoassinado (OpenSSL) para o HTTPS local do Nginx.
# A chave privada (.key) NÃO é versionada (ver .gitignore); cada máquina/CI gera a sua.
# Uso: bash docker/nginx/certs/generate-cert.sh   (validade: 365 dias)
set -euo pipefail
cd "$(dirname "$0")"

if [ -f cinereserve.crt ] && [ -f cinereserve.key ] && [ "${1:-}" != "--force" ]; then
  echo "Certificado já existe (use --force para recriar):"
else
  openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
    -keyout cinereserve.key -out cinereserve.crt \
    -subj "/C=BR/ST=RN/L=Natal/O=CineReserve/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,DNS:nginx,IP:127.0.0.1" \
    -addext "keyUsage=digitalSignature,keyEncipherment" \
    -addext "extendedKeyUsage=serverAuth"
  chmod 644 cinereserve.crt cinereserve.key   # o Nginx do container precisa ler
fi
openssl x509 -in cinereserve.crt -noout -subject -ext subjectAltName -enddate
