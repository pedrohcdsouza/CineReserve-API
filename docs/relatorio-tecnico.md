# Relatório Técnico – CineReserve no Azure App Service

**Aluno(s):** Pedro Souza · **Repositório:** https://github.com/pedrohcdsouza/CineReserve-API
**URL pública:** https://<app>.azurewebsites.net

## 1. Arquitetura

Sistema de reserva de ingressos de cinema com três serviços em containers e banco gerenciado:

```
                 Internet (HTTPS)
                        │
         ┌──────────────▼───────────────────────────── Azure App Service (Linux, multi-container)
         │  frontend  (nginx:alpine)  :80  ◄── único container exposto
         │   ├─ "/"            → HTML/CSS/JS estático
         │   └─ "/api/*"       → proxy reverso ─┐
         │                                      ▼
         │  backend   (Django + gunicorn) :8000 ──► redis (redis:7-alpine) :6379  (locks de assentos)
         └──────────────────────────────┬───────────────────────────────────────
                                        │ TLS (sslmode=require)
                                        ▼
                     Azure Database for PostgreSQL – Flexible Server
```

- **Frontend/Proxy**: Nginx serve a SPA e encaminha `/api`, `/admin` e `/static` ao backend.
- **Backend**: API REST Django REST Framework (JWT). Endpoints principais: `GET /api/showtime/`,
  `GET /api/showtime/:id/seats/`, `POST /api/showtime/:id/seats/:seat/reserve/`,
  `POST /api/order/checkout/`, `GET /api/order/my-tickets/`, `DELETE /api/order/:id/`, `GET /api/health/`.
- **Dados**: PostgreSQL (volume nomeado `db_data` localmente; serviço gerenciado no Azure) e Redis.

## 2. Estratégia de rede e isolamento

- **Ponto único de entrada**: apenas o Nginx publica porta (80). Backend, Redis e banco não são
  acessíveis diretamente da internet.
- **Local (docker compose)**: duas redes — `edge` (frontend ↔ backend) e `internal` (`internal: true`,
  backend ↔ db/redis/celery, sem saída externa). O banco não publica porta no host.
- **Azure**: os containers compartilham a rede privada do App Service; o PostgreSQL aceita apenas
  conexões de serviços do Azure, com TLS obrigatório. HTTPS forçado (`https-only`).
- **Segredos**: `.env` (fora do Git; só `.env.example` é versionado) localmente; no Azure, as
  "Configurações de aplicativo" do App Service. Os containers rodam como usuário não-root.
- **Saúde**: `HEALTHCHECK` nas imagens, `/api/health/` verifica banco + Redis, e o teste Playwright
  valida o caminho completo navegador → Nginx → API → banco.

## 3. Pipeline de Release (passo a passo)

1. `git tag vX.Y.Z` → GitHub Actions executa testes, E2E e publica as imagens no Docker Hub
   **somente com a tag semântica** (sem `latest`).
2. Azure DevOps: Service Connections *Docker Registry* (Docker Hub), *Azure Resource Manager* e *GitHub*.
3. Release pipeline com artefatos Docker Hub (`cinereserve-frontend`, gatilho de CD) e GitHub (compose/scripts).
4. Estágio **Produção**: (a) `render-compose.sh` grava a tag no compose; (b) task *Azure Web App for
   Containers* aplica o compose no App Service; (c) `smoke-test.sh` aguarda `/api/health/` = `ok`.
5. Validação na URL pública e no Fluxo de log (frontend, backend e redis iniciados).

## 4. Dificuldades e soluções

| Dificuldade | Solução |
|-------------|---------|
| _ex.: API retornava 400 atrás do proxy_ | _`ALLOWED_HOSTS` e `SECURE_PROXY_SSL_HEADER` configurados via variáveis_ |
| _ex.: conexão com Postgres do Azure recusada_ | _`DB_SSLMODE=require` + regra de firewall "Allow Azure services"_ |
| _ex.: release presa em "queued"_ | _solicitado free grant de paralelismo / agente self-hosted_ |
| _ex.: `runserver` não é próprio para produção_ | _troca por gunicorn + whitenoise e imagem multi-stage não-root_ |
| _(preencha com o que aconteceu com você)_ | |
