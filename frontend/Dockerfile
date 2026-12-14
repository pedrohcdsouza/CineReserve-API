FROM nginx:1.27-alpine

# Host:port of the Django API behind the proxy (overridable at runtime)
ENV BACKEND_HOST=backend:8000

# Nginx official image renders /etc/nginx/templates/*.template into /etc/nginx/conf.d/
RUN rm -f /etc/nginx/conf.d/default.conf
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY public/ /usr/share/nginx/html/

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1/healthz || exit 1
