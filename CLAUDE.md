# Contexto para assistentes de IA – CineReserve

> Este arquivo é lido automaticamente pelo Claude Code (e serve de contexto para qualquer outra IA).
> Atualize a seção **Status / Próximos passos** sempre que algo for concluído.

## O projeto

API Django REST de reserva de ingressos de cinema (JWT, PostgreSQL, Redis para locks de assentos,
Celery) + frontend estático (HTML/CSS/JS) servido por Nginx, que também é o proxy reverso da API.

Está sendo usado para um **trabalho acadêmico de DevOps** com estes requisitos (resumo do enunciado):

- **Parte 1 – Produção (40%)**: Dockerfiles do frontend e do backend, volume nomeado para o banco,
  teste ponta a ponta de healthcheck frontend ↔ backend (Playwright), `.env` + `.env.example` versionado.
- **Parte 2 – Registro (15%)**: imagens backend e frontend no Docker Hub com **tags semânticas**
  (`v1.0.0`), **nunca `latest`**.
- **Parte 3 – Entrega (45%)**: Azure App Service, Service Connection para o registro, pipeline de
  **Release** no Azure DevOps com ao menos um estágio, artefato apontando para o Docker Hub,
  aplicação acessível na URL pública `https://<app>.azurewebsites.net`.
- **Entrega**: link do repo + README + prints (Docker Hub, Deployment Center com preview do YAML,
  Release pipeline, Service Connection, app no ar, Fluxo de log com os 3 serviços iniciados) +
  relatório técnico de até 2 páginas (`docs/relatorio-tecnico.md`).

## Mapa do repositório

| Caminho | O que é |
|---------|---------|
| `src/` | Django (`core` = settings/urls/`health.py`; apps `accounts`, `movie`, `showtime`, `order`, `theater`, `base`) |
| `Dockerfile` + `docker/backend-entrypoint.sh` | Imagem do backend: multi-stage, não-root, gunicorn, migrate/seed no start |
| `frontend/` | SPA (`public/`), `Dockerfile` (nginx:alpine), `nginx/default.conf.template` (proxy; `BACKEND_HOST`) |
| `docker-compose.yml` | Stack local: frontend, backend, db (volume `db_data`), redis, celery; perfis `monitoring` e `e2e` |
| `e2e/` | Playwright (`tests/healthcheck.spec.js`); testes `@smoke` rodam também contra o Azure |
| `.github/workflows/ci.yml` | CI: pytest → E2E com compose → push das imagens só em tag `vX.Y.Z` |
| `deploy/azure/` | `provision.sh` (az CLI), `docker-compose.azure.yml` (placeholders `__TAG__`/`__DOCKERHUB_USER__`), `render-compose.sh`, `smoke-test.sh` |
| `docs/azure-release-pipeline.md` | Passo a passo do Release no Azure DevOps + onde tirar cada print |
| `docs/relatorio-tecnico.md` | Rascunho do relatório (seção de dificuldades a preencher) |

## Arquitetura de deploy escolhida

- **Azure App Service (Linux, multi-container / Docker Compose)** com 3 containers: `frontend`
  (Nginx, único exposto na porta 80), `backend` (gunicorn :8000) e `redis`.
- **Azure Database for PostgreSQL Flexible Server** (B1ms, `DB_SSLMODE=require`, firewall só serviços Azure).
- Segredos ficam nas **Configurações de aplicativo** do App Service (definidas pelo `provision.sh`).
- CI = GitHub Actions (publica imagens); CD = **Azure DevOps Release (classic)** com artefatos
  Docker Hub (`cinereserve-frontend`, alias `_frontend`) + GitHub (`_repo`), estágio "Produção":
  render-compose → *Azure Web App for Containers* (config file) → smoke-test.
- Plano B se o modo Compose do App Service estiver indisponível (Microsoft está aposentando):
  **sidecars** — `frontend` como principal, `backend`/`redis` sidecars, `BACKEND_HOST=localhost:8000`,
  `CELERY_BROKER_URL=redis://localhost:6379/1`.

## Comandos úteis

```bash
cp .env.example .env
docker compose up -d --build --wait            # app em http://localhost:8080
docker compose --profile e2e run --rm --build e2e   # E2E (4 testes)
curl http://localhost:8080/api/health/         # {"status":"ok","checks":{"database":"ok","redis":"ok"}}
bash deploy/azure/render-compose.sh v1.0.0 <dockerhub_user> compose.generated.yml
```

Observações: a máquina do aluno (Windows) **não tem Python/Poetry nem az CLI** instalados; use Docker
para rodar coisas e o **Azure Cloud Shell** para comandos `az`. Não existe `poetry.lock` (está no `.gitignore`).

## Status / Próximos passos

### ✅ Feito (branch `feat/azure-deploy`)
- [x] Frontend + Nginx proxy reverso, Dockerfiles, compose com volume nomeado e redes isoladas
- [x] `/api/health/` e `DELETE /api/order/:id/`; settings de produção (gunicorn, whitenoise, ALLOWED_HOSTS via env)
- [x] Teste E2E Playwright — **4/4 passando localmente**
- [x] CI publicando só tags semânticas; scripts e docs de deploy no Azure; rascunho do relatório

### ⏳ Pendente (precisa das contas do aluno)
- [ ] Merge da branch `feat/azure-deploy` na `main` (push ainda não foi feito)
- [ ] Rodar `pytest` no CI (não foi possível localmente) e corrigir se algo quebrar com `DEBUG=False` padrão
- [ ] Docker Hub: criar Access Token; secrets `DOCKERHUB_USERNAME`/`DOCKERHUB_TOKEN` no GitHub
      (confirmar se o usuário do Docker Hub é mesmo `pedrohcdsouza`; senão ajustar `.env.example`/`provision.sh`)
- [ ] `git tag v1.0.0 && git push origin v1.0.0` → conferir imagens no Docker Hub (print 1)
- [ ] Pedir free grant de paralelismo do Azure DevOps (https://aka.ms/azpipelines-parallelism-request) ou usar agente self-hosted/projeto público
- [ ] Rodar `deploy/azure/provision.sh` no Cloud Shell; anotar Resource Group e Web App (print 2: Deployment Center com YAML)
- [ ] Azure DevOps: Service Connections Docker Registry, Azure Resource Manager, GitHub (print 3)
- [ ] Criar o Release pipeline conforme `docs/azure-release-pipeline.md` e fazer o deploy (prints 4 e 5)
- [ ] Validar URL pública + `npm run test:azure` no `e2e/` (print 6); Fluxo de log com 3 containers (print 7)
- [ ] Preencher "Dificuldades e soluções" e a URL em `docs/relatorio-tecnico.md`; conferir limite de 2 páginas
- [ ] Entregar no Moodle: link do repo + prints + relatório

## Convenções
- Comunicação com o aluno em **português**.
- Nunca usar a tag `latest`; nunca versionar `.env` nem segredos.
- Mudanças em scripts `.sh`/templates do Nginx precisam de fim de linha **LF** (ver `.gitattributes`).
