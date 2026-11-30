#!/usr/bin/env bash
# Gera o compose final do App Service com a tag da imagem escolhida no Release.
# Uso: render-compose.sh <tag> <dockerhub_user> <saida>
#   ex.: render-compose.sh v1.0.0 pedrohcdsouza ./compose.generated.yml
set -euo pipefail

TAG="${1:?informe a tag (ex.: v1.0.0)}"
DOCKERHUB_USER="${2:?informe o usuário do Docker Hub}"
OUT="${3:-compose.generated.yml}"
SRC="$(dirname "$0")/docker-compose.azure.yml"

if [[ ! "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Tag '$TAG' não é semântica (vX.Y.Z). Abortando." >&2
  exit 1
fi

sed -e "s|__TAG__|${TAG}|g" -e "s|__DOCKERHUB_USER__|${DOCKERHUB_USER}|g" "$SRC" > "$OUT"
echo "Compose gerado em $OUT:"
cat "$OUT"
