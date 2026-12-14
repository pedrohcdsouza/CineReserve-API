# Tarefa 5 – Kubernetes · Relatório técnico

**Aluno:** Pedro Souza (individual; responsável pelas subequipes **frontend** e **backend**) · **PDS associado:** CineReserve  
**Repositório:** https://github.com/pedrohcdsouza/CineReserve-API · **App:** http://4.221.177.44:30080

## Infraestrutura

Cluster **K3s** em 2 VMs Ubuntu no Azure (`southafricanorth`, RG `rg-cinereserve-k8s`), numa VNet privada: `k8s-server`
(control-plane + workloads, B2als_v2) e `k8s-agent` (B2ats_v2). O NSG libera só a porta 6443 (API, autenticada) e 30080 (NodePort);
não há SSH exposto, e a administração é feita por `az vm run-command`. Tudo é criado por `deploy/k8s/provision-cluster.sh`, e
`deploy/k8s/bootstrap.sh` cria namespace, RBAC e o Secret. O banco é o PostgreSQL gerenciado do Azure (SSL obrigatório); o
Redis roda no cluster. Os manifestos ficam em `k8s/`, separados por componente: `k8s/backend/` (ConfigMap, Deployment do Gunicorn,
Service **ClusterIP**, Redis) e `k8s/frontend/` (Deployment do Nginx, Service **NodePort 30080**), além de `namespace.yaml` e `rbac.yaml`.

## 1. Fluxo: código → imagem → Kubernetes

1. Push na `main`. O filtro `paths` dispara só o pipeline do componente alterado (`src/**` → backend, `frontend/**` → frontend;
   mudanças em `k8s/<componente>/` também disparam).
2. Job **ci**: `docker build` com a tag `sha-<commit>` e `push` para o Docker Hub. A tag também vai como `APP_VERSION` para
   dentro da imagem, e o backend a devolve em `/api/health/` enquanto o frontend a publica em `/version.txt`.
3. Job **cd**: obtém acesso ao cluster (item 2) e roda `deploy/k8s/deploy-component.sh`, que substitui `__IMAGE__` nos YAMLs
   versionados pela imagem recém-publicada e executa `kubectl apply`, `kubectl rollout status` e `kubectl get pods -o wide`.
4. Por fim, o pipeline consulta a URL pública até ela responder com a **nova versão**. Se não responder, o job falha.

## 2. Acesso seguro do CD ao cluster

Não existe kubeconfig, token nem senha guardados no repositório ou nos *secrets* do GitHub. O kube-apiserver do K3s foi
configurado para confiar nos tokens **OIDC do GitHub Actions** (`oidc-issuer-url=https://token.actions.githubusercontent.com`,
audience `cinereserve-k8s`, usuário = claim `sub` com o prefixo `github:`). O job (com `permissions: id-token: write`)
pede ao GitHub um token assinado, válido por poucos minutos, e monta um kubeconfig temporário (`deploy/k8s/kubeconfig-oidc.sh`).
O cluster vê o usuário `github:repo:pedrohcdsouza/CineReserve-API:environment:k8s-backend` (ou `k8s-frontend`), e o
`rbac.yaml` dá a esses usuários **só** um Role no namespace `cinereserve`, que permite gerenciar Deployments, Services e
ConfigMaps e apenas ler Pods. Secrets estão fora do Role. Um token de outro repositório, ou de um job sem esse *environment*, não recebe permissão nenhuma.
Os segredos da aplicação (senha do banco, `SECRET_KEY`) ficam num **Secret** do Kubernetes criado pelo administrador no bootstrap.
Variáveis não sensíveis (endereço e CA pública do cluster) ficam em *variables* do GitHub.

## 3. Como o Kubernetes recebe a nova imagem

Cada commit gera uma tag única, então o `kubectl apply` altera o `image` do Pod template. O Deployment cria um novo ReplicaSet e
faz **rolling update** com `maxSurge: 1` e `maxUnavailable: 0`: o Pod novo sobe, passa na *readinessProbe* (`/api/health/`,
que testa banco e Redis; `/healthz` no Nginx) e só então um Pod antigo é removido, sem indisponibilidade. O `rollout status`
faz o pipeline esperar esse processo. Se a versão não ficar saudável, o job falha e as réplicas antigas continuam atendendo.
O histórico (`revisionHistoryLimit: 5`) permite `kubectl rollout undo`.

## 4. Comunicação frontend ↔ backend

O Nginx do frontend faz proxy de `/api`, `/admin` e `/static` para `BACKEND_HOST=backend.cinereserve.svc.cluster.local:8000`,
o **Service ClusterIP** do backend, resolvido pelo CoreDNS. O Service distribui as requisições entre os Pods do backend em qualquer
nó (rede overlay flannel/VXLAN): não há IP de Pod, `hostNetwork` nem `hostPort`. O backend não tem exposição externa.
O usuário entra pelo **NodePort 30080** de qualquer nó. Uma `topologySpreadConstraint` (`DoNotSchedule`, `maxSkew: 1`)
obriga as 2 réplicas de cada componente a ficarem em nós diferentes, então o tráfego cruza nós de verdade.

## 5. Dificuldades encontradas

- **Capacidade do Azure for Students:** em `centralus` nenhuma VM da série B tinha capacidade (`SkuNotAvailable`). O script
  passou a testar uma lista de tamanhos, e o cluster foi para `southafricanorth`. Também precisei repetir comandos `az`, porque a
  API às vezes não encontrava um recurso logo depois de criá-lo.
- **1 GB de RAM não basta para o control-plane:** com o server em B2ats_v2, o K3s entrou em swap, a API demorava mais de 10 s e
  o agent não conseguia entrar no cluster. Desativei componentes dispensáveis (metrics-server, local-storage, helm-controller)
  e redimensionei só o server para 4 GB (o B1ms de 2 GB também estava sem capacidade). Gunicorn com 1 worker por Pod, escalando por réplicas.
- **Token OIDC expirando no meio do rollout:** o token do GitHub dura poucos minutos, e um rollout lento terminava em `Unauthorized`.
  Agora o rollout é acompanhado em janelas de 4 min, renovando o token a cada janela.
- **Réplicas no mesmo nó após o rolling update:** o scheduler contava os Pods da versão antiga e colocava os novos no outro nó.
  Resolvido com `matchLabelKeys: [pod-template-hash]` na topologySpreadConstraint.
- No primeiro deploy, o Nginx reiniciou algumas vezes porque o Service do backend ainda não existia; o Kubernetes o
  recuperou sozinho. Durante os testes, o navegador também guardava o `app.js` antigo em cache, e foi preciso recarregar a página.
