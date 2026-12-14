# Ambiente de desenvolvimento (`chatwoot-dev`)

Stack do Docker Swarm que roda a imagem da branch `develop` em `https://chatwoot-dev.tnledu.shop`, na mesma VPS da produção e atrás do mesmo Traefik (rede externa `adminNet`). É o ambiente de testes do time: a imagem é a de produção (`RAILS_ENV=production`).

A stack é criada e atualizada pelo workflow [`deploy-dev.yml`](../../.github/workflows/deploy-dev.yml), no runner self-hosted (label `deploy`). A fonte da verdade é este repositório.

> **Não há backup. Os dados são descartáveis.**

Esta pasta (`deploy/`) não tem relação com `deployment/`, que é do upstream.

## Arquivos

- `docker-compose.yml`: a stack, com nomes próprios (`chatwoot-dev-*`) para não colidir com a produção.
- `.env.example`: nomes das variáveis, com valores de exemplo não secretos.

## Antes do primeiro deploy

1. **DNS:** registro `A` `chatwoot-dev` na zona `tnledu.shop`, apontando para o IP da VPS (o mesmo dos outros serviços dela). Não existe curinga e o registro não pode passar por proxy, senão o Traefik não emite o certificado.
2. **Secrets** em Settings > Secrets and variables > Actions > Repository secrets:

| Secret | Como gerar | Observação |
|---|---|---|
| `DEV_SECRET_KEY_BASE` | `openssl rand -hex 64` | valor diferente do da produção |
| `DEV_POSTGRES_PASSWORD` | `openssl rand -hex 24` | ver o aviso de rotação abaixo |
| `DEV_ADMIN_EMAIL` | o e-mail com que você vai entrar | primeiro super admin |
| `DEV_ADMIN_PASSWORD` | num gerenciador de senhas | 6+ caracteres, com maiúscula, minúscula, número e caractere especial |
| `GHCR_PULL_PAT` | já existe | scope `read:packages`, o mesmo do deploy de produção |

Dá para criar pela tela do GitHub ou com `gh secret set NOME` no próprio terminal (o valor digitado fica oculto). Nunca versionar nem colar os valores em lugar nenhum.

> **Rotação de senha do Postgres:** a senha só é aplicada quando o volume do banco é criado. Trocar `DEV_POSTGRES_PASSWORD` depois disso **não** troca a senha dentro do Postgres e derruba o ambiente. Para trocar, altere a senha no Postgres (`ALTER USER`) junto com o secret, ou zere o ambiente.

## Deploy

**Automático:** todo push na `develop` (inclusive o merge de um PR) builda a imagem e, em seguida, o [`docker-publish.yml`](../../.github/workflows/docker-publish.yml) chama o `deploy-dev.yml`. Não espera os testes: este é o ambiente onde se testa.

**Manual,** para repetir um deploy ou voltar a uma versão anterior:

```sh
gh workflow run deploy-dev.yml --ref develop
gh run watch
```

Por padrão sobe a imagem `sha-<commit>` do commit em que o workflow foi disparado. O build dessa imagem precisa ter terminado, senão o `docker pull` falha. Para subir outra tag, por exemplo de um commit anterior:

```sh
gh workflow run deploy-dev.yml --ref develop -f image_tag=sha-<commit longo>
```

O próximo push na `develop` volta a publicar o mais novo.

O workflow:

- só roda a partir da `develop` (de outra branch os jobs são ignorados);
- no automático, não publica um commit que já não é a ponta da `develop` (se o build do mais novo falhar, o anterior não é publicado);
- faz `docker stack deploy` da stack `chatwoot-dev`, sem remover stack nem volume, então repetir apenas atualiza;
- espera o web ficar `1/1` e estável (limite de 5 min) e depois consulta `https://chatwoot-dev.tnledu.shop/api` até `queue_services` e `data_services` virem `ok` (até 3 min).

O runner é o mesmo do deploy de produção: um deploy daqui em andamento atrasa o da `main` por alguns minutos.

O web roda `rails db:prepare` antes de subir, então as migrações acontecem no deploy. Se a atualização do web falhar nos primeiros 60s, o Swarm volta para a versão anterior (`failure_action: rollback`) e o workflow falha. O rollback não desfaz migrações já aplicadas.

Se só a verificação da URL falhar, confira antes o estado do web: com ele `1/1`, o problema tende a ser DNS, certificado, banco ou Redis.

## Primeiro acesso

Entre com `DEV_ADMIN_EMAIL` e `DEV_ADMIN_PASSWORD`. **Não há tela de onboarding:** ela não pede autenticação, e num endereço público quem chegasse primeiro viraria super admin. Por isso o web roda `rails instance:bootstrap_admin` depois do `db:prepare` e antes de o servidor subir, o que cria o super admin e a conta e fecha o onboarding.

- Se as credenciais faltarem ou a senha for fraca, o web não sobe.
- Os dois secrets só valem enquanto não existe super admin. Trocá-los depois **não** muda a senha: troque pela própria aplicação.
- A imagem precisa conter essa task. Um `image_tag` anterior a ela faz o web não subir.
- Os dois valores ficam nas variáveis do serviço, visíveis para quem acessa o Portainer.

## Logs

- **Quando o deploy falha:** o log do workflow mostra só o `docker service ps` de cada serviço. **Os registros da aplicação não vão para o Actions**, porque o repositório é público e eles podem ter telefone e mensagem. Veja no Portainer ou no nó manager.
- **No Portainer:** a stack aparece como "controle limitado", porque foi criada por linha de comando. Dá para ver serviços e logs e reiniciar, mas o YAML não é editado por lá: mudanças vão pelo repositório.
- **No nó manager:**

```sh
docker service ps --no-trunc chatwoot-dev_chatwoot-dev-web
docker service logs --tail 200 chatwoot-dev_chatwoot-dev-web
```

## Variáveis

| Variável | Origem no deploy | Observação |
|---|---|---|
| `CHATWOOT_IMAGE` | workflow | montada a partir de `image_tag` |
| `TRAEFIK_HOST`, `FRONTEND_URL` | fixas no workflow | `chatwoot-dev.tnledu.shop` |
| `SECRET_KEY_BASE` | `DEV_SECRET_KEY_BASE` | obrigatória |
| `POSTGRES_PASSWORD` | `DEV_POSTGRES_PASSWORD` | obrigatória |
| `BOOTSTRAP_ADMIN_EMAIL`, `BOOTSTRAP_ADMIN_PASSWORD` | `DEV_ADMIN_EMAIL`, `DEV_ADMIN_PASSWORD` | obrigatórias, só no web |
| `POSTGRES_DB`, `POSTGRES_USER` | padrão do compose | `chatwoot_dev` |
| `RAILS_ENV` | padrão do compose | `production` |
| `MAILER_SENDER_EMAIL`, `SMTP_*` | não exportadas | vazio = sem envio de e-mail |
| `AI_SUGGESTION_SERVICE_URL`, `AI_SUGGESTION_SERVICE_API_KEY` | não exportadas | vazio desliga a sugestão de IA |

O `docker stack deploy` substitui `${VAR}` a partir do ambiente do shell, não de um arquivo `.env`. Para ligar SMTP ou IA, é preciso exportar as variáveis no passo de deploy do workflow (segredos sempre como secrets do GitHub).

Sem SMTP, convite e recuperação de senha não enviam e-mail: os jobs de e-mail falham e aparecem como erro/retry no Sidekiq, o que é esperado.

## Diferenças em relação à produção

- Armazenamento local (volume `chatwoot-dev-storage`), sem bucket: o desenvolvimento **nunca** usa o bucket da produção.
- Sem login pelo tnl-auth.
- SMTP e IA opcionais.
- Postgres e Redis próprios. O Postgres é fixo em `pgvector/pgvector:pg16`: trocar a versão maior com o volume já criado quebra o banco.
- `ENABLE_ACCOUNT_SEEDING=true`.
- Limites de memória e menos concorrência.

## Recursos

Cada serviço tem limite de memória (a VPS não tem swap, estourar a memória derruba a produção). Não remover os limites.

| Serviço | Limite | Reserva |
|---|---|---|
| `chatwoot-dev-postgres` | 512M | 256M |
| `chatwoot-dev-redis` | 128M | 64M |
| `chatwoot-dev-web` | 1G | 512M |
| `chatwoot-dev-worker` | 768M | 384M |

Concorrência reduzida: `WEB_CONCURRENCY=0`, `RAILS_MAX_THREADS=3`, `SIDEKIQ_CONCURRENCY=3`. Se o web passar de 1G de forma estável, registre e discuta antes de aumentar o limite; se faltar memória, reduza primeiro o worker.

## Remover a stack (manual)

O workflow nunca remove nada. No nó manager:

```sh
docker stack rm chatwoot-dev
```

Os volumes continuam e são reaproveitados no próximo deploy. Para zerar o ambiente (apaga banco, Redis e anexos), remova também estes três, e só estes (nunca volumes `chatwoot-next*`, que são da produção):

```sh
docker volume rm \
  chatwoot-dev_chatwoot-dev-postgres-data \
  chatwoot-dev_chatwoot-dev-redis-data \
  chatwoot-dev_chatwoot-dev-storage
```

## WhatsApp

Só um **número de teste**, numa instância separada da Evolution, apontando para a URL do desenvolvimento. **Os números reais dos projetos nunca são conectados a este ambiente.** Isso é feito fora do compose.
