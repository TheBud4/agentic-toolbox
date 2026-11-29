# subagent-routing

Roteia cada chamada de subagente (`Agent`) para um modelo/effort conforme a
dificuldade da tarefa, e orienta a sessão principal a delegar de forma moderada.

| Nível    | Padrão                     | Para                                                         |
|----------|----------------------------|--------------------------------------------------------------|
| `leve`   | `gemini-4-hydrogen-medium` | busca, leitura, resumo, rodar e relatar                      |
| `medio`  | `gemini-4-hydrogen-high`   | implementação especificada, testes, refatoração local        |
| `pesado` | `gemini-4-neon-high`       | arquitetura, debug difícil, concorrência, segurança, planos  |
| `maximo` | opus / max                 | só por escolha explícita do modelo principal, `#max` ou `/route force` |

Um nível pode apontar para um modelo Gemini (Antigravity) ou para Claude
(`modelo/effort`). O nível continua sendo escolhido como antes (o `model` que o
modelo principal informa, tag, classificador, limites); o provedor vem da tabela.
Com alvo Claude (`#claude`, nível `maximo`, tipo de agente fora de `geminiAgents`),
valem `haiku/high`, `sonnet/high` e `opus/high` para `leve`, `medio` e `pesado`
(`claudeFallback`). Configs salvas sem `provider` continuam valendo como Claude.

Tags na delegação (no prompt do `Agent`, removidas antes de executar):
`#claude` manda a tarefa ao Claude do mesmo nível (o aviso mostra ` · #claude`);
`#revisao` manda a tarefa ao `gemini-4-neon-xhigh` em modo `leitura`; e uma linha
``verificar: `<cmd>` `` define o comando que prova a tarefa de escrita. Só
`general-purpose`, `Explore` e `Plan` (`geminiAgents`) vão ao Gemini; escrita ou
leitura vem dos verbos de escrita, e a cadeia de escalonamento
(padrão `gemini-4-neon-high`) só vale na escrita. Modelos recusados sempre: qualquer
Flash (em descontinuação), `gemini-4-argon-*` e `gpt-oss-*` (saem do Antigravity em
30/11/2026). Timeouts padrão: 20 min por execução, 60 min pela cadeia.

Como roda no Gemini: o hook troca a chamada `Agent` pelo subagente ponte
`subagent-routing:gemini` (Haiku, `low`), que chama a ferramenta
`mcp__subagent-routing__gemini_run` uma vez; o mod roda `bin/gemini-run` (argv sem
shell, o comando de verificação chega intacto) e devolve o JSON do motor. `agy`
ausente, sem login, motor ausente ou saída inválida chegam ao Claude como JSON com
`escalar: true` e o motivo. `#revisao` digitado pelo usuário vale para as delegações
do turno, como as tags de nível.

Ordem de decisão: tag no prompt (`#leve`, `#medio`, `#pesado`, `#max`), depois
`/route force`, depois a escolha do modelo principal, depois o classificador Haiku.
Fora a tag e o force, valem `/route eco|boost` e os limites fixos: tarefa que
edita arquivos (verbo de escrita; `add`, `update`, `fix` e outros genéricos só em
posição de comando, como "1. Add tests") fica no mínimo em `medio`; palavra pesada (deadlock, segurança,
arquitetura...) fica no mínimo em `pesado` (em agentes somente leitura, como
`Explore`, no mínimo em `medio`). Uma tag vale só até o fim do turno. Forks não
são roteados.

## Instalar

```
claude plugin marketplace add ~/www/agentic-toolbox/plugins/claude-mods
claude plugin install subagent-routing@claude-mods
```

## Comandos

`/route` mostra tudo; `/route help` lista os subcomandos (`set`, `gemini`,
`escalar`, `keywords`, `verbs`, `generic`, `readonly`, `classifier`, `force`, `eco`,
`boost`, `reset`, `stats`, `defaults`). `/route set <nível> <alvo>` aceita
`haiku/high` ou um id Gemini; `/route gemini add|rm <agente>` edita os tipos que
vão ao Gemini; `/route escalar <id>[,<id>]` (ou `nenhum`) define a cadeia.

## Desenvolver

```
claude plugin test subagent-routing
claude plugin validate subagent-routing
npx tsc -p subagent-routing   # precisa de .claude-plugin/types/, que o Claude Code escreve ao carregar o mod
```
