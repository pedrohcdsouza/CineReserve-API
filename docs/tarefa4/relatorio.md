# Tarefa 4 – Relatório: CineReserve preparado para produção

**Aluno:** Pedro Souza (individual) · **Repositório:** https://github.com/pedrohcdsouza/CineReserve-API


**Arquitetura.** Cliente → **HTTPS** → **Nginx** (container `frontend`: termina o TLS, serve o frontend estático e faz
proxy reverso de `/api`, `/admin` e `/static`) → **Gunicorn** (container `backend`, Django REST, 3 workers, HTTP na rede
interna) → PostgreSQL (volume nomeado `db_data`) e Redis. Celery roda em containers próprios. Tudo sobe com `docker compose`.

**Decisões.**

- **TLS no Nginx**, não no Gunicorn: um ponto único de certificado e o backend fica simples. Localmente o certificado é
  autoassinado (OpenSSL, SAN `localhost`/`frontend`/`127.0.0.1`, script `frontend/certs/generate-cert.sh`); a chave privada
  não é versionada. Em produção (Azure App Service) o TLS termina no front-end do Azure, com certificado de CA; por isso o
  server HTTPS fica em `ssl.conf.template`, montado só pelo compose, e a mesma imagem serve aos dois ambientes.
- **HTTP → HTTPS** com 301 na porta 8080; TLS 1.2/1.3, **HSTS** e cabeçalhos de segurança (`nosniff`, `DENY`, `Referrer-Policy`).
- **Proxy transparente para o Django:** o Nginx repassa `X-Forwarded-Proto` (vindo do Azure ou o próprio `$scheme`), e o Django
  usa `SECURE_PROXY_SSL_HEADER`; `ALLOWED_HOSTS` e `CSRF_TRUSTED_ORIGINS` vêm do `.env`; cookies `Secure` fora do DEBUG.
- **Gunicorn** substitui o `runserver`; imagem multi-stage, usuário não-root, migrations no entrypoint e `HEALTHCHECK`
  em `/api/health/` (verifica banco e Redis). Estáticos do admin/Swagger via WhiteNoise.
- **Isolamento:** só o `frontend` publica portas; redes `edge` (frontend↔backend) e `internal` (sem saída, backend↔db/redis).
  Segredos no `.env` (só o `.env.example` é versionado).
- As `location` do Nginx ficam num snippet comum aos servers HTTP e HTTPS, evitando configuração duplicada.

**CI.** O workflow do GitHub Actions roda em cada push na `main`: pytest, depois **build das imagens** e subida da stack com
certificado gerado na hora, e o Playwright valida 6 cenários **sob HTTPS** (servido via HTTPS, redirect 301, health via
proxy, frontend listando dados do banco e fluxo completo de cadastro, compra e cancelamento). Em tags `vX.Y.Z` as imagens
vão para o Docker Hub e são implantadas no Azure.

**Como executar.** `cp .env.example .env && bash frontend/certs/generate-cert.sh && docker compose up -d --build` →
`https://localhost:8443` (o aviso de certificado autoassinado é esperado). Testes: `docker compose --profile e2e run --rm e2e`.

**Dificuldades.** (1) O App Service do Azure já entrega HTTPS e encaminha HTTP ao container: um server 443 fixo na imagem
quebraria o deploy, por isso o HTTPS local foi isolado num template montado pelo compose. (2) Atrás de dois proxies, o
Django precisava saber o protocolo original: resolvido com um `map` no Nginx que preserva o `X-Forwarded-Proto` do Azure
ou usa o `$scheme` local. (3) O Playwright recusava o certificado autoassinado: `ignoreHTTPSErrors` só nos testes.
