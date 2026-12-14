# Tarefa 5 – Kubernetes · Evidências

**Aluno:** Pedro Souza (trabalho individual: subequipes **frontend** e **backend**) · **PDS associado:** CineReserve  
**Repositório:** https://github.com/pedrohcdsouza/CineReserve-API · **Data:** 14/12/2026  
**Aplicação no cluster:** http://4.221.177.44:30080 e http://4.221.33.108:30080 (NodePort em qualquer nó)

## 1. Pipelines executados com sucesso

Um pipeline por componente (`.github/workflows/k8s-backend.yml` e `k8s-frontend.yml`), cada um com os jobs **ci**
(build + push da imagem) e **cd** (deploy no K3s). Disparam sozinhos a cada push na `main` que altere o componente.

![Execuções no GitHub Actions](img/01-actions-execucoes.png)

![Pipeline do backend: ci → cd](img/02-run-backend.png)

## 2. Build e push das imagens (CI)

Cada commit gera uma imagem nova com a tag `sha-<commit>` (nunca `latest`):

{{img/log-ci-backend.txt}}

![Docker Hub – cinereserve-api](img/03-dockerhub-api.png)

![Docker Hub – cinereserve-frontend](img/04-dockerhub-frontend.png)

## 3. Deploy no Kubernetes (CD)

Acesso ao cluster **sem credencial guardada**: o job recebe um token OIDC de curta duração do GitHub, e o RBAC só libera
o namespace `cinereserve` para a identidade do pipeline:

{{img/log-oidc.txt}}

Deploy do backend (`kubectl apply` dos manifestos versionados + `rollout status` + `get pods`):

{{img/log-cd-backend.txt}}

Deploy do frontend:

{{img/log-cd-frontend.txt}}

## 4. Pods e Services em execução · comunicação frontend ↔ backend

Dois nós (`k8s-server` e `k8s-agent`); cada componente tem uma réplica em cada nó. O backend só é exposto por **ClusterIP**,
e o frontend o alcança pelo DNS interno `backend.cinereserve.svc.cluster.local` (último comando, executado dentro do Pod do frontend):

![kubectl: nós, deployments, services, pods e DNS interno](img/05-kubectl-cluster.png)

## 5. Acesso externo e atualização após nova versão

A aplicação responde pelo NodePort 30080. O badge "API online" e as sessões (lidas do PostgreSQL pelo backend) mostram o
caminho **navegador → Service NodePort → Nginx → Service ClusterIP → Gunicorn**. O rodapé exibe a versão em execução de cada componente.

**Antes** (frontend `sha-ef35eaf`, backend `sha-80a2dac`):

![Aplicação antes da nova versão](img/06-app-antes.png)

**Depois** do push do commit `c03bd23`: os dois pipelines rodaram sozinhos e o rolling update trocou os Pods sem indisponibilidade:

![Aplicação depois da nova versão](img/07-app-depois.png)
