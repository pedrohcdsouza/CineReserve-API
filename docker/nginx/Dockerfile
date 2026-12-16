# Nginx do backend (Kubernetes): roda no mesmo Pod do Gunicorn.
# Serve os arquivos do site (frontend/public) e repassa /api, /admin e /static para o Gunicorn.
# A configuração vem do ConfigMap k8s/backend/nginx-configmap.yaml. Build a partir da raiz do repo.
FROM nginx:1.27-alpine

RUN rm -f /etc/nginx/conf.d/default.conf
COPY frontend/public/ /usr/share/nginx/html/

# Versão da imagem (tag do pipeline) publicada em /version.txt para conferir o deploy
ARG APP_VERSION=dev
RUN echo "$APP_VERSION" > /usr/share/nginx/html/version.txt

EXPOSE 8080
