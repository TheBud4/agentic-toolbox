# Agentic Toolbox

Repositório pessoal para reunir harnesses, plugins, skills, agentes e outras ferramentas criadas para trabalhar com IA.

## Estrutura

```text
agentic-toolbox/
├── catalog.json          # Índice dos itens para consulta/instalação via CLI
├── harnesses/            # Harnesses completos e templates de ambiente (+ _shared/: scripts comuns)
├── plugins/              # Plugins e mods para ferramentas específicas
└── scripts/              # test-all.sh (todas as verificações) e sync-shared.sh
```

Para verificar tudo: `scripts/test-all.sh` (o CI roda a parte de shell em cada PR).

Novas categorias (`skills/`, `agents/`, `prompts/`, etc.) entram na raiz conforme forem criadas, sempre no formato `<categoria>/<nome-em-kebab-case>/` com um `README.md` em português e registro no [`catalog.json`](catalog.json).

## Itens disponíveis

### Harnesses

| Item | Descrição | Ferramentas |
| :--- | :--- | :--- |
| [learning-harness](harnesses/learning-harness/) | Harness de aprendizagem com IA para praticar programação, com ergonomia para TDAH. | Claude Code, Antigravity |
| [developing-harness](harnesses/developing-harness/) | Harness de desenvolvimento com IA: escrita 80% ASD-STE100, pipeline em 6 fases, Teste Travado, guardrails por hook e `/clear` aos 40%. | Claude Code, Antigravity |

### Plugins

| Item | Descrição | Ferramentas |
| :--- | :--- | :--- |
| [claude-mods](plugins/claude-mods/) | Coleção de mods (function hooks): `subagent-routing`, `usage-band` e `cassino`. | Claude Code |

## Licença

Distribuído sob a licença [MIT](LICENSE).
