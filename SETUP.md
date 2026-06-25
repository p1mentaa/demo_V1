# CliTrion — Guia de Setup (MVP)

## Stack
- **PostgreSQL 16** — base de dados fonte de verdade
- **n8n** — motor de automação + AI Agent
- **Evolution API** — gateway WhatsApp Business
- **Nginx** — reverse proxy + website
- **Claude claude-sonnet-4-6** — inteligência artificial (Clara)

---

## 1. Pré-requisitos

- Docker + Docker Compose instalado
- Conta Anthropic (API key) → https://console.anthropic.com
- Número WhatsApp Business (ou número pessoal para testes)
- Domínio apontado para o servidor (ou usar localhost para demo)

---

## 2. Configuração inicial

```bash
# 1. Copiar variáveis de ambiente
cp .env.example .env

# 2. Editar .env com os seus valores reais
# Obrigatório:
#   POSTGRES_PASSWORD=       (password forte)
#   N8N_ENCRYPTION_KEY=      (32 chars hex: openssl rand -hex 32)
#   ANTHROPIC_API_KEY=       (sk-ant-...)
#   EVOLUTION_API_KEY=       (chave para a Evolution API)
#   CLINIC_PHONE=            (telefone da clínica)
#   HUMAN_ESCALATION_PHONE=  (número para receber escaladas)

# 3. Arrancar os serviços
docker compose up -d

# 4. Verificar que tudo está a correr
docker compose ps
docker compose logs -f n8n
```

---

## 3. Configurar n8n

### 3.1 Aceder ao n8n
- Local: http://localhost:5678
- Produção: https://n8n.clitrion.pt

### 3.2 Criar Credentials

Ir a **Settings → Credentials → Add Credential**:

**1. PostgreSQL** (nome EXATO: `CliTrion PostgreSQL`)
```
Host:     postgres
Port:     5432
Database: clitrion
User:     clitrion
Password: [POSTGRES_PASSWORD do .env]
SSL:      Disable
```

**2. Anthropic** (nome EXATO: `CliTrion Anthropic`)
```
API Key: [ANTHROPIC_API_KEY do .env]
```

### 3.3 Importar Workflows

Ir a **Workflows → Import from File** e importar pela seguinte ordem:

```
1. automation/sub_01_patient_upsert.json
2. automation/sub_02_availability_check.json
3. automation/sub_03_book_appointment.json
4. automation/sub_04_cancel_appointment.json
5. automation/sub_05_reschedule_appointment.json
6. automation/sub_06_get_appointments.json
7. automation/05_human_escalation.json
8. automation/01_whatsapp_agent.json
9. automation/02_website_form.json
10. automation/03_reminders.json
11. automation/04_reviews_reactivation.json
12. automation/06_website_api.json
```

**Ativar** todos os workflows após importar (toggle no canto superior direito).

---

## 4. Configurar Evolution API (WhatsApp)

### 4.1 Criar instância

```bash
curl -X POST http://localhost:8080/instance/create \
  -H "apikey: [EVOLUTION_API_KEY]" \
  -H "Content-Type: application/json" \
  -d '{
    "instanceName": "clitrion",
    "token": "[EVOLUTION_API_KEY]",
    "qrcode": true
  }'
```

### 4.2 Ligar WhatsApp (QR Code)

```bash
# Obter QR Code
curl http://localhost:8080/instance/connect/clitrion \
  -H "apikey: [EVOLUTION_API_KEY]"
```

Abrir o link do QR code ou ir a http://localhost:8080/manager
Escanear com o WhatsApp do número da clínica.

### 4.3 Configurar Webhook para n8n

```bash
curl -X POST http://localhost:8080/webhook/set/clitrion \
  -H "apikey: [EVOLUTION_API_KEY]" \
  -H "Content-Type: application/json" \
  -d '{
    "url": "http://n8n:5678/webhook/whatsapp",
    "webhook_by_events": true,
    "webhook_base64": false,
    "events": ["MESSAGES_UPSERT"]
  }'
```

---

## 5. Testar o Sistema

### Teste 1: Formulário Website
1. Abrir http://localhost (ou o domínio)
2. Preencher o formulário com nome, telefone, email, especialidade, data
3. Submeter → deve chegar WhatsApp com horários disponíveis

### Teste 2: WhatsApp AI
1. Enviar "Olá" para o número conectado
2. Clara responde automaticamente
3. Pedir marcação: "Quero marcar uma consulta"
4. Sistema verifica disponibilidade e propõe horários
5. Escolher horário → consulta fica marcada na BD

### Teste 3: Remarcar via WhatsApp
1. Enviar: "Preciso mudar a minha consulta"
2. Clara mostra consultas ativas
3. Escolher nova data/hora
4. Consulta remarcada

### Verificar Base de Dados
```bash
docker exec -it clitrion_postgres psql -U clitrion -d clitrion -c "SELECT * FROM patients;"
docker exec -it clitrion_postgres psql -U clitrion -d clitrion -c "SELECT id, specialty, status, start_at FROM appointments ORDER BY created_at DESC LIMIT 10;"
docker exec -it clitrion_postgres psql -U clitrion -d clitrion -c "SELECT * FROM audit_events ORDER BY created_at DESC LIMIT 20;"
```

---

## 6. Configurar Website (Produção)

Copiar os ficheiros HTML para a pasta `website/`:

```bash
cp index.html website/
cp agendar.html website/
cp -r "brand assets" website/
```

Adicionar no `<head>` do `index.html` e `agendar.html` para produção:
```html
<script>window.CLITRION_N8N_URL = 'https://n8n.clitrion.pt';</script>
```

---

## 7. Estrutura de Ficheiros

```
CliTrion - demo/
├── docker-compose.yml          # Stack completa
├── .env.example                # Variáveis (copiar para .env)
├── database/
│   ├── init.sql                # Schema PostgreSQL
│   ├── functions.sql           # Funções: disponibilidade, upsert, booking
│   └── seed.sql                # Dados iniciais: clínica, médico, horários
├── nginx/
│   └── nginx.conf              # Reverse proxy
├── automation/
│   ├── 01_whatsapp_agent.json  # *** CORE: WhatsApp AI Agent (Clara)
│   ├── 02_website_form.json    # Formulário website → WhatsApp
│   ├── 03_reminders.json       # Lembretes 24h e 1h (cron 15min)
│   ├── 04_reviews_reactivation.json  # Reviews + reativação (diário 20h)
│   ├── 05_human_escalation.json      # Escalar para humano
│   ├── 06_website_api.json     # API REST para agendar.html
│   ├── sub_01_patient_upsert.json    # Sub: criar/atualizar paciente
│   ├── sub_02_availability_check.json # Sub: verificar disponibilidade
│   ├── sub_03_book_appointment.json  # Sub: marcar consulta
│   ├── sub_04_cancel_appointment.json # Sub: cancelar consulta
│   ├── sub_05_reschedule_appointment.json # Sub: remarcar consulta
│   └── sub_06_get_appointments.json  # Sub: listar consultas do paciente
├── index.html                  # Website principal
└── agendar.html                # Página de agendamento direto
```

---

## 8. Fluxos Implementados

### WhatsApp (24/7)
```
Mensagem → Identifica paciente → Cria/carrega conversa
         → Carrega consultas ativas → AI Agent (Clara)
         → Claude analisa + usa tools → Resposta WhatsApp
         → Guarda mensagens → Atualiza contexto
```

### Formulário Website
```
Formulário → Valida → Upsert paciente → Verifica disponibilidade
           → WhatsApp com horários → Paciente responde via WhatsApp
```

### Lembretes (automático)
```
Cada 15min → Consultas nas próximas 25h → WhatsApp lembrete 24h
           → Consultas nas próximas 65min → WhatsApp lembrete 1h
```

### Reviews (diário 20h)
```
Consultas completadas há 2 dias → WhatsApp pedido de review
Pacientes inativos >90 dias → WhatsApp reativação
```

---

## 9. Tradeoffs e O que ficou fora da V1

### Tradeoffs escolhidos
| Decisão | Alternativa | Razão |
|---------|-------------|-------|
| PostgreSQL | Google Sheets | ACID, sem duplicados, funções SQL |
| Evolution API | WhatsApp Business API oficial | Gratuito, self-hosted, sem aprovação Meta |
| Tools via HTTP internal | toolWorkflow nativo | Modular, testável independentemente |
| Contexto em BD | Redis | Menos componentes, persistente |
| Claude claude-sonnet-4-6 | GPT-4 | Melhor PT-PT, raciocínio, ferramentas |

### Fora da V1 (próximos passos)
- [ ] Dashboard operacional (inbox + métricas) — sugestão: Metabase sobre a BD
- [ ] Multi-clínica / multi-médico (SaaS)
- [ ] Integração Google Calendar (sincronização unidirecional, não como fonte verdade)
- [ ] Pagamentos online (Stripe)
- [ ] SMS como fallback (Twilio)
- [ ] Portal do paciente (web app)
- [ ] Relatórios automáticos para gestão
- [ ] Autenticação para staff (n8n access control)
- [ ] RGPD: anonimização de dados antigos
- [ ] Testes automatizados dos workflows
```
