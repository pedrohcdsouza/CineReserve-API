FROM nginx:1.27-alpine

# Host:port of the Django API behind the proxy (overridable at runtime)
ENV BACKEND_HOST=backend:8000
# Porta pública do HTTPS usada no redirect HTTP->HTTPS (só no ambiente local; ver ssl.conf.template)
ENV HTTPS_PUBLIC_PORT=443

# Nginx official image renders /etc/nginx/templates/*.template into /etc/nginx/conf.d/
RUN rm -f /etc/nginx/conf.d/default.conf
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY nginx/snippets/ /etc/nginx/snippets/
COPY public/ /usr/share/nginx/html/

# Versão da imagem (tag do pipeline) publicada em /version.txt para conferir o deploy
ARG APP_VERSION=dev
RUN echo "$APP_VERSION" > /usr/share/nginx/html/version.txt

EXPOSE 80 443

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1/healthz || exit 1
