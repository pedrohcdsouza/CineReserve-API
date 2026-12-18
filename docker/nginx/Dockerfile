# Nginx: proxy reverso da API (não há site/frontend; a aplicação é só a API).
# Usado no docker compose (HTTPS local), no Azure App Service (container principal) e no Pod do backend no K8s.
FROM nginx:1.27-alpine

# Host:porta do Gunicorn atrás do proxy (sobrescrito em tempo de execução)
#   docker compose: backend:8000 | App Service (sidecars) e Pod do K8s: localhost:8000
ENV BACKEND_HOST=backend:8000
# Porta pública do HTTPS usada no redirect HTTP->HTTPS (só no ambiente local; ver ssl.conf.template)
ENV HTTPS_PUBLIC_PORT=443

# A imagem oficial renderiza /etc/nginx/templates/*.template em /etc/nginx/conf.d/
RUN rm -f /etc/nginx/conf.d/default.conf
COPY default.conf.template /etc/nginx/templates/default.conf.template
COPY snippets/ /etc/nginx/snippets/

EXPOSE 80 443

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1/healthz || exit 1
