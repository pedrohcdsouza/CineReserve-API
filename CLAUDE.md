# Contexto para assistentes de IA – CineReserve

> Este arquivo é lido automaticamente pelo Claude Code (e serve de contexto para qualquer outra IA).
> Atualize a seção **Status / Próximos passos** sempre que algo for concluído.

## O projeto

API Django REST de reserva de ingressos de cinema (JWT, PostgreSQL, Redis para locks de assentos,
Celery). **Não há frontend** (decisão do aluno, 18/12/2026: o escopo é só a API): o Nginx é só proxy reverso e a
raiz `/` redireciona (Django) para a documentação Swagger em `/api/doc/`.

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
| `docker/nginx/` | Imagem `cinereserve-nginx` (só proxy; `BACKEND_HOST`), `ssl.conf.template` e `certs/` (HTTPS local) |
| `docker-compose.yml` | Stack local: nginx, backend, db (volume `db_data`), redis, celery; perfis `monitoring` e `e2e` |
| `e2e/` | Playwright (`tests/healthcheck.spec.js`); testes `@smoke` rodam também contra o Azure |
| `.github/workflows/ci.yml` | CI: pytest → E2E com compose → push das imagens só em tag `vX.Y.Z` |
| `deploy/azure/` | `provision.sh` (infra, idempotente), `deploy-sidecars.sh` (deploy), `smoke-test.sh` |
| `docs/azure-release-pipeline.md` | Alternativa (não usada): Release no Azure DevOps |
| `docs/relatorio-tecnico.md` | Rascunho do relatório (seção de dificuldades a preencher) |

## Arquitetura de deploy (em produção)

- **Azure App Service** `cinereserve-15443` (plano **B1**, `mexicocentral`; RG `rg-cinereserve`) com **sidecars**:
  `nginx` (proxy, principal, :80), `backend` (gunicorn, localhost:8000) e `redis` (localhost:6379).
  O modo Docker Compose NÃO sobe nesta assinatura e o F1 não aguenta os 3 containers.
- **Azure Database for PostgreSQL Flexible** `pg-cinereserve-15443` (B1ms, `centralus`, SSL obrigatório).
- Segredos nas **Configurações de aplicativo**; os sidecars recebem por referência (`deploy-sidecars.sh`).
- CI/CD = **GitHub Actions** (`ci.yml`): test → e2e → publish (Docker Hub, só `vX.Y.Z`) → deploy
  (OIDC com a identidade gerenciada `id-cinereserve-github`, ambiente `production`, smoke test).
- Assinatura Azure for Students: só as regiões brazilsouth, centralus, northcentralus, mexicocentral
  e southafricanorth são permitidas; a cota de App Service é 0 nas regiões dos EUA.

## Kubernetes (Tarefa 5)

- K3s em 2 VMs (`rg-cinereserve-k8s`, `southafricanorth`): `k8s-server` B2als_v2 (4 GB; 1 GB não aguentou) e `k8s-agent` B2ats_v2.
  IPs públicos 4.221.177.44 (server) e 4.221.33.108 (agent); NodePort 30080; API 6443 (OIDC do GitHub + RBAC).
- Manifestos em `k8s/`; pipeline `k8s-backend.yml` (tag `sha-<commit>`); scripts em `deploy/k8s/`.
- O Nginx fica no Pod do backend (container `nginx`, mesma imagem `cinereserve-nginx` de `docker/nginx/`, com
  `BACKEND_HOST=127.0.0.1:8000`); Service `backend` é NodePort 30080. Não há frontend (decisão do aluno, mesmo
  contrariando o enunciado, que pede Nginx no frontend e backend só por ClusterIP).
- Usa o mesmo PostgreSQL do App Service (banco `cinereserve`). Secret `backend-secrets` criado no bootstrap.
- Administração sem SSH: `az vm run-command invoke -g rg-cinereserve-k8s -n k8s-server --command-id RunShellScript --scripts '...'`.

## Comandos úteis

```bash
cp .env.example .env && bash docker/nginx/certs/generate-cert.sh
docker compose up -d --build --wait            # API em https://localhost:8443 (/ → /api/doc/; 8080 redireciona)
docker compose --profile e2e run --rm --build e2e   # E2E sob HTTPS (7 testes)
curl -k https://localhost:8443/api/health/        # {"status":"ok","checks":{"database":"ok","redis":"ok"}}
bash deploy/azure/deploy-sidecars.sh rg-cinereserve cinereserve-15443 v1.0.0 pedrohcdsouza   # deploy manual
```

Observações: a máquina do aluno (Windows) **não tem Python/Poetry nem az CLI** instalados; use Docker
para rodar coisas e o **Azure Cloud Shell** para comandos `az`. Não existe `poetry.lock` (está no `.gitignore`).

## Status / Próximos passos

### ✅ Feito
- [x] Código, Dockerfiles, compose local, E2E, imagens `v1.0.0` no Docker Hub
- [x] Infra no Azure + deploy com sidecars; `/api/health/` ok; E2E 4/4 contra o Azure
- [x] Job `deploy` no GitHub Actions (secrets AZURE_* e variables AZURE_RESOURCE_GROUP/AZURE_WEBAPP_NAME)
- [x] Relatório com dificuldades reais; VM antiga `Aula` apagada (custo)

### ⏳ Pendente
- [ ] Prints da entrega (Docker Hub, App Service, workflow, credencial OIDC, app no ar, Fluxo de log)
- [ ] Entregar no Moodle (link do repo + prints + relatório)
- [x] Tarefa 5 (K8s): cluster, pipelines, evidências e relatório em `docs/tarefa5-k8s/`
- [ ] Depois da nota: apagar `rg-cinereserve` (B1) e `rg-cinereserve-k8s` (VMs) para parar a cobrança

## Convenções
- Comunicação com o aluno em **português**.
- Nunca usar a tag `latest`; nunca versionar `.env` nem segredos.
- Mudanças em scripts `.sh`/templates do Nginx precisam de fim de linha **LF** (ver `.gitattributes`).
