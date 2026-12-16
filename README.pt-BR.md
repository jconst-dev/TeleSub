# TeleSub

*[Read in English](README.md)*

TeleSub é uma plataforma de demonstração para gestão de TV por assinatura:
clientes, catálogo versionado (planos, pacotes e serviços adicionais),
contratos, faturamento mensal, faturas, pagamentos simulados, descontos,
notificações, auditoria e relatórios. É composta por uma API Rails, uma
interface Next.js e o PostgreSQL como única dependência com estado.

> **Não serve para cobrança real.** Os pagamentos são simulados. Os PDFs
> gerados são faturas de demonstração, sem código de barras, sem dados
> bancários e sem valor fiscal.

## Origem

O TeleSub começou como desafio técnico de um processo seletivo: uma API
Rails (`tv_subscription`) e um front-end Next.js (`tv-por-assinatura`). Este
repositório continua esse trabalho de forma independente, como versão
1.0.0. **Não** é a versão entregue no processo seletivo e não contém código,
dados ou credenciais de nenhum empregador. Os commits originais estão
preservados no histórico. O front-end foi importado para `frontend/` a
partir do arquivo do repositório original.

## Funcionalidades

- **Perfis:** administrador, atendente e cliente, com política de acesso
  no servidor para cada ação. O cliente vê apenas os próprios contratos,
  faturas e notificações.
- **Catálogo:** planos, pacotes e serviços adicionais, com preços versionados
  por vigência e composição de pacote versionada. Itens em uso são
  arquivados, não excluídos.
- **Contratos:** exatamente um plano ou um pacote, mais extras distintos.
  O extra já incluído no pacote nunca é cobrado duas vezes. O preço fica
  registrado na assinatura. Trocas de plano valem no próximo ciclo ou, pela
  equipe, imediatamente com pró-rata; há suspensão, reativação e
  cancelamento.
- **Faturamento:** calendário mensal por dia-âncora, cobrança antecipada,
  pró-rata diário, descontos (percentual ou fixo, com vigência), faturas
  imutáveis e verificação de atraso.
- **Pagamentos:** provedor simulado com chave de idempotência. Restrições no
  banco impedem cobrança dupla.
- **Rotinas em segundo plano:** faturamento a cada hora (uma execução
  interrompida é concluída pela seguinte), atraso às 02:00 e manutenção às
  03:30 (Solid Queue), com tela de jobs com falha e métricas operacionais.
- **Relatórios:** MRR, recebimentos, churn, inadimplência, faturas por
  status, planos e pacotes mais contratados, e evolução da base. PDF da
  fatura.
- **Auditoria:** registro imutável de toda ação sensível.
- **Segurança:** sessões no servidor, token CSRF, CSP com nonce por
  requisição, limites de taxa que não são burlados com `X-Forwarded-For`
  forjado e verificação de perfil em todo endpoint. Veja
  [segurança](docs/security.md).
- **Acessibilidade:** WCAG 2.1 A/AA verificado com axe em todas as páginas,
  navegação por teclado e formulários rotulados. Veja
  [acessibilidade](docs/accessibility.md).
- **Migração do legado:** converte no próprio banco o esquema do desafio,
  com verificação prévia e relatório de conciliação.

## Telas

| Painel | Nova assinatura | Fatura |
|---|---|---|
| ![Painel](docs/screenshots/dashboard.png) | ![Nova assinatura](docs/screenshots/new-subscription.png) | ![Fatura](docs/screenshots/invoice.png) |
| **Assinaturas** | **Relatórios** | **Celular** |
| ![Assinaturas](docs/screenshots/subscriptions.png) | ![Relatórios](docs/screenshots/reports.png) | ![Celular](docs/screenshots/mobile-dashboard.png) |

## Arquitetura

```mermaid
flowchart LR
  B[Navegador] -->|HTTPS pelo seu proxy| W[web: Next.js 16<br/>UI + proxy /api]
  W -->|HTTP, rede interna| A[backend: API Rails 8.1<br/>Pundit, serviços]
  J[worker: Solid Queue<br/>faturamento, atraso, manutenção] --> D
  A --> D[(PostgreSQL 17<br/>dados, fila, cache)]
  M[migrate: db:prepare único] --> D
```

| Camada | Tecnologias |
|---|---|
| API | Ruby 3.4.13, Rails 8.1 (api_only), Pundit, Prawn, Solid Queue, Solid Cache |
| Banco | PostgreSQL 17, `db/structure.sql` com restrições e triggers |
| Interface | Next.js 16, React 19, MUI 7, TypeScript, tipos gerados do OpenAPI |
| Testes | Minitest + SimpleCov, Vitest, Playwright, k6 |

A documentação técnica fica em `docs/` e está em inglês:
[arquitetura](docs/architecture.md) · [domínio e calendário
financeiro](docs/domain.md) · [API](docs/api.md)
([OpenAPI](docs/openapi.yaml)) · [ADRs](docs/adr).

## Início rápido (Docker Compose)

Requisitos: Git, Docker Engine 24+ com Compose v2, e OpenSSL (para gerar os
segredos).

```sh
git clone <url-do-repositorio> telesub && cd telesub
cp .env.example .env
# Substitua os valores CHANGE_ME, por exemplo:
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 24)/" .env
sed -i "s/^SECRET_KEY_BASE=.*/SECRET_KEY_BASE=$(openssl rand -hex 64)/" .env

scripts/start.sh                     # constrói as imagens e espera todos os serviços ficarem saudáveis
docker compose run --rm backend ./bin/rails telesub:create_admin
```

O comando pede o e-mail, o nome e a senha (12 caracteres ou mais). Para
automatizar, passe `-e ADMIN_EMAIL=… -e ADMIN_NAME=… -e ADMIN_PASSWORD=…`
ao `docker compose run`. Acesse <http://localhost:3000> e entre com o
administrador criado. Não existe senha padrão.

Para carregar dados fictícios de demonstração (clientes, contratos, faturas
e as contas `admin@telesub.example.test`,
`atendimento@telesub.example.test` e `cliente@telesub.example.test`, todas
com a senha `DEMO_PASSWORD`):

```sh
docker compose run --rm -e ALLOW_DEMO_SEED=1 -e DEMO_PASSWORD='escolha-uma-senha' \
  backend ./bin/rails telesub:demo_seed
```

| URL | O quê |
|---|---|
| <http://localhost:3000> | Aplicação |
| <http://localhost:3000/api/v1/health/ready> | Prontidão (banco e migrations) |
| <http://localhost:8025> | Mailpit, só com `docker compose --profile mail up -d` e `SMTP_ADDRESS=mailpit` |

Para parar, rode `scripts/stop.sh`. Os dados continuam no volume `pgdata`.

## Execução sem Docker

É preciso ter Ruby 3.4.13, PostgreSQL 17 e Node.js 22. Veja
[docs/development.md](docs/development.md):

```sh
bundle install && bin/rails db:prepare && bin/rails telesub:create_admin
bin/rails server            # API em :5000
bin/jobs                    # worker
cd frontend && npm ci && BACKEND_URL=http://localhost:5000 npm run dev   # interface em :3000
```

## Testes

```sh
bin/rails test                       # backend (COVERAGE=1 para SimpleCov)
bin/rubocop && bin/brakeman -q && bundle exec bundle-audit check --update
cd frontend && npm run lint && npm run typecheck && npm run test:coverage && npm run check:api && npm run build
E2E_BASE_URL=http://localhost:3000 E2E_PASSWORD=<senha demo> npm run test:e2e   # inclui as verificações de CSP e axe
```

Cobertura mínima: 90% dos ramos de `app/` no backend e 80% de todo o
frontend (`src/`, páginas incluídas). A CI (`.github/workflows/ci.yml`) roda
os jobs de backend, frontend e ponta a ponta, as auditorias de segurança e
uma verificação da migração do legado.

## Operação

- **Backup e restauração:** `scripts/backup.sh`,
  `scripts/verify-restore.sh <arquivo>` e
  `scripts/restore.sh <arquivo> <banco>`.
- **HTTPS, configuração, logs, monitoramento e atualização:** veja
  [docs/operations.md](docs/operations.md).
- **Segurança e privacidade:** veja [docs/security.md](docs/security.md).
- **Método e resultados de desempenho:** veja
  [docs/performance.md](docs/performance.md).
- **Migração de um banco do desafio original:** veja
  [docs/migration.md](docs/migration.md).

## Solução de problemas

| Problema | Solução |
|---|---|
| `scripts/start.sh` falha em `migrate` | Rode `docker compose logs migrate` e confira o `.env` |
| A página abre, mas a API responde 403 | Inclua o nome do host em `APP_HOSTS` |
| A sessão cai logo após o login | `SESSION_COOKIE_SECURE=true` exige HTTPS |
| A porta 3000 está ocupada | Defina `WEB_PORT` no `.env` |

## Limitações

- Os pagamentos são simulados. Não há nota fiscal nem integração bancária.
- A interface está somente em português, e a moeda é somente BRL.
- O TLS precisa vir de um proxy reverso.
- Um único host de API. A capacidade medida e o dimensionamento recomendado
  estão em [desempenho](docs/performance.md); não há configuração de escala
  horizontal.
- Não há MFA nem recuperação de senha por e-mail; as contas são criadas por
  um administrador.
- A CSP permite apenas *atributos* de estilo inline (veja
  [segurança](docs/security.md#known-limitations)).
- O [roadmap](docs/roadmap.md) lista o que ficou de fora.

## Contribuição

Veja o [CONTRIBUTING.md](CONTRIBUTING.md). Vulnerabilidades devem ser
relatadas em privado, como descrito no [SECURITY.md](SECURITY.md).

## Autoria e licença

Autor original: **itsuki-ALMA**. Veja o histórico Git e o
[CHANGELOG.md](CHANGELOG.md).

**Licença: não definida.** O README original citava MIT, mas nenhum arquivo
de licença foi incluído. Como o projeto nasceu de um processo seletivo, a
licença depende de decisão do titular. Até lá, nenhuma licença é concedida.
Os componentes de terceiros mantêm as próprias licenças: veja
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
