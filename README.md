# Stack de Atendimento Omnichannel — Guia de Setup

## Visão geral

Esta stack compõe três aplicações independentes que se comunicam via uma rede Docker compartilhada:

| Serviço | Porta local | Função |
|---------|-------------|--------|
| **Chatwoot** | `3000` | Omnichannel: inbox unificado para agentes humanos |
| **n8n** | `5678` | Orquestração: lógica de roteamento, automações, bridge WhatsApp |
| **Flowise** | `3100` | Bot conversacional com LLMs: fluxos de IA, handoff para humano |

Cada serviço tem seu próprio `docker-compose.yml` e banco de dados PostgreSQL isolado. Todos se comunicam pela rede externa `stack_shared`.

---

## Pré-requisitos

- Docker Engine 24+ e Docker Compose Plugin
- Mínimo **4 GB de RAM** (8 GB recomendado para rodar as três stacks simultaneamente)
- `openssl` no host para gerar chaves seguras

```bash
docker --version
docker compose version
```

---

## Estrutura de diretórios

```
stack/
├── setup-network.sh       ← execute primeiro, uma única vez
├── README.md
├── chatwoot/
│   ├── docker-compose.yml
│   └── .env
├── n8n/
│   ├── docker-compose.yml
│   └── .env
└── flowise/
    ├── docker-compose.yml
    └── .env
```

---

## Passo 1 — Criar a rede Docker compartilhada

Execute **uma única vez** antes de subir qualquer stack:

```bash
chmod +x setup-network.sh
./setup-network.sh
```

A rede `stack_shared` permite que containers de stacks diferentes se enxerguem pelo nome do serviço.

---

## Passo 2 — Configurar variáveis de ambiente

Edite o arquivo `.env` dentro de cada pasta antes de subir os serviços.

### Gerar chaves seguras

```bash
# SECRET_KEY_BASE do Chatwoot (64 bytes)
openssl rand -hex 64

# N8N_ENCRYPTION_KEY (32 bytes)
openssl rand -hex 32

# FLOWISE_SECRET_KEY (32 bytes)
openssl rand -hex 32
```

### Variáveis obrigatórias

**`chatwoot/.env`**

| Variável | Descrição |
|----------|-----------|
| `SECRET_KEY_BASE` | Chave gerada com `openssl rand -hex 64` |
| `POSTGRES_PASSWORD` | Senha do banco Chatwoot |
| `REDIS_PASSWORD` | Senha do Redis |
| `FRONTEND_URL` | URL pública (ex: `https://chat.seudominio.com.br`) |
| `MAILER_SENDER_EMAIL` | E-mail do remetente para notificações |

**`n8n/.env`**

| Variável | Descrição |
|----------|-----------|
| `POSTGRES_PASSWORD` | Senha do banco n8n (diferente do Chatwoot) |
| `N8N_BASIC_AUTH_USER` | Usuário de acesso ao painel |
| `N8N_BASIC_AUTH_PASSWORD` | Senha de acesso ao painel |
| `N8N_ENCRYPTION_KEY` | Chave gerada com `openssl rand -hex 32` |
| `WEBHOOK_URL` | URL pública do n8n (ex: `https://n8n.seudominio.com.br/`) |

**`flowise/.env`**

| Variável | Descrição |
|----------|-----------|
| `FLOWISE_USERNAME` | Usuário de acesso ao painel |
| `FLOWISE_PASSWORD` | Senha de acesso ao painel |
| `FLOWISE_SECRET_KEY` | Chave gerada com `openssl rand -hex 32` — **não perca essa chave** |
| `POSTGRES_PASSWORD` | Senha do banco Flowise (diferente dos outros) |

> ⚠️ Use **senhas diferentes** para cada banco de dados. As três instâncias PostgreSQL são completamente independentes.

---

## Passo 3 — Subir os serviços

### Chatwoot

```bash
cd chatwoot/

# Primeira vez: preparar o banco de dados (obrigatório)
docker compose run --rm rails bundle exec rails db:chatwoot_prepare

# Subir todos os containers
docker compose up -d

# Verificar
docker compose ps
curl -I http://localhost:3000/api
```

### n8n

```bash
cd ../n8n/
docker compose up -d
docker compose ps
```

### Flowise

```bash
cd ../flowise/
docker compose up -d

# Acompanhar logs de inicialização
docker compose logs -f flowise
```

O Flowise inicializa rapidamente (menos de 30 segundos). Acesse `http://localhost:3100`.

---

## Passo 4 — Setup inicial do Chatwoot

1. Acesse `http://localhost:3000`
2. Clique em **Get Started** e crie a conta de Super Admin
3. No painel de Super Admin (`/super_admin`), crie uma conta para cada empresa cliente:
   - **Accounts → New Account** — cada conta tem agentes, inboxes e dados totalmente isolados

### Conectar WhatsApp (Meta Cloud API direto — sem broker)

Dentro de cada conta de cliente:

1. **Settings → Inboxes → Add Inbox → WhatsApp**
2. Escolha **WhatsApp Cloud** (integração direta com Meta, sem custo de plataforma)
3. Siga o fluxo OAuth com sua conta Meta Business
4. Configure o webhook no Meta Developer Console apontando para `https://seudominio.com.br/webhooks/whatsapp`

---

## Passo 5 — Integrar o Flowise como Agent Bot no Chatwoot

O Chatwoot tem um sistema nativo de **Agent Bots** — quando um bot está conectado a um inbox, as conversas chegam com status `pending` (bot responde). O handoff para humano muda o status para `open`.

### 5.1 — Criar o chatflow no Flowise

1. Acesse `http://localhost:3100`
2. Vá em **Chatflows → Add New**
3. Monte seu fluxo de atendimento com os nós disponíveis:
   - **LLM nodes**: OpenAI ChatGPT, Anthropic Claude, Ollama (local), etc.
   - **Memory**: Buffer Memory, Redis Memory (para manter contexto por sessão)
   - **Tools**: Calculator, Web Browser, APIs customizadas
4. Clique em **Save** e depois em **API Endpoint** para obter a URL do chatflow

A URL terá o formato:
```
http://flowise:3000/api/v1/prediction/{CHATFLOW_ID}
```

### 5.2 — Criar o Agent Bot no Chatwoot

1. No Super Admin do Chatwoot, acesse `/super_admin/agent_bots`
2. **New Agent Bot**:
   - **Name**: Flowise Bot
   - **Outgoing URL**: `http://flowise:3000/api/v1/prediction/{CHATFLOW_ID}`
     > Use o nome do serviço Docker (`flowise`) — os containers estão na mesma rede
3. Anote o **token** gerado

### 5.3 — Conectar o bot a um inbox

1. Em uma conta de cliente, vá em **Settings → Inboxes**
2. Clique em **Settings** do inbox desejado → aba **Configuration**
3. Em **Agent Bot**, selecione o **Flowise Bot** criado
4. Salve

A partir desse momento, mensagens novas chegam com status `pending` e o Chatwoot envia um webhook para o Flowise processar.

### 5.4 — Implementar handoff para humano

No Flowise, use um nó de **HTTP Request** (tool) ou **Custom Tool** para chamar a API do Chatwoot e mudar o status da conversa para `open` quando necessário:

```
PATCH http://rails:3000/api/v1/accounts/{ACCOUNT_ID}/conversations/{CONVERSATION_ID}
Headers:
  api_access_token: {TOKEN_DO_AGENTE}
Body:
  { "status": "open" }
```

Isso transfere o controle ao agente humano e o bot para de responder àquela conversa.

---

## Passo 6 — Integrar n8n como orquestrador

O n8n opera entre os canais (WhatsApp, e-mail) e os serviços, adicionando lógica de negócio que nem o Flowise nem o Chatwoot fazem nativamente.

### Comunicação interna entre containers

Todos os serviços na rede `stack_shared` se chamam pelo nome do serviço Docker:

| De | Para | URL interna |
|----|------|-------------|
| n8n | Chatwoot API | `http://rails:3000/api/v1/...` |
| n8n | Flowise API | `http://flowise:3000/api/v1/prediction/{ID}` |
| Chatwoot webhook | n8n | `http://n8n:5678/webhook/{PATH}` |
| Flowise | n8n (opcional) | `http://n8n:5678/webhook/{PATH}` |

### Exemplos de uso do n8n nessa stack

**Roteamento inteligente por horário:**
```
Mensagem chega no Chatwoot
  → n8n verifica horário
  → Horário comercial: bot Flowise responde (status pending)
  → Fora do horário: resposta automática de ausência + agendamento
```

**Enriquecimento de contexto:**
```
Nova conversa no Chatwoot
  → n8n consulta CRM pelo telefone do cliente
  → Injeta informações como label/nota na conversa via API do Chatwoot
  → Flowise recebe contexto enriquecido no próximo turno
```

**Notificações:**
```
Conversa fica sem resposta por X minutos
  → n8n detecta via polling ou webhook
  → Envia notificação para o Slack/Teams do time de suporte
```

---

## Separar em hosts diferentes (futuro)

A stack foi projetada para essa migração. Quando chegar a hora:

1. Remova `shared_network` dos `docker-compose.yml` de cada serviço
2. Substitua nomes de serviço (`rails`, `flowise`, `n8n`) por domínios ou IPs públicos
3. Configure proxy reverso (Nginx, Caddy ou Traefik) com TLS em cada host
4. Atualize as variáveis `FRONTEND_URL`, `WEBHOOK_URL` e `CORS_ORIGINS`

---

## Operação do dia a dia

### Ver logs em tempo real

```bash
# Chatwoot
cd chatwoot && docker compose logs -f rails sidekiq

# n8n
cd n8n && docker compose logs -f n8n

# Flowise
cd flowise && docker compose logs -f flowise
```

### Parar sem perder dados

```bash
docker compose down          # para e remove containers, mantém volumes
docker compose down -v       # ⚠️ remove volumes também — APAGA DADOS
```

### Atualizar para versão mais recente

```bash
docker compose pull
docker compose up -d

# Chatwoot: execute migrations após atualizar
docker compose run --rm rails bundle exec rails db:chatwoot_prepare
```

### Backup dos bancos de dados

```bash
# Chatwoot
docker exec $(docker compose -f chatwoot/docker-compose.yml ps -q postgres) \
  pg_dump -U chatwoot chatwoot > backup_chatwoot_$(date +%F).sql

# n8n
docker exec $(docker compose -f n8n/docker-compose.yml ps -q postgres) \
  pg_dump -U n8n n8n > backup_n8n_$(date +%F).sql

# Flowise
docker exec $(docker compose -f flowise/docker-compose.yml ps -q postgres) \
  pg_dump -U flowise flowise > backup_flowise_$(date +%F).sql
```

---

## Portas utilizadas

| Serviço | Porta host | Observação |
|---------|-----------|------------|
| Chatwoot (Rails) | `3000` | Apenas localhost — exponha via proxy reverso |
| n8n | `5678` | Apenas localhost |
| Flowise | `3100` | Apenas localhost |
| Chatwoot PostgreSQL | `5432` | Apenas localhost |
| n8n PostgreSQL | `5433` | Apenas localhost |
| Flowise PostgreSQL | `5434` | Apenas localhost |
| Chatwoot Redis | `6379` | Apenas localhost |

> Todas as portas são expostas apenas em `127.0.0.1` (loopback). Para acesso externo, use um proxy reverso com TLS (Nginx, Caddy, Traefik).

---

## Referências

- [Chatwoot Docs — Self-hosted](https://developers.chatwoot.com/self-hosted)
- [Chatwoot Agent Bots](https://www.chatwoot.com/hc/user-guide/articles/1677497472-how-to-use-agent-bots)
- [n8n Docs — Hosting](https://docs.n8n.io/hosting/)
- [Flowise Docs](https://docs.flowiseai.com/)
- [Flowise Environment Variables](https://docs.flowiseai.com/configuration/environment-variables)
- [WhatsApp Cloud API — Meta](https://developers.facebook.com/docs/whatsapp/cloud-api/)
