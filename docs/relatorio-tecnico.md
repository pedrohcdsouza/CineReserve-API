# Relatório Técnico – CineReserve no Azure App Service

**Aluno(s):** Pedro Souza · **Repositório:** https://github.com/pedrohcdsouza/CineReserve-API  
**URL pública:** https://cinereserve-15443.azurewebsites.net

## 1. Arquitetura

API de reserva de ingressos de cinema (sem frontend: a raiz `/` abre a documentação Swagger em `/api/doc/`) com três serviços em containers e banco gerenciado:

```
                 Internet (HTTPS)
                        │
         ┌──────────────▼───────────────────────────── Azure App Service (Linux B1, sidecars)
         │  nginx     (nginx:alpine)  :80  ◄── único container exposto
         │   └─ proxy reverso de tudo  ─────────┐   ("/" → /api/doc/, Swagger)
         │                                      ▼
         │  backend   (Django + gunicorn) :8000 ──► redis (redis:7-alpine) :6379  (locks de assentos)
         └──────────────────────────────┬───────────────────────────────────────
                                        │ TLS (sslmode=require)
                                        ▼
                     Azure Database for PostgreSQL – Flexible Server
```

- **Proxy**: Nginx encaminha todas as requisições ao backend (API, documentação, admin e estáticos); não serve site.
- **Backend**: API REST Django REST Framework (JWT). Endpoints principais: `GET /api/showtime/`,
  `GET /api/showtime/:id/seats/`, `POST /api/showtime/:id/seats/:seat/reserve/`,
  `POST /api/order/checkout/`, `GET /api/order/my-tickets/`, `DELETE /api/order/:id/`, `GET /api/health/`.
- **Dados**: PostgreSQL (volume nomeado `db_data` localmente; serviço gerenciado no Azure) e Redis.

## 2. Estratégia de rede e isolamento

- **Ponto único de entrada**: apenas o Nginx publica porta (80). Backend, Redis e banco não são
  acessíveis diretamente da internet.
- **Local (docker compose)**: duas redes — `edge` (nginx ↔ backend) e `internal` (`internal: true`,
  backend ↔ db/redis/celery, sem saída externa). O banco não publica porta no host.
- **Azure**: os 3 containers (sidecars) compartilham a interface `localhost` da mesma instância e só o Nginx recebe tráfego público; o PostgreSQL aceita apenas
  conexões de serviços do Azure, com TLS obrigatório. HTTPS forçado (`https-only`).
- **Segredos**: `.env` (fora do Git; só `.env.example` é versionado) localmente; no Azure, as
  "Configurações de aplicativo" do App Service. Os containers rodam como usuário não-root.
- **Saúde**: `HEALTHCHECK` nas imagens, `/api/health/` verifica banco + Redis, e o teste Playwright
  valida o caminho completo cliente → Nginx → API → banco.

## 3. Pipeline de Release (passo a passo)

CI e CD ficam no mesmo workflow do **GitHub Actions** (`.github/workflows/ci.yml`), disparado por
uma tag semântica (`git tag v1.0.1 && git push origin v1.0.1`):

1. **test**: `manage.py check` + `pytest` com Postgres e Redis como *services*.
2. **e2e**: sobe a stack com `docker compose` e roda o Playwright (cliente → Nginx → API → banco).
3. **publish**: build e push de `cinereserve-api` e `cinereserve-nginx` no Docker Hub
   **somente com a tag semântica** (sem `latest`).
4. **deploy** (estágio de Release, ambiente `production` do GitHub):
   a. `azure/login` por **OIDC**: o GitHub troca seu token por um token do Azure de uma
      *identidade gerenciada* com credencial federada (`repo:...:environment:production`) e papel
      *Contributor* só no resource group. É a "Service Connection": nenhuma senha fica no GitHub;
   b. `deploy-sidecars.sh` atualiza os 3 containers (`nginx` principal, `backend` e `redis`
      sidecars) com a nova tag pela API do App Service e reinicia o app;
   c. `smoke-test.sh` só aprova quando `/api/health/` responde `ok` **com a versão da tag**
      implantada (o restart é assíncrono) e a documentação (`/` → `/api/doc/`) carrega na URL pública.
5. Validação na URL pública e no Fluxo de log (nginx, backend e redis iniciados).

Infra criada uma única vez com `deploy/azure/provision.sh` (Cloud Shell): App Service Plan Linux
**B1** (menor plano pago; o F1 gratuito não aguentou os 3 containers), Web App com sidecars,
PostgreSQL Flexible **B1ms** (grátis por 12 meses no Azure for Students), configurações de aplicativo com os segredos e a identidade do GitHub.

## 4. Dificuldades e soluções

| Dificuldade | Solução |
|-------------|---------|
| `MissingSubscriptionRegistration` ao criar o PostgreSQL | Registrar os providers `Microsoft.DBforPostgreSQL`, `Microsoft.Web` e `Microsoft.ManagedIdentity` na assinatura |
| Política do Azure for Students só permite 5 regiões, e a cota de App Service era 0 nas regiões dos EUA | Plano criado em `mexicocentral`; banco em `centralus` (ambas permitidas) |
| Plano F1 (gratuito) não sustentou os 3 containers: site e Kudu em 503, worker "unavailable" | Plano B1, o menor pago (cobrado por hora) |
| Modo Docker Compose do App Service (em aposentadoria pela Microsoft) não subia: 503 mesmo com B1; com 1 container só, o site respondia | Migração para **sidecars**: `nginx` principal + `backend`/`redis` sidecars via `localhost` (`deploy/azure/deploy-sidecars.sh`) |
| Sidecars não recebem as Configurações de aplicativo automaticamente | Cada variável do container referencia a configuração pelo nome; o valor do segredo nunca sai do Azure |
| Azure DevOps sem paralelismo gratuito (liberação leva dias) | Release no GitHub Actions (permitido no enunciado) com login OIDC por identidade gerenciada, sem senha armazenada |
| `az postgres flexible-server db create` mudou de parâmetros no CLI novo | Script usa `--server-name/--database-name`, com fallback, e todas as etapas idempotentes |
| Primeira requisição lenta (migrations + seed, app no México e banco nos EUA) | Smoke test com novas tentativas; `HEALTHCHECK` nas imagens |
| Smoke test aprovava a instância antiga, pois o restart do App Service é assíncrono | `/api/health/` passou a informar a versão (`APP_VERSION` gravada na imagem) e o teste exige a tag implantada |
