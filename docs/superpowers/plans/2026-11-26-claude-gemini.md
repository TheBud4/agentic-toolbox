# Claude planeja, Gemini executa — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** O `subagent-routing` manda os níveis configurados para modelos Gemini via `agy`, num subagente ponte em background, com worktree isolado, verificação re-rodada e escalonamento.

**Architecture:** Motor bash `bin/gemini-run` (testado com um `agy` falso) faz todo o trabalho com o `agy` e devolve JSON. O mod decide provedor e modo, reescreve a chamada `Agent` para o tipo ponte `subagent-routing:gemini` (Haiku/low), cuja única ferramenta é `mcp__subagent-routing__gemini_run`, respondida pelo próprio mod chamando o motor via `$.process.spawn`.

**Tech Stack:** bash + jq + git (motor); TypeScript na API de mods do Claude Code (`claude-code`, `claude-code/testing`); `agy` (Antigravity CLI).

**Spec:** `docs/superpowers/specs/2026-11-26-claude-gemini-design.md`

## Global Constraints

- Tudo em pt-BR; textos que o usuário vê (toasts, `/route`) em português.
- Modelos Gemini permitidos: `gemini-4-hydrogen-{low,medium,high,xhigh}`, `gemini-4-neon-{low,medium,high,xhigh}`, `gemini-4-carbon-{low,medium,high}`. Recusar sempre: qualquer `*flash*` ("família em descontinuação"), `gemini-4-argon-*`, `gpt-oss-*` ("sai do Antigravity em 30/11/2026").
- Tabela padrão: `leve` → `gemini-4-hydrogen-medium`; `medio` → `gemini-4-hydrogen-high`; `pesado` → `gemini-4-neon-high`; `maximo` → Claude `opus`/`max`.
- `#claude`: `leve` → `haiku`/`high`, `medio` → `sonnet`/`high`, `pesado` → `opus`/`high`. Revisão (`#revisao`): `gemini-4-neon-xhigh`, modo `leitura`.
- Escalonamento: cadeia padrão após o modelo do nível = `[gemini-4-neon-high]`; 1º modelo até 2 tentativas, os seguintes 1; esgotou → `escalar: true`. Falha de cota/login/`agy` ausente escala direto.
- Timeouts: 20 min por execução do `agy`, 60 min pela cadeia.
- `geminiAgents` padrão: `general-purpose`, `Explore`, `Plan` (`subagent_type` ausente = `general-purpose`).
- Nunca `--dangerously-skip-permissions`, nunca `command(*)`, nunca escrita fora do worktree.
- Regras do `plugins/claude-mods/CLAUDE.md`: `$` não atravessa import (lógica pura em arquivos irmãos, chamadas a `$` no `register.ts`); carregar o skill `plugin-authoring` antes de mexer no mod; mudar a spec do roteamento junto com o comportamento.
- Commits em pt-BR, Conventional Commits, `git add` seletivo, sem `Co-Authored-By`.

## Review Focus

1. Árvore suja com arquivo **apagado** ou **binário** alterado → o worktree reproduz o estado exato (teste na Task 3).
2. `verificar` com aspas, pipe ou `--` (`npm test -- --grep "a b" | tail -5`) chega intacto do prompt ao `bash -c` do motor (testes nas Tasks 3 e 5).
3. Repositório que não ignora `.worktrees/` → o motor acrescenta `.worktrees/` ao `.git/info/exclude`; o `git status` da raiz continua limpo (teste na Task 3).
4. Texto da tarefa com "verificar:" em prosa → só a linha exata `` verificar: `<cmd>` `` (início de linha, crases) é extraída (teste na Task 5).
5. `agy` ausente, sem login ou motor ausente → o Claude recebe JSON com `escalar: true` e motivo claro, nunca um erro solto (testes nas Tasks 2 e 6).

---

### Task 1: Spike do `agy` (portão)

**Files:**
- Create: `docs/superpowers/specs/2026-11-26-agy-spike.md`

**Interfaces:**
- Produces: as respostas que as Tasks 2–4 usam: caminho `jq` do resultado estruturado no `--output-format json`; formato aceito pelo `--json-schema` (arquivo ou string); nomes das regras de permissão de leitura/escrita e se aceitam glob de diretório; semântica de `command(<alvo>)` (prefixo, exato, curinga); efeito do `cwd` (o workspace é o cwd?); código de saída e texto de stderr para cota esgotada e para sem login (o que der para observar sem esgotar a cota).

- [ ] **Step 1:** Num repo descartável no scratchpad, rodar chamadas mínimas com `gemini-4-hydrogen-low` (a mais barata): leitura com `--mode plan`; edição de um arquivo com `--mode accept-edits` e regra de escrita restrita a uma pasta; tentativa de editar fora dela; `command(echo ok)` e `command(echo)` contra `echo ok` e `echo outro`; `--output-format json` com e sem `--json-schema`. Nunca usar `--dangerously-skip-permissions`.
- [ ] **Step 2:** Registrar cada comando, a saída relevante (sem segredos) e a conclusão no arquivo de notas.
- [ ] **Step 3: Portão.** Se não houver forma de restringir a escrita ao worktree, ou `command()` não permitir o comando de verificação: **parar e voltar ao usuário** com as notas e as duas saídas da spec (decisão 4). Sem resposta dele, não seguir para a Task 3.
- [ ] **Step 4:** Commit: `git add docs/superpowers/specs/2026-11-26-agy-spike.md && git commit -m "docs: spike do agy para o roteamento Gemini"`

### Task 2: Motor — contrato, leitura, falhas

**Files:**
- Create: `plugins/claude-mods/subagent-routing/bin/gemini-run`, `plugins/claude-mods/subagent-routing/bin/gemini-run.schema.json`
- Create: `plugins/claude-mods/subagent-routing/tests/fake-agy` (fixture executável), `plugins/claude-mods/subagent-routing/tests/gemini-run.test.sh`
- Modify: `scripts/test-all.sh` (etapa `subagent-routing: motor gemini-run`; acrescentar `bin/gemini-run` e `tests/*.sh` do mod à lista `scripts_shell`)

**Interfaces:**
- Consumes: notas da Task 1.
- Produces: CLI `gemini-run --modelo <id> --modo escrita|leitura [--verificar <cmd>] [--raiz <dir>] [--escalar <id>[,<id>…]] [--revisao] [--timeout-execucao <s>] [--timeout-total <s>]`, tarefa no stdin. Sai 2 com uso errado; nos demais casos sai 0 e imprime **um** objeto JSON com: `modelo`, `modo`, `status` (`concluido`|`bloqueado`|`falhou`|`sem_verificacao`), `motivo`, `resumo`, `arquivos` (array), `diffstat`, `worktree`, `branch`, `commit`, `verificacao` (`{cmd, exit, ultimas_linhas}` ou `null`), `relato_gemini` (objeto ou `null`), `duvidas` (array), `escalar` (bool), `tentativas` (array de `{modelo, status}`).
- Env de teste: `GEMINI_RUN_AGY` (binário do `agy`, padrão `agy`), `GEMINI_RUN_TS` (carimbo fixo de tempo).
- `fake-agy`: grava os argumentos em `$FAKE_AGY_LOG`; comportamento por `FAKE_AGY_MODO` = `ok`|`edita`|`falha-verif`|`cota`|`sem-login`|`dorme`; saída no formato observado na Task 1.

- [ ] **Step 1: Testes que falham** em `tests/gemini-run.test.sh` (estilo de `harnesses/*/tests/hooks.test.sh`: `pass/fail`, `assert_eq`, `TMP` com `trap`, `HOME` isolado, resumo `Resultado: X/Y`):
  - `modelo excluído é recusado` → `--modelo gemini-3.8-flash-high` sai 0 com `status=falhou`, `motivo` contém `descontinuação`, `escalar=false`; `gemini-4-argon-high` → `motivo` contém `30/11/2026`.
  - `uso errado sai 2` → sem `--modelo`.
  - `leitura roda na raiz com --mode plan` → log do fake tem `--mode plan`, `--model gemini-4-hydrogen-medium`, `--output-format json`; JSON `status=concluido`, `worktree=null`, `resumo` igual ao texto do fake.
  - `revisao libera git diff/log/show` → com `--revisao`, o `--settings` do log contém as três regras de comando; sem `--revisao`, nenhuma regra de comando.
  - `agy ausente escala` → `GEMINI_RUN_AGY=/nao/existe` → `status=falhou`, `escalar=true`, `motivo` contém `agy`.
  - `sem login e cota escalam sem nova tentativa` → `FAKE_AGY_MODO=sem-login|cota` → `escalar=true`, `tentativas` com 1 item.
- [ ] **Step 2:** Rodar `bash plugins/claude-mods/subagent-routing/tests/gemini-run.test.sh` → FAIL (motor inexistente).
- [ ] **Step 3:** Implementar o motor com essas funções no próprio script: `validar_modelo <id>`, `montar_settings <modo> <raiz-ou-worktree> <verificar> <revisao>` (JSON via `jq -n`, regras com os nomes da Task 1), `rodar_agy <modelo> <modo> <cwd> <tarefa>` (com `timeout` e `--print-timeout`), `classificar_falha <exit> <stderr>` (`cota`|`login`|`outra`), `extrair_relato` (caminho `jq` da Task 1), `emitir_json`. Schema do `agy` em `gemini-run.schema.json`: `status`, `resumo`, `arquivos`, `comandos` (`[{cmd, resultado}]`), `duvidas`.
- [ ] **Step 4:** Rodar o teste → PASS. `scripts/test-all.sh --harness` não muda; `scripts/test-all.sh` → `tudo verde`.
- [ ] **Step 5:** Commit: `feat(subagent-routing): motor gemini-run (leitura, revisão e falhas)`.

### Task 3: Motor — modo escrita

**Files:**
- Modify: `plugins/claude-mods/subagent-routing/bin/gemini-run`, `.../tests/gemini-run.test.sh`, `.../tests/fake-agy`

**Interfaces:**
- Consumes: CLI e JSON da Task 2.
- Produces: no modo `escrita`, worktree `<raiz>/.worktrees/gemini-<slug>-<ts>` e branch `gemini/<slug>-<ts>` (`slug` = primeira linha da tarefa em minúsculas ASCII, não alfanumérico → `-`, máximo 30 caracteres; `ts` = `GEMINI_RUN_TS` ou `date +%Y%m%d%H%M%S`).

- [ ] **Step 1: Testes que falham:**
  - `escrita cria worktree com o estado sujo` → repo com 1 arquivo modificado, 1 apagado, 1 binário alterado e 1 não rastreado; após rodar, o worktree tem os quatro iguais à raiz (compare com `cmp`/ausência), e a raiz não mudou.
  - `.worktrees ignorado` → repo sem regra para `.worktrees/`; depois, `git -C raiz status --porcelain` não lista `.worktrees`, e `.git/info/exclude` contém `.worktrees/`.
  - `settings restringe ao worktree` → `--settings` do log tem as regras de escrita só no caminho do worktree e `command(<verificar>)`; nada com `*` sozinho.
  - `verificação passa → commit` → `FAKE_AGY_MODO=edita`, `--verificar 'test -f alterado.txt'` → `status=concluido`, `commit` não vazio, `git -C worktree log -1 --format=%B` começa com `gemini: ` e não contém `Co-Authored-By`; `arquivos` = `["alterado.txt"]`; `diffstat` não vazio.
  - `verificar com aspas e pipe` → `--verificar 'printf "%s\n" "a b" | grep -q "a b"'` → `verificacao.exit=0`.
  - `sem verificar não commita` → sem `--verificar` → `status=sem_verificacao`, `commit=null`.
- [ ] **Step 2:** Rodar → FAIL nesses casos.
- [ ] **Step 3:** Implementar `preparar_worktree <raiz> <slug> <ts>` (worktree a partir do `HEAD`; `git diff HEAD --binary | git apply`; copiar `git ls-files -o --exclude-standard`; garantir `.worktrees/` no `.git/info/exclude`), `verificar <worktree> <cmd>` (`bash -c` com timeout, últimas 20 linhas), `commitar <worktree> <resumo>` (`git add --` dos arquivos de `git status --porcelain`; mensagem `gemini: <resumo>`), e o `diffstat` contra o ponto de partida.
- [ ] **Step 4:** Rodar → PASS; `scripts/test-all.sh` → `tudo verde`.
- [ ] **Step 5:** Commit: `feat(subagent-routing): gemini-run em worktree isolado com verificação e commit`.

### Task 4: Motor — escalonamento e timeouts

**Files:**
- Modify: `plugins/claude-mods/subagent-routing/bin/gemini-run`, `.../tests/gemini-run.test.sh`, `.../tests/fake-agy`

**Interfaces:**
- Consumes: Tasks 2–3.
- Produces: `--escalar <ids>`; mesma tentativa reaproveita o worktree e recebe na tarefa as `ultimas_linhas` da falha; troca de modelo volta o worktree ao estado inicial (snapshot) antes de rodar; `tentativas` registra cada execução.

- [ ] **Step 1: Testes que falham:**
  - `1º modelo tenta 2 vezes, o seguinte 1` → `FAKE_AGY_MODO=falha-verif`, `--escalar gemini-4-neon-high` → `tentativas` = `[hydrogen falhou, hydrogen falhou, neon falhou]`, `escalar=true`.
  - `2ª tentativa recebe a falha` → o stdin da 2ª chamada no log do fake contém as últimas linhas da verificação.
  - `troca de modelo parte do snapshot` → arquivo criado pelo Hydrogen não existe quando o Neon começa (o fake grava `ls` do cwd no log).
  - `timeout por execução` → `FAKE_AGY_MODO=dorme`, `--timeout-execucao 2` → `status=falhou`, `motivo` contém `tempo`, `escalar=true`, termina em menos de 10 s.
  - `timeout da cadeia` → `--timeout-total 3` com duas tentativas de 2 s → para antes da 3ª.
- [ ] **Step 2:** Rodar → FAIL.
- [ ] **Step 3:** Implementar o laço de tentativas em `executar_cadeia` (contagem por modelo: 2 para o primeiro, 1 para os demais; `SECONDS` para o total; `classificar_falha` `cota`/`login` interrompe e escala).
- [ ] **Step 4:** Rodar → PASS; `scripts/test-all.sh` → `tudo verde`.
- [ ] **Step 5:** Commit: `feat(subagent-routing): gemini-run escala entre modelos e respeita timeouts`.

### Task 5: Mod — config, alvos Gemini, tags da delegação e `/route`

**Files:**
- Modify: `plugins/claude-mods/subagent-routing/types/index.d.ts`, `hooks/tiers.ts`, `hooks/command.ts`, `hooks/policy.ts`, `hooks/stats.ts`
- Create: `plugins/claude-mods/subagent-routing/hooks/delegation.ts`, `tests/delegation.test.ts`
- Test: `tests/config.test.ts`, `tests/decide.test.ts`, `tests/command.test.ts`, `tests/policy-stats.test.ts`

**Interfaces:**
- Produces (tipos em `types/index.d.ts`):
  - `GeminiModel` (união das ids permitidas), `ClaudeTarget = { provider?: 'claude'; model: RouteModel; effort: RouteEffort }`, `GeminiTarget = { provider: 'gemini'; model: GeminiModel }`, `RouteTarget = ClaudeTarget | GeminiTarget`.
- `RouteConfig` ganha: `claudeFallback: Record<Exclude<RouteTier, 'maximo'>, ClaudeTarget>`, `geminiAgents: string[]`, `escalation: GeminiModel[]`, `reviewModel: GeminiModel`, `timeouts: { perRunMs: number; chainMs: number }` (padrões da Global Constraints; `perRunMs` 1200000, `chainMs` 3600000).
- `tiers.ts`: `GEMINI_MODELS`, `excludedReason(model: string): string | null`, `isGeminiTarget(t: RouteTarget): t is GeminiTarget`; `parseTarget(spec)` aceita `modelo/effort` (Claude) ou id Gemini; `mergeConfig` aceita alvos sem `provider` como Claude e valida os campos novos (inválido → padrão + `isRepaired`).
- `delegation.ts`: `parseDelegation(prompt: string): { prompt: string; forceClaude: boolean; review: boolean; verify: string | null }` — remove `#claude` e `#revisao` (palavra inteira) e a linha `` verificar: `<cmd>` ``; e `geminiCall(input: DecideInput, decision: RouteDecision, parsed, config, turnReview: boolean): GeminiCall | null` com `GeminiCall = { model: GeminiModel; mode: 'escrita' | 'leitura'; verify: string | null; escalation: GeminiModel[]; review: boolean; originalType: string }`, e `bridgeHeader(call: GeminiCall): string` (bloco `<gemini-run>…</gemini-run>` com uma chave por linha).
- Regras de `geminiCall`: `null` se `decision.kind !== 'route'`, se `parsed.forceClaude`, ou se o tipo não está em `geminiAgents`; revisão (`parsed.review || turnReview`) → `reviewModel`, `leitura`; senão, alvo do nível precisa ser Gemini; `mode = editsFiles(...) ? 'escrita' : 'leitura'`; `escalation` só no modo `escrita`.
- `command.ts`: `set <nível> <alvo>` (recusa excluídos com `excludedReason`); `gemini add|rm <agente>` (lista `geminiAgents`); `escalar <id>[,<id>]`; `show` mostra provedor por nível, `geminiAgents`, cadeia e modelo de revisão.
- `policy.ts`: linhas de nível com provedor; parágrafos da spec (resultado em JSON, worktree/branch para revisar antes de integrar, `` verificar: `<cmd>` `` em toda delegação de escrita, `#claude` só após `escalar: true` ou quando só o Claude serve, `#revisao` para segunda opinião).
- `stats.ts`: `lastRouteOf` com alvo Gemini usa `effort: '-'`; `toastText` acrescenta ` · #claude` quando forçado.

- [ ] **Step 1: Testes que falham:**
  - `config padrão segue a tabela` → `DEFAULT_CONFIG.tiers.medio` igual a `{ provider: 'gemini', model: 'gemini-4-hydrogen-high' }`; `maximo` igual a `{ model: 'opus', effort: 'max' }`.
  - `config antiga continua valendo` → `mergeConfig({ tiers: { leve: { model: 'haiku', effort: 'low' } } })` mantém o alvo Claude, `isRepaired=false`.
  - `/route set recusa excluídos` → `set medio gemini-3.8-flash-high` → texto contém `descontinuação`, sem `config`; `set leve gemini-4-argon-low` → contém `30/11`.
  - `parseDelegation` → ``"Corrija o login.\nverificar: `npm test -- --grep \"a b\" | tail -5`"`` → `verify` igual a `npm test -- --grep "a b" | tail -5`, `prompt` sem a linha; `"verificar: se o usuário existe"` em prosa → `verify=null`; `"#claude implemente X"` → `forceClaude=true`, prompt `implemente X`.
  - `geminiCall` → tarefa de escrita em `medio` → `{ model: 'gemini-4-hydrogen-high', mode: 'escrita', escalation: ['gemini-4-neon-high'] }`; `Explore` em `leve` → `leitura`, `escalation: []`; `web-fetch` → `null`; `forceClaude` → `null`; revisão → `gemini-4-neon-xhigh`, `leitura`.
  - `política cita verificar e #claude` → `policyText(DEFAULT_CONFIG)` contém `` verificar: ` `` e `#claude`.
- [ ] **Step 2:** `claude plugin test subagent-routing` → FAIL nos novos.
- [ ] **Step 3:** Implementar as interfaces acima; com `#claude`, o hook (Task 6) usa `claudeFallback[tier]` como alvo.
- [ ] **Step 4:** `claude plugin test subagent-routing` → PASS (todos); `npx --no-install tsc -p plugins/claude-mods/subagent-routing` sem erro.
- [ ] **Step 5:** Commit: `feat(subagent-routing): alvos Gemini, tags da delegação e /route para o roteamento Gemini`.

### Task 6: Mod — ponte, ferramenta e ligação ao motor

**Files:**
- Modify: `plugins/claude-mods/subagent-routing/hooks/register.ts`, `types/index.d.ts` (atom `turnReview: boolean`)
- Test: `plugins/claude-mods/subagent-routing/tests/register.test.ts`

**Interfaces:**
- Consumes: Task 5 (`parseDelegation`, `geminiCall`, `bridgeHeader`, `claudeFallback`); CLI do motor (Tasks 2–4).
- Produces:
  - `session.start` registra `$.tool.register({ name: 'gemini_run', … , isDeferred: false })` com `inputSchema` `{ modelo, modo, tarefa, verificar?, escalar?: string[], revisao?: boolean }` e `$.agent.register({ name: 'gemini', model: 'haiku', effort: 'low', tools: ['mcp__subagent-routing__gemini_run'], maxTurns: 3, prompt: <ponte> })`. Prompt da ponte: chamar a ferramenta uma vez com os campos do bloco `<gemini-run>` e a tarefa abaixo dele; responder com uma linha de resumo e o JSON recebido, sem mudar nada.
  - `prompt.submit`: `#revisao` do usuário liga `turnReview` (limpo no `turn.complete` do loop principal, como `turnTag`).
  - `tool.call` de `Agent`: chamadas com `subagent_type` começando por `subagent-routing:` passam intactas; senão `parseDelegation` → `decide` → `geminiCall`; com `GeminiCall`, `next({ ...e, subagent_type: 'subagent-routing:gemini', model: 'haiku', effort: 'low', prompt: bridgeHeader(call) + '\n\n' + parsed.prompt })`; com `forceClaude`, `next` com `claudeFallback[tier]`; senão, comportamento atual.
  - `tool.call` de `mcp__subagent-routing__gemini_run`: monta o argv do motor (`${$.plugin.root}/bin/gemini-run`, `--timeout-execucao`/`--timeout-total` da config), roda com `$.process.spawn` (`stdin` = tarefa), responde com o stdout do motor como texto; se o spawn falhar ou o stdout não for JSON, responde com JSON `{ status: 'falhou', motivo, escalar: true }`. Confirmar nos tipos o formato de resposta de uma ferramenta registrada (`ToolCallResult` com `text`) antes de escrever o teste.

- [ ] **Step 1: Testes que falham** (em `register.test.ts`, no estilo dos existentes):
  - `nível Gemini reescreve para a ponte` → `Agent` com prompt de escrita e `model: 'sonnet'` → o `e` que chega ao fundo tem `subagent_type: 'subagent-routing:gemini'`, `model: 'haiku'`, `effort: 'low'` e o prompt começa com `<gemini-run>` e contém `modelo: gemini-4-hydrogen-high`.
  - `#claude vai ao Claude do nível` → prompt `#claude …` com `model: 'sonnet'` → `model: 'sonnet'`, `effort: 'high'`, sem `#claude` no prompt; toast contém `#claude`.
  - `maximo segue no Claude` → `effort: 'max'` → `model: 'opus'`, `effort: 'max'`, sem ponte.
  - `agente especializado fica no Claude` → `subagent_type: 'web-fetch'` → sem ponte.
  - `chamada da ponte não é re-roteada` → `subagent_type: 'subagent-routing:gemini'` → `e` intacto.
  - `ferramenta chama o motor` → fundo responde `process.spawn` com stdout JSON fixo; o resultado da ferramenta é esse JSON; o argv contém `--modelo`, `--modo`, `--verificar` com o comando intacto.
  - `motor ausente vira JSON de escalonamento` → `process.spawn` rejeita → resultado contém `"escalar":true`.
- [ ] **Step 2:** `claude plugin test subagent-routing` → FAIL nos novos.
- [ ] **Step 3:** Implementar no `register.ts` (funções que recebem `$` ficam nele).
- [ ] **Step 4:** `claude plugin test subagent-routing` → PASS; `claude plugin validate subagent-routing` sem erro novo; `tsc` sem erro; `scripts/test-all.sh` → `tudo verde`.
- [ ] **Step 5:** Commit: `feat(subagent-routing): ponte em background para o Gemini e ferramenta gemini_run`.

### Task 7: Documentação e aceitação real

**Files:**
- Modify: `plugins/claude-mods/subagent-routing/README.md`, `plugins/claude-mods/docs/superpowers/specs/2026-10-08-subagent-routing-design.md`, `plugins/claude-mods/CLAUDE.md`, `plugins/claude-mods/README.md`, `catalog.json` (descrição do subagent-routing)

**Interfaces:**
- Consumes: tudo acima.

- [ ] **Step 1:** README do mod: tabela de níveis com provedor, `#claude`, `#revisao`, `` verificar: `<cmd>` ``, `/route set|gemini|escalar`, requisito do `agy` logado, onde ficam os worktrees `gemini/…` e como integrar/limpar.
- [ ] **Step 2:** Spec do roteamento: nova seção "Provedor Gemini" apontando para a spec de 2026-11-26; `CLAUDE.md` dos mods: uma linha sobre o motor e a ponte (e que `bin/gemini-run` tem testes bash próprios no `test-all`).
- [ ] **Step 3:** Aceitação real (custa cota mínima): numa sessão nova do Claude Code com o mod carregado, delegar uma tarefa pequena de escrita num repo descartável com `` verificar: `test -f ok.txt` `` e uma de leitura; conferir o toast, o aviso do subagente em background, o JSON, o worktree/branch e o commit. Registrar o resultado no fim do README do mod ("Verificação real").
- [ ] **Step 4:** `scripts/test-all.sh` → `tudo verde`; commit: `docs(subagent-routing): roteamento Gemini, tags e verificação real`.
