# Claude planeja, Gemini executa — roteamento de subagentes para o Antigravity

## Intenção

O usuário trabalha com o Claude Code como coordenador e quer que parte da execução vá para modelos
Gemini do Antigravity (`agy`), porque são mais baratos. "Mais barato" no Antigravity é cota: todos os
modelos Gemini dividem um limite de 5 horas e um semanal. O Claude fica com planejamento, revisão e o
nível mais difícil; o Gemini executa o resto. Modelos fortes de outra família dão segunda opinião.

Hoje isso já foi feito à mão nesta sessão (`agy -p` com `--settings` restrito) e funcionou, com três
atritos: permissões (o `agy` headless nega ferramentas sem `permissions.allow`; `--dangerously-skip-
permissions` é bloqueado pelo classificador do Claude Code), contexto passado à mão e rodadas de minutos
que travavam a sessão.

## Metas

1. O Claude delega como sempre (ferramenta `Agent`); o `subagent-routing` decide o nível e, quando o
   nível aponta para o Gemini, a tarefa roda no Gemini sem o Claude mudar o jeito de trabalhar.
2. Tabela padrão (aprovada pelo usuário em 2026-11-26; ele vai testar e ajustar):

   | Nível | Alvo |
   |---|---|
   | `leve` | `gemini-4-hydrogen-medium` |
   | `medio` | `gemini-4-hydrogen-high` |
   | `pesado` | `gemini-4-neon-high` |
   | `maximo` | Claude `opus`/`max` (nativo) |

3. Escalonamento: tarefa de escrita que falha 2 vezes no mesmo modelo sobe: Hydrogen → `gemini-4-neon-high`
   → Claude. *(Substituído pela decisão 7: esgotada a cadeia Gemini, o Claude delega de novo com `#claude`, que vai ao
   Claude do mesmo nível — `claudeFallback`, padrão `sonnet`/`high` no `medio` —, não sempre ao `opus`.)*
4. Execução isolada: tarefa que escreve roda num worktree próprio, com permissão de editar só ali e de rodar
   só o comando de verificação. Tarefa de leitura roda na raiz, só leitura.
5. Entrega estruturada (JSON) e verificação independente: o script re-roda a verificação depois do Gemini;
   o relato do Gemini nunca é aceito sozinho.
6. Background nativo: a sessão principal não fica parada enquanto o Gemini trabalha.
7. Segunda opinião sob demanda: `gemini-4-neon-xhigh` revisa (só leitura) um plano ou diff do Claude.

## Não metas

- O Gemini coordenando o Claude (caminho inverso).
- Estatísticas por provedor e várias tarefas Gemini em paralelo (fica para depois; o desenho não deve
  impedir).
- Funcionar dentro do Antigravity: isto é um mod do Claude Code.

## Anti-metas (falha mesmo se "funcionar")

- Dar ao `agy` permissão ampla (`--dangerously-skip-permissions`, `command(*)`, escrita fora do worktree).
- Integrar mudança do Gemini sem a verificação re-rodada pelo script.
- Rotear para modelo excluído: todos os Flash (o 3.8 Flash está em descontinuação), Gemini 4 Argon,
  GPT-OSS 120B e Claude 4.6 (saem do Antigravity em 2026-11-30). Carbon e Orchestrator ficam fora da tabela
  padrão (o Neon resolve por menos; o Claude já planeja).
- Travar a sessão principal por minutos.

## Restrições

- API de mods do Claude Code (*early access*; tipos em `plugins/claude-mods/<mod>/.claude-plugin/types/`):
  sem Node nem DOM; `$` não atravessa import; `$.process.run` tem teto de 10 minutos (`$.process.spawn` é
  o caminho para mais que isso); um hook de `tool.call` pode reescrever a chamada (`next({ ...e })`) ou
  respondê-la sozinho.
- A ferramenta `Agent` desta versão não tem `run_in_background`: subagentes já rodam em background e avisam
  ao terminar. Seu `model` aceita só `sonnet`/`opus`/`haiku`/`fable`.
- `$.agent.register(AgentSpec)` cria tipos de subagente (modelo Claude, ferramentas permitidas, prompt);
  `$.tool.register(ToolSpec)` cria ferramentas, chamadas pelo modelo como `mcp__<plugin>__<nome>` e
  respondidas pelo próprio mod num hook `tool.call`.
- `agy`: `--model`, `--mode accept-edits|plan`, `--settings '<json>'` (só para a execução),
  `--output-format json`, `--json-schema`, `--print-timeout`, `-p`. Regras de permissão em
  `permissions.allow`, como `read_file(<glob>)`, `list_dir(<glob>)`, `grep_search(<glob>)` e
  `command(<alvo>)`; os nomes das regras de escrita e a semântica de `command(...)` estão **a confirmar no
  spike** (ver abaixo).
- Repositório: tudo em pt-BR; textos que o usuário vê (toasts, `/route`) em português; testes com
  `claude plugin test` e bash; `scripts/test-all.sh` precisa continuar verde.

## Abordagens

| Abordagem | Situação |
|---|---|
| **A. Transparente no `subagent-routing`, motor em script** | **Escolhida** (usuário seguiu a recomendação). Integração "conforme a seleção de subagentes"; roteamento, tags, escalonamento e stats num lugar; o motor bash é testável e usável à mão. |
| B. Ferramenta `Gemini` explícita num mod novo | Descartada: depende do Claude lembrar de usá-la; roteamento em dois lugares. |
| C. Script + skill no harness, via Bash | Descartada: integração só por instrução; pedidos de permissão do Bash; sem roteamento automático. |

## Como funciona (decidido)

### Fluxo

1. O Claude chama `Agent(description, prompt, subagent_type?, …)`.
2. O hook `tool.call` do `subagent-routing` roda o `decide()` atual (tag → force → escolha do principal →
   classificador → eco/boost → limites) e obtém um nível.
3. Se o alvo do nível é Claude, segue como hoje (reescreve `model`/`effort`).
4. Se o alvo é Gemini (tipo em `geminiAgents`, sem `#claude`, sem `isolation`, Gemini não desligado), o hook
   guarda a chamada (modelo Gemini, modo, verificação, cadeia, revisão) e a tarefa sob um id e reescreve a chamada
   para o tipo de subagente **ponte** `subagent-routing:gemini` (modelo `haiku`, effort `low`), com o prompt
   `<gemini-run>\nid: <id>\n</gemini-run>` + a tarefa (só para referência). O modo vem da decisão 2 (verbos de
   escrita ou linha `verificar:`; agentes de `readOnlyAgents` sempre `leitura`), não do tipo do agente.
5. A ponte só pode chamar a ferramenta `mcp__subagent-routing__gemini_run`. Ela repassa só o id, espera o
   resultado e devolve um resumo curto + o JSON do motor como resposta do subagente.
6. O hook `tool.call` da ferramenta `gemini_run` chama o motor `bin/gemini-run` com `$.process.spawn`
   (timeout padrão 20 min, configurável) e responde com o JSON dele.
7. O Claude recebe o aviso de subagente concluído, lê o JSON e decide: integrar, pedir correção ou escalar.

### Motor `bin/gemini-run` (bash, dentro de `plugins/claude-mods/subagent-routing/`)

- Entrada: `--modelo <id> --modo escrita|leitura [--verificar "<cmd>"] [--raiz <dir>] [--escalar <id>[,<id>…]]
  [--revisao] [--timeout-execucao <s>] [--timeout-total <s>]`; a tarefa vem no stdin. Recusa modelo fora da lista permitida (Hydrogen, Neon, Carbon por config;
  nunca Flash/Argon/GPT-OSS).
- Modo `escrita`: cria um worktree em `<raiz>/.worktrees/gemini-<slug>-<timestamp>` numa branch
  `gemini/<slug>-<timestamp>` a partir do `HEAD` atual; roda o `agy` com `cwd` nesse worktree,
  `--mode accept-edits` e `--settings` permitindo ler/listar/buscar e editar só dentro do worktree, e
  `command(<cmd de verificação>)` quando houver.
- Modo `leitura`: roda na raiz, `--mode plan`, só leitura/listagem/busca no repositório.
- Pede saída `--output-format json --json-schema <schema>`, onde o schema exige: `status`
  (`concluido`/`bloqueado`/`falhou`), `resumo`, `arquivos` (lista), `comandos` (cmd + resultado), `duvidas`.
- Depois do `agy`, no modo `escrita`: roda o comando de verificação ele mesmo; se passar, commita no
  worktree (`gemini: <resumo>`, sem trailer de co-autoria, `git add` dos arquivos alterados, sem hooks: ver a
  revisão final); calcula `git diff --stat` contra o ponto de partida.
- Saída (stdout, JSON): `modelo`, `modo`, `status` (`concluido`/`bloqueado`/`falhou`/`sem_verificacao`), `motivo`,
  `resumo`, `arquivos`, `diffstat`, `worktree`, `branch`, `commit`, `base` (commit de partida; com estado sujo, o
  commit "estado de partida": integrar com `git diff <base> <commit> | git apply` ou
  `git cherry-pick <base>..<commit>`, nunca o commit de partida), `verificacao` (`cmd`, `exit`, `ultimas_linhas`),
  `relato_gemini` (o `.structured_output` do `agy`), `duvidas`, `escalar` (bool), `tentativas` (modelo e status de
  cada execução). Só a primeira linha `verificar:` do prompt vale.
- Escalonamento dentro do motor: com `--escalar`, se a verificação falhar 2 vezes no modelo atual (2ª
  tentativa recebe a saída da falha), tenta o próximo da cadeia Gemini; esgotada a cadeia, devolve
  `escalar: true` para o Claude seguir com `opus`.
- Sem `agy` no PATH, sem login ou com cota esgotada: sai com `status: falhou`, motivo claro e `escalar: true`.
- `SUCCESS` do `agy` sem `.structured_output` e sem `.response` não é sucesso (achado no teste real): é o que
  sai quando o Gemini pede uma ferramenta que o modo headless nega (ex.: Bash, em `denied_actions`, que pode vir
  como lista ou como string JSON; stderr "no output produced"). O motor classifica como `negado` (ou `vazio`, sem
  negação), conta a tentativa como `tempo`/`outra` (nova tentativa com a negação no prompt, depois escala) e o
  `motivo` nomeia a ação: "o Gemini tentou usar Bash (command), negado no modo headless; nenhuma saída". Nunca
  `--dangerously-skip-permissions` nem `command(*)`. Na `escrita`, se o worktree mudou, o diff e a verificação
  decidem: passou, fica `concluido` com `resumo` de reserva ("o Gemini não devolveu relato…; veja o diff").
  O prompt diz ao Gemini que o shell é limitado aos comandos de leitura abaixo (qualquer outro é negado), que na
  `escrita` os arquivos se editam com as ferramentas de arquivo e que a verificação é do motor.
- Comandos de leitura liberados (decisão do usuário, 2026-11-28), nos dois modos e sempre, como `command(<prefixo>)`
  no `--settings`: `ls`, `find`, `grep`, `rg`, `wc`, `head`, `tail`, `cat`, `git ls-files`, `git grep` (uma lista só,
  em `COMANDOS_LEITURA`). Motivo: o `agy` headless (`-p`) não expõe `list_dir`/`find_by_name`/`grep_search`; listar e
  buscar só é possível pelo Bash, e sem regra de comando uma tarefa de leitura só abre caminhos já conhecidos e
  termina `bloqueado`. Seguem valendo `git diff`/`git log`/`git show` na `--revisao` e `command(<verificar>)` na
  `escrita`; nunca `command(*)`, prefixo vazio ou `--dangerously-skip-permissions`. Ressalva aceita: o prefixo `find`
  também admite `find -exec` (e `rg --pre`), e os comandos aceitam caminhos absolutos; a contenção é o `bwrap`.
  Com o `$HOME` e o `/run/user/<uid>` escondidos e o ambiente limpo (2026-11-28/29, ver a decisão do portão), o
  Gemini **não** lê o resto do `$HOME` (`~/.ssh`, `~/.config`, tokens), o `/tmp` real, o bus do D-Bus, o ssh-agent,
  o gpg-agent nem os segredos do ambiente. **Lê**: o repo, `~/.gemini` (inclusive o token OAuth do próprio `agy`), as
  pastas de ferramentas montadas (`~/.local/bin`, `~/.nvm`, `~/.cargo/bin`, `~/.local/share/uv`, menos
  `~/.local/share/uv/credentials`) e tudo o que o `--ro-bind / /` deixa fora do `$HOME`: `/etc`, `/usr`,
  `/run/media/$USER`, `/mnt`, `/srv` e as homes de outros usuários que o usuário puder ler. **Grava** só no worktree
  (na `escrita`, menos o `.git` dele) e nos dados do `agy` em `~/.gemini` (executáveis e config dele ficam só leitura,
  ver a revisão final); o `/tmp` e o `$HOME` do sandbox são tmpfs descartados. Seguem possíveis: `find -exec`/`rg --pre` dentro do sandbox, a rede (não
  isolada) e, por ela, os sockets abstratos do host (ex.: o X11 em `@/tmp/.X11-unix/X0`).

### Mod (`subagent-routing`)

- `RouteTarget` passa a aceitar `{ provider: 'claude', model, effort }` ou
  `{ provider: 'gemini', model: '<id agy>' }`. Config salva antiga (sem `provider`) continua válida como
  Claude (migração em `mergeConfig`).
- `/route set <nível> <alvo>` aceita `haiku/high` (Claude) ou `gemini-4-neon-high` (Gemini); recusa modelo
  excluído com mensagem que diz por quê.
- Cadeia de escalonamento configurável (`/route escalar ...`), padrão Hydrogen → Neon high; esgotada, `escalar: true`
  e o Claude delega de novo com `#claude` (Claude do mesmo nível, decisão 7).
- `session.start`: registra a ferramenta `gemini_run` e o tipo `subagent-routing:gemini` e confere `agy` e `bwrap`
  (ver a revisão final: Gemini desligado quando indisponível).
- Política no prompt (`policyText`): explica que alguns níveis rodam no Gemini, que o resultado chega como
  JSON do motor, que mudanças ficam no worktree/branch indicado e devem ser revisadas antes de integrar,
  e o que fazer com `escalar: true` (delegar de novo com `#claude`, que vai ao Claude do mesmo nível, decisão 7), e
  como integrar a partir do `base`.
- Segunda opinião: tag `#revisao` na primeira linha do prompt de uma delegação manda a tarefa ao
  `gemini-4-neon-xhigh` em modo `leitura`; o resultado são achados, não mudanças. (Sem `/route revisao`: decisão 5.)
- Toast/status mostram o provedor (`→ gemini-4-hydrogen-high · "…" · principal`).

### Decisões tomadas depois da revisão do construtor (calls do Claude, para o usuário conferir)

1. **Comando de verificação.** A política ensina o Claude a pôr uma linha `verificar: <cmd>` no prompt de
   toda delegação de escrita (ele conhece o projeto; no developing-harness, vem de `verificacao.cmd` do
   `state.json`). O hook extrai a linha para o cabeçalho e tira do prompt. Sem comando: o Gemini executa,
   o motor **não commita**, devolve `status: sem_verificacao` e o Claude verifica antes de integrar.
   Nada é integrado sem verificação (anti-meta preservada).
2. **Base do worktree e modo.** O worktree parte do `HEAD` **mais o estado sujo**: o motor aplica
   `git diff HEAD` (com binários) e copia os não rastreados (exceto ignorados) para dentro do worktree, como
   foi feito à mão nesta sessão. Branches Gemini ainda não integradas não entram: a política manda o Claude
   integrar antes de delegar algo que dependa delas. O modo vem de `editsFiles()` (verbos de escrita), não do
   tipo do agente: delegação sem verbo de escrita vira `leitura`, mesmo num `general-purpose` (desde a revisão
   final, a linha `verificar:` também torna a delegação de escrita, fora de `readOnlyAgents`).
3. **Quem pode ir para o Gemini.** Lista `geminiAgents` (editável em `/route`), padrão: `general-purpose`,
   `Explore`, `Plan`. Agentes especializados (`web-fetch`, `claude-code-guide`, `codex:*`,
   `statusline-setup`, agentes de plugin, agentes do usuário como `auditor`) ficam no Claude: a ponte não
   repassa as ferramentas, skills e MCP deles.
4. **Se o spike mostrar que o `agy` não confina a escrita** (sem regra de escrita por glob, ou `command()`
   inutilizável): portão de decisão. O plano para depois da Task 1 e volta ao usuário com o que o spike
   mostrou e duas saídas: escrita com `--sandbox` + checagem posterior de que nada fora do worktree mudou,
   ou Gemini só em `leitura`/revisão. Nenhuma das duas é escolhida sem ele.
5. **Segunda opinião.** Só a tag `#revisao`, de uso único: na mensagem do usuário (vale para as delegações
   daquele turno, como as tags de nível) ou na delegação do Claude. Vai ao `gemini-4-neon-xhigh` em
   `leitura`. O objeto da revisão vem no prompt (texto do plano) ou como `revisar: <branch> contra <base>`;
   em `leitura` o motor permite `git diff`, `git log` e `git show`. Sem `/route revisao` (YAGNI).
6. **Escalonamento e cota.** O hook passa `--escalar` em toda tarefa de `escrita`. Timeout de 20 min **por
   execução do `agy`** e 60 min para a cadeia inteira. Tentativas: Hydrogen até 2 (a 2ª recebe a saída da
   falha), Neon high 1; então `escalar: true`. Falha por cota, login ou `agy` ausente não gasta nova
   tentativa: escala direto. Pior caso: 3 execuções do Gemini por tarefa.

7. **O Claude pode forçar o Claude (decisão do usuário: opção A).** Tag `#claude` no prompt de uma
   delegação manda a tarefa ao modelo Claude do mesmo nível (padrão: `leve` → `haiku`/`high`, `medio` →
   `sonnet`/`high`, `pesado` → `opus`/`high`; `maximo` já é Claude). A política restringe o uso a dois casos:
   depois de `escalar: true`, ou quando a tarefa precisa de algo que só o Claude faz (ferramentas, skills ou
   MCP que o `agy` não tem). O toast mostra `#claude` sempre, para o usuário ver abuso. A escolha explícita de
   modelo pelo Claude (`model: opus` etc.) continua só definindo o **nível**; o provedor vem da tabela.
   Tags na delegação são um mecanismo novo: o hook do `tool.call` lê e remove `#claude` e `#revisao` do
   prompt do `Agent`. As tags de nível (`#leve`…`#max`) continuam só do usuário.

### Ligação no mod (Task 6)

- O hook do `Agent` passa intactas as chamadas com `subagent_type` começando por `subagent-routing:`; nas demais,
  `parseDelegation` limpa o prompt **antes** do `decide()` (palavra pesada dentro de `verificar:` não eleva o nível).
- Alvo Gemini e tipo em `geminiAgents` → ponte (`subagent-routing:gemini`, `haiku`/`low`, prompt = `<gemini-run>` + tarefa).
  Alvo Claude, `#claude` ou tipo fora de `geminiAgents` → Claude do nível (`claudeFallback`); com `#claude` ou sem
  Gemini, a linha `verificar:` volta ao fim do prompt para o subagente Claude ainda a ver.
- `#revisao` do usuário liga `turnReview` até o `turn.complete` do loop principal; o toast da revisão mostra o modelo
  de revisão e o motivo `revisão`.
- A ferramenta `gemini_run` é servida no `tool.call` com `$.process.spawn` (argv sem shell, tarefa no stdin). Falha de
  entrada, de spawn, código de saída diferente de 0 ou saída que não é um objeto JSON viram
  `{"status":"falhou","motivo":…,"escalar":true}`.

Correção da revisão final da branch (2026-11-29, mod):
- **`gemini_run` por id.** O hook do `Agent` guarda `{ chamada, tarefa }` num `Map` do módulo sob um id aleatório; o
  cabeçalho da ponte é só `<gemini-run>\nid: <id>\n</gemini-run>` (a tarefa segue abaixo, só para referência) e a
  ferramenta recebe `{ id }`, busca, apaga e roda o motor com a chamada guardada. Id desconhecido ou já usado, ou
  chamada sem `agentId` (fora de um subagente), dão `falhou`/`escalar: true` sem rodar o motor. Nada depende da
  cópia do Haiku. Um hot reload no meio de uma delegação esvazia o `Map`: a ferramenta escala e o Claude delega de
  novo (escolha consciente: `$.state` não valia a complexidade).
- **Tags só na primeira linha.** No prompt do `Agent`, `#claude` e `#revisao` só contam na primeira linha não vazia ou
  numa linha feita só de tags, nunca dentro de bloco de código cercado (```` ``` ```` ou `~~~`); a linha só de tags
  some do prompt. O `#revisao` da mensagem do usuário segue a mesma regra (as tags de nível do usuário não mudam). A
  política diz "na primeira linha".
- **Linha `verificar:` decide escrita.** Fora de `readOnlyAgents`, delegação com `verificar:` vai em `escrita` mesmo
  sem verbo de escrita (antes a linha era descartada e a tarefa ia como `leitura`).
- **`isolation`** (`worktree`/`remote`) pedida pelo Claude: a chamada fica no Claude do nível (a ponte não a honra).
- **Gemini desligado quando indisponível.** `geminiDisabled` em `$.state` (`{ until, motivo, source, isWarned }`,
  contrato em `types/index.d.ts`). O `session.start` liga se o registro da ferramenta ou da ponte falhar ou se
  `command -v agy`/`command -v bwrap` falhar (via `$.process.run`; sem como checar, não liga) e desliga num reload
  que encontra tudo de volta. O `runGemini` liga quando o `motivo` do motor é cota (por 1 h: a janela do
  Antigravity é de 5 h, e uma hora evita insistir sem prender o Claude o resto do dia), login, `agy` ausente ou
  `bwrap` ausente (os três até o fim da sessão). Enquanto ligado, o que iria ao Gemini vai ao Claude do nível
  (`claudeFallback`), com um toast só por desligamento.

### Decisão do portão (usuário, 2026-11-26, depois do spike)

O spike (`2026-11-26-agy-spike.md`) mostrou que o `agy` não confina a escrita sozinho. Escolhida a saída
**`bwrap`**: o motor roda o `agy` (e, na `escrita`, a verificação) dentro de `bwrap --unshare-pid --new-session
--die-with-parent --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs $HOME --tmpfs /run/user/<uid>
[--ro-bind <ferramenta> …] [--tmpfs ~/.local/share/uv/credentials] --bind ~/.gemini ~/.gemini [--ro-bind
~/.gemini/<executável ou config> …] --ro-bind <agy> <agy> --ro-bind <raiz> <raiz> [--bind <worktree> <worktree>
--ro-bind <worktree>/.git <worktree>/.git] --clearenv --setenv … --chdir <dir>` (modo `leitura`: sem nenhum `--bind`
de escrita além dos dados do `agy` em `~/.gemini`). Um argv só (`montar_bwrap`), para o
`agy` e a verificação; os comandos git do motor rodam fora.
Endurecido em 2026-11-28 (decisão do usuário, após os testes reais de aceitação): o `/tmp` privado deixa o
`run_command` do `agy` criar `/tmp/agy-plugin-cli-<n>` (com o `/` só leitura, ele falhava e nenhum comando de leitura
rodava); o tmpfs no `$HOME` esconde o resto da casa, e voltam só `~/.gemini` (login e estado do `agy`), o binário do
`agy` (fica em `~/.local/bin`) e a raiz, só leitura; na `escrita` o worktree é montado gravável por cima da raiz (a
ordem importa). Nenhum outro caminho do `$HOME` foi preciso: o login fica em `~/.gemini`
(`~/.config/antigravity/plugin-secrets.json` só serve a servidores MCP de plugins, que ficam de fora). Caminhos
resolvidos com `realpath`/`pwd -P` (raiz, worktree, `~/.gemini`, `$HOME` e o binário do `agy`, que roda pelo caminho
real). A raiz é montada mesmo fora do `$HOME` (no `/tmp`, o tmpfs a esconderia). Raiz igual ao `$HOME`, que o contém
ou `/`: o motor recusa (`status: falhou`, `escalar: true`), porque devolveria o `$HOME` inteiro.

Correção de 2026-11-29 (revisão + decisão do usuário):
- **`/run/user/<uid>` escondido** (tmpfs, se existir). Lá ficam o bus de sessão do D-Bus, o ssh-agent e o gpg-agent.
  Montagem só leitura não impede `connect()` em socket, e pelo bus um `find -exec systemd-run --user …` criaria um
  processo fora do `bwrap`. O resto do `/run` fica visível, porque o `/etc/resolv.conf` aponta para
  `/run/systemd/resolve`.
- **Ambiente limpo**: `--clearenv` e só `PATH` (filtrado), `HOME`, `USER`, `LOGNAME`, `LANG`, `LANGUAGE`, `LC_*`,
  `TERM`, `TZ` e `SHELL` (se não estiver no `$HOME`). Tokens no ambiente seriam legíveis por
  `cat /proc/self/environ`, que é um comando liberado.
- **Verificação no `bwrap`**, com as mesmas montagens da `escrita`: só o worktree gravável, `$HOME` e runtime
  escondidos, ambiente limpo.
- **Ferramentas do `$HOME`**, montadas só leitura quando existem: `~/.local/bin`, `~/.nvm`, `~/.cargo/bin` e
  `~/.local/share/uv`. O `PATH` do sandbox descarta as entradas do `$HOME` fora delas e acrescenta `~/.local/bin` e
  `~/.cargo/bin`. O bin do nvm entra se a versão ativa já estiver no `PATH` herdado; o motor não resolve o alias.
  Fora disso não há ferramenta do `$HOME`: pnpm, bun, go, flutter, `~/bin` e symlinks de `~/.local/bin` que apontam
  para fora das pastas montadas não funcionam no sandbox. O `uvx` refaz o cache em `~/.cache/uv`, que é tmpfs.
- **Login do `agy` em arquivo.** O `agy` guarda o token OAuth no keyring do desktop (Secret Service, pelo bus). Sem
  bus, ele usa armazenamento em arquivo: `~/.gemini/antigravity-cli/antigravity-oauth-token`, dentro do `~/.gemini`
  já montado, gravável porque o `agy` renova o token. Ele é criado por um login feito sem nenhum bus:
  `env -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$(mktemp -d)" agy`. Só tirar `DBUS_SESSION_BUS_ADDRESS` não
  basta: o cliente cai em `$XDG_RUNTIME_DIR/bus` e grava no keyring. Sem esse login, o motor devolve
  `falhou`/`escalar` com "authentication required".

Correção da revisão final da branch (2026-11-29, motor):
- **Git do motor preso ao git-dir.** O motor lê `git rev-parse --absolute-git-dir` do worktree logo depois de criá-lo
  e todo git posterior roda como `git --git-dir=<esse> --work-tree=<worktree> -c core.hooksPath=/dev/null
  -c core.fsmonitor=false -c commit.gpgsign=false -c tag.gpgsign=false`, com `commit --no-verify`; o git na raiz
  (`worktree add`, `diff`, `ls-files`) leva os mesmos `-c`. Motivo: o git do motor roda fora do sandbox, e um
  `core.hooksPath` relativo (husky, lefthook, o próprio developing-harness) apontaria para hooks que o Gemini edita
  no worktree; um `.git` trocado por `gitdir: ./outro` faria o git ler config plantada (`core.fsmonitor`,
  `filter.*.clean` + `.gitattributes`, `gpg.program`). Duas travas a mais: o `.git` do worktree é montado só leitura
  por cima do worktree gravável e, se mesmo assim mudar, o motor não roda git nenhum nele e devolve `falhou`,
  `escalar: true` ("o arquivo .git do worktree foi alterado…"), mantendo o worktree para inspeção. Hooks do repo do
  usuário também não rodam no commit "estado de partida". Se o git não conseguir indexar o worktree, `falhou` com o
  erro (o motor nunca sai sem JSON).
- **Repositório aninhado recusado** (decisão do usuário, depois de uma fuga reproduzida com o `bwrap` real). Código
  rodando no sandbox (`find -exec`, ou uma verificação cujo código o Gemini escreveu) planta `N/` com índice próprio,
  `filter.evil.clean` no `N/.git/config` e um `.gitattributes`. O `git add -A` do motor desce em `N/` pelo gitlink, e
  o git filho lê a config de `N/`: o `-c core.fsmonitor=false` passa ao filho, mas o filtro não. Agora o motor lista
  os `.git` com profundidade ≥ 2 no worktree (`find -mindepth 2 -iname .git -prune`, sem distinção de caixa por causa
  de exFAT/vfat e ext4 casefold, e sem seguir symlinks; tipo,
  dispositivo:inode e caminho, mais o ctime nos symlinks) logo depois de criá-lo e copiar o estado sujo, antes do
  `agy`. Depois de cada `agy` e de cada verificação, antes de qualquer git no worktree (medir, commit, reset/clean da
  troca de modelo, limpeza), compara com essa lista. Um `.git` novo, sumido ou trocado, ou uma pasta que o `find` não
  lê, dá `falhou`, `escalar: true` ("o worktree ganhou um repositório git aninhado (<caminho>); o motor não roda git
  nele por segurança…"). O worktree fica, e a limpeza automática não roda. Os aninhados de partida (clones não
  rastreados copiados do repo) seguem aceitos. Eles ficam fora de todo `status`/`add`/`clean` do motor, desde o
  commit "estado de partida", por pathspec `:(exclude,literal)<caminho>`: com isso, nenhum git filho entra neles, e
  eles não vão para o índice nem para um commit. O `.git` deles, se for pasta ou arquivo, é montado só leitura. Só o
  ro-bind não bastava: um `.git` symlink ou gitfile para outra pasta do worktree (`store/N.git`) ou um `include.path`
  relativo deixava a config do aninhado gravável, e a revisão reproduziu isso com o `bwrap` real. O `GIT_SEGURO`
  ganhou `-c submodule.recurse=false`, para o reset da troca de modelo não descer em submódulos.
  Não há checagem de gitlinks no índice: ele fica no git-dir sob a raiz, só leitura no sandbox, e só o git do motor o
  muda. O que é garantido: git-dir fixo, sem hooks nem fsmonitor, `.git` só leitura, recusa de aninhado novo e
  aninhados de partida fora do git do motor. Ressalvas: o git do motor ainda lê o `.gitattributes` do Gemini com as
  configs confiáveis (do repo e `~/.gitconfig`), então qualquer filtro ou driver definido nelas pode ser ligado a
  arquivos do Gemini (um `filter=lfs` roda o `git-lfs`, binário confiável, no host); uma verificação que cria `node_modules/x/.git`
  (`npm ci` com dependência git) passa a ser recusada; `GEMINI_TRAVADOS` pula entradas que são symlink ou que ainda
  não existem quando o motor começa.
- **`~/.gemini` com executáveis e config só leitura** (decisão do usuário): `--ro-bind` por cima do bind gravável em
  `bin` (o `agy` do updater), `config` (config, MCP e plugins), `antigravity-cli/bin`, `antigravity-cli/builtin`,
  `antigravity-cli/mcp`, `antigravity-cli/updater`, `antigravity-cli/settings.json`, `antigravity-ide`, `antigravity`
  e `antigravity-backup`, cada um só se existir (symlink não é montado). Tudo isso roda fora do sandbox depois (o
  `agy` chamado à mão, o IDE). Gravável fica o resto: login (`antigravity-oauth-token`), conversas, cache, logs.
  Achado na rodada real: o `agy` reescreve `antigravity-cli/bin/agentapi` (o script que ele injeta no shell) a cada
  comando; com o `bin` travado, todo `run_command` falhava. Em vez de destravar o `bin` (os symlinks dele apontam
  para scripts de plugins que rodam fora), o motor monta por cima só desse arquivo uma cópia descartável
  (`mktemp`, apagada no fim): o `agy` grava nela e o original não muda. Sem `agentapi` no host (o `agy` nunca rodou
  fora do sandbox), os comandos de shell falham no sandbox: rode o `agy` uma vez à mão.
- **`--unshare-pid` e `--new-session`.** O Gemini não vê os processos do host e o timeout, ao matar o `bwrap`, mata
  todos os filhos do `agy` e servidores que a verificação deixou; sem terminal de controle, nada de TIOCSTI.
  O `XDG_RUNTIME_DIR` e o `/run/user/<uid>` viram tmpfs os dois, quando diferem; `~/.local/share/uv/credentials`
  vira tmpfs se existir.
- **Classificação de falhas.** Com exit 0 e `status: SUCCESS`, a resposta do Gemini decide `ok`/`negado`/`vazio`;
  cota e login só se procuram no stderr e no JSON do `agy` sem `response`/`structured_output` (uma resposta que fala
  de "sign in" ou "quota" não é falha). Falha `outra` com `denied_actions` nomeia a ação no `motivo`. Na `leitura`, o
  Gemini relatando `falhou` dá `motivo` e `escalar: true`; `bloqueado` dá `motivo` ("veja duvidas").
- **Raiz.** A raiz é o topo do repo git (`git rev-parse --show-toplevel`) que contém o diretório de onde o motor foi
  chamado: é o que se monta só leitura e a base do worktree. A `leitura` roda (`cwd`, `read_file`) no diretório de
  chamada; a `escrita` e a verificação, na raiz do worktree. Com o `$HOME` versionado (dotfiles), a `leitura` monta só
  o diretório de chamada; a `escrita` recusa. Fora de um repo git, a `escrita` devolve `falhou`/`escalar`.
- **Verificação** limitada a `min(timeout por execução, o que resta do teto da cadeia)`, como o `agy`.
- **Worktree vazio removido.** Execução de `escrita` que termina `falhou` sem nenhuma mudança em relação à base
  (cota, login, ação negada sem edição, tempo sem edição) remove o worktree e a branch (`worktree`, `branch` e `base`
  saem `null`; o `motivo` diz "worktree e branch removidos"). Com mudanças, o worktree fica para o Claude olhar.
- **`GEMINI_RUN_ENV_EXTRA`** só vale com `GEMINI_RUN_AGY` definido (modo de teste).

No `--settings`, `allow` de `read_file`/`write_file` com alvo **diretório** (sem `**`).
Sem camada de `deny`: como `deny` casa por prefixo e vence o `allow`, negar a raiz do repo ou o `$HOME`
bloquearia o próprio worktree; a garantia é o `bwrap`. O worktree fica em `<raiz>/.worktrees/` como previsto. Sem `bwrap` no PATH: o motor não roda o `agy` (`status: falhou`, motivo
pedindo o pacote `bubblewrap`, `escalar: true`). Resultado estruturado lido de `.structured_output`.

### Spike inicial (primeira tarefa do plano)

Confirmar com chamadas reais e pequenas do `agy` (sem gastar cota além do mínimo): formato do
`--output-format json` e do `--json-schema`; nomes das regras de permissão de escrita; semântica de
`command(<alvo>)` (prefixo? exato?); comportamento com `cwd` num worktree; código de saída e mensagem
quando a cota acaba. O desenho do motor se ajusta ao que o spike mostrar.

## Deixado para quem constrói

- Formato exato do cabeçalho entre hook, ponte e motor; nomes internos; layout do JSON além dos campos
  listados.
- Limpeza de worktrees antigos do Gemini (manter os não integrados; remover os já mesclados). *(Em parte feito na
  revisão final: o motor remove sozinho o worktree de uma execução `falhou` sem mudança; os demais o Claude remove
  depois de integrar ou descartar, como a política pede.)*
- Testes: o motor com um `agy` falso no PATH (respostas fixas, edita um arquivo, falha de propósito); o mod
  com `claude-code/testing` (decisão por provedor, reescrita para a ponte, migração de config, `/route`).
