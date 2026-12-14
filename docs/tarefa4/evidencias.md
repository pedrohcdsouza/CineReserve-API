# Tarefa 4 – Preparando para a produção · Evidências

**Aluno:** Pedro Souza (trabalho individual) · **Repositório:** https://github.com/pedrohcdsouza/CineReserve-API  
**Commit avaliado:** `856a159` · **Data:** 14/12/2026

## 1. Containers em execução

{{img/ps.txt}}

Somente o `frontend` (Nginx) publica portas no host: **8443 (HTTPS)** e 8080 (só redireciona para HTTPS).
`backend` (Gunicorn), `db`, `redis` e `celery` ficam nas redes internas do compose.

## 2. Aplicação funcionando via HTTPS

Navegador (Chromium/Playwright) em `https://frontend/` → **TLS 1.3**, status 200, badge "API online" e sessões lidas do PostgreSQL:

![Aplicação via HTTPS](img/app-https-local.png)

{{img/https.txt}}

Mesma imagem em produção (Azure App Service), com certificado **emitido por CA**:

{{img/azure.txt}}

## 3. Nginx em funcionamento (proxy reverso + TLS)

{{img/nginx.txt}}

## 4. Gunicorn em execução (servidor de produção do backend)

{{img/gunicorn.txt}}

## 5. Execução do pipeline de CI

GitHub Actions a cada push na `main`: `test` (pytest) → `e2e` (**build das imagens** + stack completa + Playwright **sob HTTPS**).
Em tags `vX.Y.Z` roda também `publish` (Docker Hub) e `deploy` (Azure).

![CI no GitHub Actions](img/ci-github-actions.jpg)

{{img/ci.txt}}

## 6. Responsabilidades

O trabalho foi feito **individualmente** por Pedro Souza, que acumulou as duas frentes da divisão sugerida:

| Frente | O que foi feito |
|--------|-----------------|
| **Frontend / borda** | Dockerfile do frontend (`nginx:alpine`); Nginx como proxy reverso (`/api`, `/admin`, `/static` → backend); HTTPS com certificado OpenSSL (`frontend/certs/generate-cert.sh`), TLS 1.2/1.3, HSTS e redirect HTTP→HTTPS (`ssl.conf.template`); arquivos estáticos servidos pelo Nginx (SPA) e pelo WhiteNoise (admin/Swagger) |
| **Backend** | Dockerfile multi-stage não-root; Gunicorn (3 workers) no lugar do `runserver`; ajustes para rodar atrás de proxy (`SECURE_PROXY_SSL_HEADER`, `X-Forwarded-Proto`, `ALLOWED_HOSTS`/`CSRF_TRUSTED_ORIGINS` via env, cookies seguros); `/api/health/`; testes ponta a ponta Playwright sob HTTPS no CI |

Justificativa: sem dupla, o trabalho foi organizado por camada (borda × aplicação), seguindo a divisão sugerida no enunciado.
