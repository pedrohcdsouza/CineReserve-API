#!/usr/bin/env bash
# CD de um componente: aplica os manifestos versionados em k8s/<componente>/ com a imagem
# produzida no CI e espera o rollout. Uso: deploy-component.sh <backend|frontend> <imagem:tag>
set -euo pipefail
COMP="${1:?componente}"; IMAGE="${2:?imagem:tag}"
DIR="$(cd "$(dirname "$0")/../../k8s/$COMP" && pwd)"
OUT="$(mktemp -d)"

for f in "$DIR"/*.yaml; do
  sed -e "s|__IMAGE__|$IMAGE|g" \
      -e "s|__PUBLIC_HOSTS__|${PUBLIC_HOSTS:-}|g" \
      -e "s|__CSRF_ORIGINS__|${CSRF_ORIGINS:-}|g" "$f" > "$OUT/$(basename "$f")"
done

echo ">> kubectl apply ($COMP -> $IMAGE)"
kubectl apply -f "$OUT"
kubectl -n cinereserve rollout status "deployment/$COMP" --timeout=600s
kubectl -n cinereserve get deploy,svc -l "app.kubernetes.io/name=$COMP" -o wide
kubectl -n cinereserve get pods -o wide
