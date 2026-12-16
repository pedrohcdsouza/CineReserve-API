# CineReserve API 🍿

Uma API RESTful robusta desenvolvida com Django REST Framework para gerenciamento e reserva de ingressos de cinema. O sistema foi desenhado para lidar com cenários reais e complexos, como concorrência na reserva de assentos, transações seguras, tarefas assíncronas em background e limites de taxa de requisições.

---

## 🚀 Principais Funcionalidades

Este projeto implementa 7 casos de uso principais solicitados na construção do sistema:

1. **Autenticação e Usuários**: Gerenciamento de acessos seguros.
2. **Filmes e Gêneros**: Listagem e organização do catálogo do cinema.
3. **Salas e Sessões (Showtimes)**: Mapeamento de exibições baseadas em horários e salas (Theaters).
4. **Visualização do Mapa de Assentos (`CASE 4`)**: Endpoint para listar os assentos e seus respectivos status de ocupação (Livre, Reservado, Comprado) para uma sessão em tempo real.
5. **Bloqueio e Reserva Temporária (`CASE 5`)**: Utilização do Redis para _Distributed Locking_, prevenindo condições de corrida (Race Conditions) ao tentar reservar o mesmo assento. Os bloqueios expiram nativamente ou através de workers.
6. **Checkout Transacional e Geração de Bilhetes (`CASE 6`)**: Processo seguro que consolida a transação envolvendo o banco de dados (atomicidade), remove o _lock_ do Redis, gera os registros de `Order` e `Ticket`, e dispara o envio de e-mails em _background_.
7. **Portal "Meus Ingressos" (`CASE 7`)**: Histórico de compras com filtros integrados e paginação para o usuário final otimizado no banco de dados.

### 🛡️ Proteções Adicionais

- **Filas e Assincronismo**: Funcionalidades assíncronas operadas via **Celery** (Liberação caduca de assentos e envio de Confirmação de pedidos por e-mail).
- **Rate Limiting (Throttling)**: Endpoints críticos (como Checkout e Reserva de Assentos) contam com proteções contra abusos em rajada (bursts), scrapers e scalpers usando as classes do DRF e cache.
- **Seed do Banco**: Script acionado via `manage.py seed` para provisionamento rápido de um ambiente de desenvolvimento limpo com fakes e simulações completas.
- **Testes (Unitários & Integração)**: Cobertura extensiva fazendo mocks das chamadas Redis e dos serviços Celery (via APIClient e mock patchs).
- **CI/CD Automatizado**: Workflow do GitHub Actions para testar cada comitês com containers _postgres_ e _redis_.

---

## 🛠️ Tecnologias Utilizadas

- **Backend:** Python 3.14, Django + Django REST Framework, JWT, gunicorn, whitenoise
- **Frontend:** HTML/CSS/JS puro servido por **Nginx**, que também é o **proxy reverso** da API
- **Banco de Dados:** PostgreSQL (volume nomeado local / Azure Database for PostgreSQL)
- **Cache, Filas & Locks:** Redis + Celery / Celery Beat (Flower opcional)
- **Testes:** pytest (unitários/integração) e **Playwright** (ponta a ponta)
- **CI/CD:** GitHub Actions: CI (testes, E2E, Docker Hub) e Release/CD (deploy no Azure App Service via OIDC)

---

## 🏗️ Arquitetura

```
Navegador ──► frontend (Nginx :80) ──/api──► backend (Django/gunicorn :8000) ──► PostgreSQL
                    │                                   └──────────────────────► Redis ◄── celery worker/beat
                    └── "/" HTML/CSS/JS
```

| Caminho | Conteúdo |
|---------|----------|
| `Dockerfile` | Imagem do backend (multi-stage, usuário não-root, gunicorn, HEALTHCHECK) |
| `frontend/` | SPA + `Dockerfile` do Nginx + `nginx/default.conf.template` (proxy reverso) |
| `docker-compose.yml` | Stack local de produção (redes isoladas, volume nomeado `db_data`, healthchecks) |
| `e2e/` | Teste ponta a ponta Playwright (healthcheck frontend ↔ backend) |
| `deploy/azure/` | Compose do App Service, provisionamento (`provision.sh`) e scripts usados no deploy |
| `docs/azure-release-pipeline.md` | Alternativa: o mesmo Release no Azure DevOps (não usada) |
| `.env.example` | Modelo das variáveis sensíveis (copie para `.env`, que não é versionado) |

---

## ⚙️ Executando localmente (Docker)

Pré-requisito: [Docker Desktop](https://docs.docker.com/get-docker/) com Docker Compose v2.

```bash
git clone https://github.com/pedrohcdsouza/CineReserve-API.git
cd CineReserve-API
cp .env.example .env                 # ajuste senhas/SECRET_KEY
bash frontend/certs/generate-cert.sh # certificado autoassinado (OpenSSL) para o HTTPS
docker compose up -d --build         # frontend/nginx (HTTPS), backend (gunicorn), db, redis, celery
```

O Nginx termina o TLS (`frontend/nginx/ssl.conf.template`, TLS 1.2/1.3 + HSTS) e repassa ao Gunicorn
em HTTP pela rede interna. `http://localhost:8080` redireciona (301) para `https://localhost:8443`.
O navegador avisa que o certificado é autoassinado: é esperado no ambiente local (no Azure o
certificado é emitido por CA).

| Serviço | URL |
|---------|-----|
| Aplicação (frontend + proxy) | https://localhost:8443 |
| Saúde da API | https://localhost:8443/api/health/ |
| Swagger | https://localhost:8443/api/doc/ |
| Admin Django | https://localhost:8443/admin/ (usuário `admin`, senha `ADMIN_PASSWORD`) |
| Flower (opcional) | `docker compose --profile monitoring up -d` → http://localhost:5555 |

Com `SEED_DATABASE=true` o backend cria filmes, salas e sessões de demonstração na subida
(também dá para rodar `docker compose exec backend python src/manage.py seed`).

Os dados do PostgreSQL ficam no volume nomeado `cinereserve_db_data` (persistem entre `down`/`up`;
use `docker compose down -v` para apagar).

---

## 🧪 Testes

**Unitários / integração (pytest):**

```bash
poetry install && poetry run pytest
```

**Ponta a ponta – healthcheck frontend ↔ backend (Playwright):**

```bash
docker compose up -d --build --wait
docker compose --profile e2e run --rm --build e2e
```

O teste verifica: `/healthz` do Nginx, `/api/health/` (banco + Redis) via proxy, o badge
"API online" no frontend, a listagem de sessões vinda do banco e o fluxo completo de cadastro →
compra (POST) → cancelamento (DELETE). Para rodar contra o Azure:

```bash
cd e2e && npm install && npx playwright install chromium
BASE_URL=https://<app>.azurewebsites.net npm run test:azure
```

---

## 📦 Publicação das imagens (Docker Hub, tags semânticas)

As imagens **nunca usam `latest`**. Ao criar uma tag `vX.Y.Z` o GitHub Actions roda os testes, o E2E e
publica:

- `<usuario>/cinereserve-api:vX.Y.Z`
- `<usuario>/cinereserve-frontend:vX.Y.Z`

```bash
git tag v1.0.0 && git push origin v1.0.0
```

Secrets necessários no GitHub: `DOCKERHUB_USERNAME` e `DOCKERHUB_TOKEN`.

---

## ☁️ Implantação no Azure App Service

1. **Infra** (Azure Cloud Shell, uma vez só):
   ```bash
   export DB_PASSWORD='...' ADMIN_PASSWORD='...' DOCKERHUB_USER=<usuario>
   bash deploy/azure/provision.sh
   ```
   Cria Resource Group, App Service Plan Linux **B1** (o F1 gratuito não aguentou os 3 containers), Web App multi-container
   (frontend + backend + redis), Azure Database for PostgreSQL (B1ms) e uma identidade gerenciada
   com credencial federada (OIDC) para o GitHub Actions. Ao final, imprime os valores abaixo.
2. **GitHub** (Settings → Secrets and variables → Actions):
   - Secrets: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (+ `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`)
   - Variables: `AZURE_RESOURCE_GROUP`, `AZURE_WEBAPP_NAME`
3. **Release**: `git tag v1.0.1 && git push origin v1.0.1` → o job `deploy` do workflow aplica o
   compose com a nova tag no App Service, reinicia e roda o smoke test.
4. **Validação**: `https://<app>.azurewebsites.net` e `https://<app>.azurewebsites.net/api/health/`.

## 📚 Estrutura da API / Apps Principais

A api está dividida de forma limpa em apps do django:

1. `accounts/`: Autenticações e Usuário;
2. `movie/`: Modelagem de Filmes (Movies) e Cinemas (Theaters);
3. `showtime/`: Responsável pelas sessões, mapeamento do status dos assentos via agregação/redis (`CASE 4`) e processamento das reservas (`CASE 5`);
4. `order/`: Processamento seguro do carrinho/checkout (`CASE 6`) e da visualização de compras passadas do usuário (`CASE 7`);
5. `core/`: Configurações centralizadas, settings de Celery, etc;
6. `base/`: Utilitários gerais e o comando de seed (`seed.py`).

## Kubernetes (K3s no Azure) – Tarefa 5

Cluster K3s com 2 nós (`deploy/k8s/provision-cluster.sh` + `deploy/k8s/bootstrap-remote.sh`, rodados no Azure Cloud Shell).
Manifestos em `k8s/backend/`: o Pod do backend tem dois containers, **Nginx** (entrega o site de `frontend/public` e faz proxy de
`/api`, `/admin` e `/static`) e **Gunicorn** (Django). O Service `backend` é NodePort 30080 e entrega ao Nginx; Redis roda no cluster.
O Nginx saiu do frontend: não há mais Deployment nem pipeline de frontend no cluster.

- **CI/CD:** `.github/workflows/k8s-backend.yml` — build/push de `cinereserve-api` e `cinereserve-nginx` (`docker/nginx/Dockerfile`)
  com a tag `sha-<commit>` → `kubectl apply` + `rollout status` + `get pods` → verificação da nova versão na URL pública.
  Dispara sozinho a cada push que altere o backend, o site (`frontend/public`) ou os manifestos.
- **Limpeza pendente (administrador):** o pipeline desativa o frontend antigo (0 réplicas, Service sem NodePort), mas o Role dele
  não pode apagar objetos. Para remover: `k3s kubectl -n cinereserve delete deploy/frontend svc/frontend` (via `az vm run-command`).
- **Acesso ao cluster sem segredo guardado:** token OIDC do GitHub Actions aceito pelo kube-apiserver; RBAC (`k8s/rbac.yaml`)
  restrito ao namespace `cinereserve`. Variables do repositório: `K8S_SERVER`, `K8S_CA_B64`, `K8S_PUBLIC_IP`, `K8S_PUBLIC_HOSTS`, `K8S_CSRF_ORIGINS`.
- App: http://4.221.177.44:30080 · Evidências e relatório: `docs/tarefa5-k8s/`.
