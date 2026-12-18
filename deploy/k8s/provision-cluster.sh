#!/usr/bin/env bash
# Cria o cluster K3s da disciplina no Azure (rode no Azure Cloud Shell - Bash):
#   - 2 VMs Ubuntu pequenas: server B2als_v2 (4 GB; com 1 GB o control-plane entrava em swap) e agent B2ats_v2
#     (1 GB, tamanho dos 750 h/mês gratuitos do Azure for Students), ambas com 2 GB de swap
#   - VNet privada (os nós conversam por IP privado; flannel/VXLAN dentro da VNet)
#   - NSG liberando só 6443 (API, autenticada por OIDC/RBAC) e 30080 (NodePort do backend; o nome da regra é antigo e foi mantido). Sem SSH:
#     administração via "az vm run-command".
#   - kube-apiserver aceitando tokens OIDC do GitHub Actions (sem kubeconfig/token guardado em lugar nenhum)
#
# Uso: bash deploy/k8s/provision-cluster.sh
set -euo pipefail

RG="${RG:-rg-cinereserve-k8s}"
LOC="${LOC:-southafricanorth}"   # B-series com capacidade para o Azure for Students
# Tamanhos tentados em ordem (mais barato primeiro): a capacidade de cada SKU varia por região/momento
SERVER_SIZES="${SERVER_SIZES:-Standard_B2als_v2 Standard_B1ms Standard_B2s}"   # server: 4 GB (control-plane + Pods); com 1 GB entrava em swap
AGENT_SIZES="${AGENT_SIZES:-Standard_B1s Standard_B2ats_v2 Standard_B1ms Standard_B2als_v2}"
SERVER_IP_PRIV=10.10.0.4
AGENT_IP_PRIV=10.10.0.5
OIDC_AUDIENCE="${OIDC_AUDIENCE:-cinereserve-k8s}"
K3S_TOKEN="$(openssl rand -hex 32)"     # segredo de entrada de nós: só vive no custom-data das VMs

# O ARM às vezes ainda não "enxerga" um recurso recém-criado: repete comandos que falham
retry() { local i; for i in 1 2 3 4 5 6; do "$@" && return 0; echo "   (tentativa $i falhou; repetindo em 15s)" >&2; sleep 15; done; return 1; }

az group show -n "$RG" -o none 2>/dev/null || az group create -n "$RG" -l "$LOC" -o none

echo ">> rede"
retry az network nsg create -g "$RG" -n nsg-k8s -o none
retry az network nsg rule create -g "$RG" --nsg-name nsg-k8s -n allow-k8s-api --priority 100 \
  --access Allow --protocol Tcp --direction Inbound --destination-port-ranges 6443 -o none
retry az network nsg rule create -g "$RG" --nsg-name nsg-k8s -n allow-nodeport-frontend --priority 110 \
  --access Allow --protocol Tcp --direction Inbound --destination-port-ranges 30080 -o none
retry az network vnet create -g "$RG" -n vnet-k8s --address-prefix 10.10.0.0/16 \
  --subnet-name nodes --subnet-prefix 10.10.0.0/24 -o none
retry az network vnet subnet update -g "$RG" --vnet-name vnet-k8s -n nodes --network-security-group nsg-k8s -o none
for n in server agent; do
  az network public-ip show -g "$RG" -n "pip-k8s-$n" -o none 2>/dev/null || retry az network public-ip create -g "$RG" -n "pip-k8s-$n" --sku Standard --allocation-method Static -o none
done
SERVER_PUB="$(retry az network public-ip show -g "$RG" -n pip-k8s-server --query ipAddress -o tsv)"
AGENT_PUB="$(retry az network public-ip show -g "$RG" -n pip-k8s-agent --query ipAddress -o tsv)"

swap='  - [sh, -c, "fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile && echo \"/swapfile none swap sw 0 0\" >> /etc/fstab"]'

cat > /tmp/ci-server.yaml <<EOF
#cloud-config
runcmd:
$swap
  - [sh, -c, "curl -sfL https://get.k3s.io | K3S_TOKEN=$K3S_TOKEN INSTALL_K3S_EXEC='server --disable traefik --disable servicelb --disable metrics-server --disable local-storage --disable-helm-controller --node-ip $SERVER_IP_PRIV --tls-san $SERVER_PUB --kube-apiserver-arg=oidc-issuer-url=https://token.actions.githubusercontent.com --kube-apiserver-arg=oidc-client-id=$OIDC_AUDIENCE --kube-apiserver-arg=oidc-username-claim=sub --kube-apiserver-arg=oidc-username-prefix=github:' sh -"]
EOF
cat > /tmp/ci-agent.yaml <<EOF
#cloud-config
runcmd:
$swap
  - [sh, -c, "until curl -sk https://$SERVER_IP_PRIV:6443/ping; do sleep 5; done; curl -sfL https://get.k3s.io | K3S_URL=https://$SERVER_IP_PRIV:6443 K3S_TOKEN=$K3S_TOKEN INSTALL_K3S_EXEC='agent --node-ip $AGENT_IP_PRIV' sh -"]
EOF

create_vm() { # nome "tamanhos" ip_privado pip custom_data
  local size
  if az vm show -g "$RG" -n "$1" -o none 2>/dev/null; then echo "   $1 já existe"; return 0; fi
  for size in $2; do
    echo "   tentando $size..."
    if az vm create -g "$RG" -n "$1" --image Ubuntu2404 --size "$size" \
         --vnet-name vnet-k8s --subnet nodes --nsg "" --private-ip-address "$3" --public-ip-address "$4" \
         --os-disk-size-gb 30 --storage-sku Standard_LRS \
         --admin-username azureuser --generate-ssh-keys --custom-data "$5" -o none 2>/tmp/vm-err.txt; then
      echo "   $1 criada com $size"; return 0
    fi
    grep -o "SkuNotAvailable\|QuotaExceeded\|OperationNotAllowed" /tmp/vm-err.txt | head -1 || true
  done
  cat /tmp/vm-err.txt >&2; return 1
}
echo ">> VM server"; create_vm k8s-server "$SERVER_SIZES" "$SERVER_IP_PRIV" pip-k8s-server /tmp/ci-server.yaml
echo ">> VM agent";  create_vm k8s-agent  "$AGENT_SIZES"  "$AGENT_IP_PRIV"  pip-k8s-agent  /tmp/ci-agent.yaml
rm -f /tmp/ci-server.yaml /tmp/ci-agent.yaml

echo
echo "Pronto. IPs públicos:"
echo "  K8S_SERVER=https://$SERVER_PUB:6443"
echo "  app (NodePort): http://$SERVER_PUB:30080  e  http://$AGENT_PUB:30080"
echo "Próximo passo: bash deploy/k8s/bootstrap-remote.sh"
