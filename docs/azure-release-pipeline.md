# Pipeline de Release no Azure DevOps (passo a passo)

Fluxo completo:

```
git tag v1.0.0 ──► GitHub Actions (CI)
                     ├─ testes (pytest)
                     ├─ E2E (Playwright com docker compose)
                     └─ push Docker Hub: cinereserve-api:v1.0.0 / cinereserve-frontend:v1.0.0
                                    │
                                    ▼
             Azure DevOps ─ Release pipeline (CD)
                     ├─ Artefato: imagem Docker Hub (tag v1.0.0)
                     ├─ Artefato: repositório GitHub (compose + scripts)
                     └─ Estágio "Produção"
                           1. Gera compose com a tag  (render-compose.sh)
                           2. Azure Web App for Containers (multi-container)
                           3. Smoke test /api/health/  (smoke-test.sh)
                                    │
                                    ▼
             https://<app>.azurewebsites.net
```

## 0. Pré-requisitos

| Item | Onde |
|------|------|
| Conta Docker Hub + **Access Token** (Account Settings → Personal access tokens) | hub.docker.com |
| Secrets `DOCKERHUB_USERNAME` e `DOCKERHUB_TOKEN` no GitHub | repo → Settings → Secrets and variables → Actions |
| Assinatura Azure (Azure for Students serve) | portal.azure.com |
| Organização + projeto no Azure DevOps | dev.azure.com |
| Infra criada com `deploy/azure/provision.sh` | Azure Cloud Shell (Bash) |

> ⚠️ **Paralelismo do Azure DevOps**: organizações novas não têm agente hospedado gratuito liberado.
> Peça o *free grant* em https://aka.ms/azpipelines-parallelism-request (leva de 1 a 3 dias úteis)
> **ou** deixe o projeto como **público**, **ou** registre um *self-hosted agent* na sua máquina
> (Project settings → Agent pools → Default → New agent).

## 1. Publicar as imagens (tag semântica)

```bash
git tag v1.0.0
git push origin v1.0.0
```

O GitHub Actions publica `<usuario>/cinereserve-api:v1.0.0` e `<usuario>/cinereserve-frontend:v1.0.0`.
Alternativa manual:

```bash
docker compose build
docker push <usuario>/cinereserve-api:v1.0.0
docker push <usuario>/cinereserve-frontend:v1.0.0
```

📸 **Print 1**: página das duas imagens no Docker Hub, mostrando a aba *Tags* com `v1.0.0`.

## 2. Provisionar o Azure

No portal, abra o **Cloud Shell (Bash)** e rode:

```bash
git clone https://github.com/pedrohcdsouza/CineReserve-API.git && cd CineReserve-API
export DB_PASSWORD='SuaSenhaForte#2026' ADMIN_PASSWORD='SenhaAdmin#2026' DOCKERHUB_USER=<usuario>
bash deploy/azure/provision.sh
```

Anote o nome do **Resource Group** e do **Web App** que o script imprime.

📸 **Print 2**: App Service → **Centro de Implantação** (Deployment Center), mostrando a origem
"Docker Compose" e o **preview do YAML** do compose.

## 3. Service Connections (Project settings → Service connections → New)

1. **Docker Registry** → *Docker Hub* → Docker ID + Access Token → nome: `dockerhub-cinereserve`.
2. **Azure Resource Manager** → *Workload identity federation (automatic)* → selecione a assinatura
   e o resource group `rg-cinereserve` → nome: `azure-cinereserve`.
3. **GitHub** → *OAuth* → nome: `github-cinereserve` (para o artefato do repositório).

📸 **Print 3**: lista de Service Connections (Docker Registry + Azure Resource Manager).

## 4. Criar o pipeline de Release

Pipelines → **Releases** → *New pipeline* → *Empty job*.

### Artefatos (+ Add an artifact)

| Tipo | Configuração | Alias |
|------|-------------|-------|
| **Docker Hub** | Service connection `dockerhub-cinereserve`, namespace `<usuario>`, repositório `cinereserve-frontend`, *Default version: Latest* | `_frontend` |
| **GitHub** | Service connection `github-cinereserve`, repo `pedrohcdsouza/CineReserve-API`, branch `main` | `_repo` |

No artefato Docker Hub clique no raio ⚡ e habilite o **Continuous deployment trigger**: cada tag
nova publicada dispara uma release. Se a opção não aparecer, crie a release manualmente e escolha a tag.

### Variáveis (aba Variables)

| Nome | Valor |
|------|-------|
| `DockerHubUser` | `<usuario>` |
| `ResourceGroup` | `rg-cinereserve` |
| `WebAppName` | `cinereserve-XXXXX` |
| `ImageTag` | `$(Release.Artifacts._frontend.BuildNumber)` (a tag escolhida, ex.: `v1.0.0`) |

### Estágio "Produção" (agente: `ubuntu-latest`)

1. **Bash** – *Gerar compose*
   - Script path: `$(System.DefaultWorkingDirectory)/_repo/deploy/azure/render-compose.sh`
   - Arguments: `$(ImageTag) $(DockerHubUser) $(System.DefaultWorkingDirectory)/compose.generated.yml`
2. **Azure Web App for Containers**
   - Azure subscription: `azure-cinereserve`
   - App name: `$(WebAppName)`
   - Configuration File: `$(System.DefaultWorkingDirectory)/compose.generated.yml`
   - (deixe *Image name* vazio: o compose já define as imagens)
3. **Bash** – *Smoke test*
   - Script path: `$(System.DefaultWorkingDirectory)/_repo/deploy/azure/smoke-test.sh`
   - Arguments: `https://$(WebAppName).azurewebsites.net`

> Se a task do passo 2 não aceitar o arquivo compose, troque por uma task **Azure CLI** (inline, bash):
> ```bash
> az webapp config container set -g $(ResourceGroup) -n $(WebAppName) \
>   --multicontainer-config-type compose \
>   --multicontainer-config-file $(System.DefaultWorkingDirectory)/compose.generated.yml
> az webapp restart -g $(ResourceGroup) -n $(WebAppName)
> ```

Opcional: em *Pre-deployment conditions* do estágio, habilite **Pre-deployment approvals**.

Salve → **Create release** → escolha a versão `v1.0.0` → Deploy.

📸 **Print 4**: aba *Pipeline* da release (artefatos → estágio Produção).
📸 **Print 5**: release concluída (todas as tasks verdes).

## 5. Validar

- Abra `https://<app>.azurewebsites.net` → badge **"API online"** + lista de sessões.
- `https://<app>.azurewebsites.net/api/health/` → `{"status":"ok","checks":{"database":"ok","redis":"ok"}}`
- Rode o E2E contra o Azure: `cd e2e && npm install && npx playwright install chromium && BASE_URL=https://<app>.azurewebsites.net npm run test:azure`

📸 **Print 6**: aplicação funcionando na URL pública.
📸 **Print 7**: App Service → **Fluxo de log** (Log stream) mostrando `frontend`, `backend` e `redis`
iniciados (procure por `Starting container ... frontend/backend/redis` e `[entrypoint] Starting: gunicorn`).

## Problemas comuns

| Sintoma | Causa / solução |
|---------|-----------------|
| `400 Bad Request` na API | Domínio faltando em `ALLOWED_HOSTS` (Configurações do App Service) |
| `database: error` no health | Firewall do Postgres sem "Allow Azure services" ou `DB_SSLMODE` ≠ `require` |
| Site não sobe, log "didn't respond to HTTP pings on port 80" | Falta `WEBSITES_PORT=80`, ou o backend ainda está migrando (aguarde ~2 min) |
| Release fica "queued" para sempre | Sem paralelismo grátis: veja o aviso no início (grant / projeto público / self-hosted) |
| Docker Compose indisponível no App Service | A Microsoft está aposentando o modo Compose (substituído por *sidecars*). Alternativa: container principal `frontend` + sidecars `backend` e `redis` em *Deployment Center → Containers*, com `BACKEND_HOST=localhost:8000` e `CELERY_BROKER_URL=redis://localhost:6379/1` |
