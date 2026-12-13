# Arquitetura do EduRAG

> Atualizado em 13/12/2026, no commit `b498488` (etapa 10 em andamento, aula 0014 a seguir).
> Referências: [pipeline-plano.md](../pipeline-plano.md), [progresso.md](../progresso.md) e [spec.md](../spec.md).

Este é o documento único da arquitetura: o que existe hoje (**atual**) e aonde a trilha quer chegar (**final**). Os diagramas interativos ficam ao lado:

| Diagrama | Arquivo | Atualização |
| --- | --- | --- |
| Atual | [arquitetura-atual.html](arquitetura-atual.html) (e as imagens do README em [img/](img/)) | **Só quando o Rafael pedir** |
| Final (objetivo) | [arquitetura-final.html](arquitetura-final.html) | Quando o plano mudar |
| Este documento | `ARQUITETURA.md` | **A cada task** que mude a arquitetura |

## Regra de atualização

- **A cada task** que altere componentes, ligações ou camadas, atualize **só este `.md`**: a seção [Arquitetura atual](#arquitetura-atual), a tabela [Onde estamos](#onde-estamos) e o [Registro de mudanças](#registro-de-mudanças).
- **Não regenere** o `arquitetura-atual.html` nem as imagens do README a cada task. Isso acontece só quando o Rafael pedir explicitamente. Até lá, este `.md` é a fonte mais recente, e o HTML pode estar atrás dele.
- Ao regenerar, use as fontes em [fontes/](fontes/) e os comandos de [Como regenerar](#como-regenerar), e anote no registro o commit em que o HTML foi gerado.

---

## Arquitetura atual

![Arquitetura atual do EduRAG](img/arquitetura-atual-estatica-light.svg)

*Imagem gerada no commit `b498488`. Versão interativa, com citações do código e "views" guiadas: [arquitetura-atual.html](arquitetura-atual.html).*

### Camadas da API (arquitetura hexagonal)

As setas do diagrama seguem o caminho da chamada. As dependências de código apontam para dentro: os adapters importam as portas, e o domínio não importa nenhum adapter.

| Grau | Pasta | Papel | Depende de |
| --- | --- | --- | --- |
| 1 | `app/api/` | Rotas FastAPI. Só validam entrada e saída (PDF até `MAX_UPLOAD_MB`, `top_k` de 1 a 10) e convertem erros (502 para os modelos, 404, 413) | `app/domain` via `container.Services` |
| 2 | `app/domain/` | Regras: `QAService` (embedding, busca, limiar `MIN_SCORE`, prompt, detecção de recusa, histórico) e `IngestionService` (PDF → páginas → trechos → embeddings → banco) | só `app/ports` |
| 3 | `app/ports/` | Interfaces `LLMPort`, `EmbeddingsPort` e `DocumentRepository` | nada |
| 4 | `app/adapters/` | `PgDocumentRepository` (SQLAlchemy + pgvector), `OllamaEmbeddings` e `OllamaLLM` (httpx), `ClaudeLLM` (SDK `anthropic`) | `app/ports` e bibliotecas externas |
| raiz | `app/container.py` | *Composition root*: monta os serviços e escolhe o LLM por `LLM_PROVIDER` (`ollama` local ou `claude`) | todas |

### Ligações em tempo de execução

| De | Para | O que passa | Condição |
| --- | --- | --- | --- |
| Navegador | `web` (nginx + React) | HTTP `:8080` | — |
| `web` | `api` | `/api/*` repassado para `:8000` sem o prefixo, timeout de 330 s | — |
| `api` | PostgreSQL 16 + pgvector | SQL; busca por distância de cosseno em `chunks` | — |
| `api` | Ollama 0.12.3 | `/api/embed` (`nomic-embed-text`) | sempre |
| `api` | Ollama 0.12.3 | `/api/generate` (`qwen2.5:3b`) | `LLM_PROVIDER=ollama` |
| `api` | API da Anthropic | HTTPS, `claude-sonnet-5` (único modelo aceito) | `LLM_PROVIDER=claude` |

Tudo roda no Docker Compose, na rede `interna`. Hoje a porta 8000 da API é publicada (para o Swagger), e o Postgres só em `127.0.0.1:5432`.

### Entrega e infraestrutura

| Peça | Estado |
| --- | --- |
| GitHub Actions (`ci.yml`, `security.yml`, `build.yml`) | Ativos e exigidos na `main`: ruff, pytest com Postgres, lint e build do front, gitleaks, Semgrep, Trivy fs, npm audit, build e Trivy das imagens, checagem de não-root |
| GHCR | `edurag-api` e `edurag-front` publicados com a tag do SHA a cada merge na `main` |
| Terraform (`infra/`) | Backend S3 com trava (`use_lockfile`), EC2 `t3.small` AL2023, security group sem entrada (só saída 443), role do SSM e IMDSv2 |
| EC2 | **Provado e destruído** na aula 0013 (túnel do SSM até um nginx de teste). Não roda o EduRAG; nada leva as imagens do GHCR até ele |

## Arquitetura final

Versão interativa: [arquitetura-final.html](arquitetura-final.html). Ela marca cada peça como *inalterada* (já existe), *modificada* ou *adicionada* (falta construir).

O destino da trilha é um ambiente **privado e temporário** na AWS (`us-east-2`), sem nenhuma porta aberta, com entrega contínua e observabilidade, destruído no fim:

- **Acesso:** o Rafael entra só pelo **túnel do SSM**, até a interface (`:8080`) e o Grafana (`:3000`). O security group continua sem regra de entrada.
- **Aplicação no EC2:** `web`, `api`, PostgreSQL + pgvector e Ollama (só `nomic-embed-text`) num `docker-compose.prod.yml` com as imagens do GHCR pela tag do SHA. A API não tem porta publicada e usa `LLM_PROVIDER=claude`.
- **Segredos:** chave `edurag-prod` do Claude e senhas do Postgres e do Grafana no **SSM Parameter Store** (`SecureString`, gravados à mão); o Terraform só dá à role permissão de leitura, sem nenhum valor no *state*.
- **Entrega contínua:** portões de hoje mais o **portão de IaC** (`terraform fmt`/`validate`, `trivy config`) → publicação no GHCR → deploy no EC2 (SSM `SendCommand` ou deploy por *pull*, a decidir na aula 0015, porque o OIDC está bloqueado na conta) → smoke test no `/ready` → rollback automático para a tag anterior.
- **Observabilidade:** `/metrics` na API (latência do LLM e da busca, perguntas por resultado, tokens), Prometheus + node_exporter, Grafana provisionado como código e alertas versionados (API fora do ar, erro, p95 perto do `LLM_TIMEOUT_SECONDS`, gasto do dia), testados com `promtool` na CI, com notificação por e-mail, Telegram ou Discord.
- **Base em Terraform:** dois *states*: `infra/` (destruível a cada sessão) e `infra/conta/` (Budget `edurag-mensal` importado, com `prevent_destroy`).
- **Fim:** evidências guardadas e `terraform destroy` (etapa 15).

Fora do caminho, enquanto o prod for privado: login, cota, CORS e HTTPS público. Depois da trilha: F5 (LLMOps), F6 (Kubernetes), Loki e OpenTelemetry.

## Onde estamos

| Bloco | Etapas | Estado |
| --- | --- | --- |
| A, B, C, D (CI, segurança, GHCR, Claude na nuvem) | 0 a 9 | ✅ Concluídas |
| E: base na AWS | 10 | 🔄 State no S3 (0012) e EC2 sem porta (0013) provados. **Próxima: aula 0014** (Budget em `infra/conta/` e portão de IaC); depois a 0015 (Parameter Store e decisão do deploy) |
| E: deploy contínuo | 11 | ⏳ `docker-compose.prod.yml`, job de deploy, smoke test e rollback |
| F: observabilidade | 12 a 14 | ⏳ `/metrics`, Prometheus + Grafana, alertas |
| G: encerramento | 15 | ⏳ Evidências, revisão do `dependabot.yml` e `terraform destroy` |

**Distância até o objetivo:** a aplicação e a pipeline já estão na forma final. Faltam a ponte GHCR → EC2 (etapa 11), os segredos no Parameter Store, a pilha de observabilidade e o fechamento da porta 8000 no compose de produção.

## Registro de mudanças

| Data | Commit | O que mudou | HTML regenerado? |
| --- | --- | --- | --- |
| 13/12/2026 | `b498488` | Criação deste documento e dos diagramas atual e final | Sim |

## Como regenerar

Só quando o Rafael pedir. As fontes ficam em [fontes/](fontes/): `atual.architecture.json` (com citações fixadas num commit), `final.architecture.json` e `atual.roteiro.json` (o roteiro do SVG animado do README). Antes de regenerar o atual, atualize no JSON o `meta.repository.revision` para o commit novo e confira as faixas de linha citadas.

Com a skill `archify` (precisa de um Chromium; aqui o Brave, via `ARCHIFY_CHROME=/usr/bin/brave`), a partir da raiz do repositório:

```bash
A=~/.claude/skills/archify/bin
# HTML interativo (valida, entrega e confere as citações no navegador)
node $A/archify.mjs finalize architecture docs/arquitetura/fontes/atual.architecture.json \
  docs/arquitetura/arquitetura-atual.html --repo-root . --quality showcase
node $A/archify.mjs finalize architecture docs/arquitetura/fontes/final.architecture.json \
  docs/arquitetura/arquitetura-final.html --quality showcase
# Imagens do README: roteiro animado ("live") e visão geral estática, clara e escura
node $A/archify.mjs story svg docs/arquitetura/arquitetura-atual.html \
  docs/arquitetura/fontes/atual.roteiro.json docs/arquitetura/img/arquitetura-atual.svg --theme both
node $A/export-svg.mjs docs/arquitetura/arquitetura-atual.html docs/arquitetura/img/arquitetura-atual-estatica-light.svg light
node $A/export-svg.mjs docs/arquitetura/arquitetura-atual.html docs/arquitetura/img/arquitetura-atual-estatica-dark.svg dark
```

O `story svg` também grava os quadros `*-still-*.svg`, que não são usados e podem ser apagados. Os recibos `*.json` que o `finalize` deixa ao lado do HTML são só evidência local e não vão para o repositório.
