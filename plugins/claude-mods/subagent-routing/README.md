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

Tags na delegação (no prompt do `Agent`, removidas antes de executar; só contam na
primeira linha não vazia ou numa linha só delas, nunca no meio do texto nem em bloco
de código): `#claude` manda a tarefa ao Claude do mesmo nível (o aviso mostra
` · #claude`); `#revisao` manda a tarefa ao `gemini-4-neon-xhigh` em modo `leitura`; e
uma linha ``verificar: `<cmd>` `` define o comando que prova a tarefa de escrita (só a
primeira linha `verificar:` vale). Só `general-purpose`, `Explore` e `Plan`
(`geminiAgents`) vão ao Gemini; escrita ou leitura vem dos verbos de escrita ou da
linha `verificar:`, e a cadeia de escalonamento (padrão `gemini-4-neon-high`) só vale
na escrita. Chamada com `isolation` fica no Claude. Modelos recusados sempre: qualquer
Flash (em descontinuação), `gemini-4-argon-*` e `gpt-oss-*` (saem do Antigravity em
30/11/2026). Timeouts padrão: 20 min por execução, 60 min pela cadeia.

Como roda no Gemini: o hook guarda a delegação sob um id e troca a chamada `Agent`
pelo subagente ponte `subagent-routing:gemini` (Haiku, `low`), que chama a ferramenta
`mcp__subagent-routing__gemini_run` uma vez, só com o id; o mod roda `bin/gemini-run`
com a delegação guardada (argv sem shell, o comando de verificação chega intacto) e
devolve o JSON do motor. Id desconhecido (por exemplo, o mod recarregou no meio da
delegação), `agy` ausente, sem login, motor ausente ou saída inválida chegam ao Claude
como JSON com `escalar: true` e o motivo. `#revisao` digitado pelo usuário vale para as
delegações do turno, como as tags de nível, com a mesma regra da primeira linha.

Ordem de decisão: tag no prompt (`#leve`, `#medio`, `#pesado`, `#max`), depois
`/route force`, depois a escolha do modelo principal, depois o classificador Haiku.
Fora a tag e o force, valem `/route eco|boost` e os limites fixos: tarefa que
edita arquivos (verbo de escrita; `add`, `update`, `fix` e outros genéricos só em
posição de comando, como "1. Add tests") fica no mínimo em `medio`; palavra pesada (deadlock, segurança,
arquitetura...) fica no mínimo em `pesado` (em agentes somente leitura, como
`Explore`, no mínimo em `medio`). Uma tag vale só até o fim do turno. Forks não
são roteados.

## Requisitos do provedor Gemini

- `agy` (Antigravity CLI) instalado e com login feito (ver Login, abaixo), rodado ao
  menos uma vez fora do sandbox (ele cria `~/.gemini/antigravity-cli/bin/agentapi`).
- `bwrap` (bubblewrap). Só Linux.
- `jq`, `git` e `timeout` (coreutils), usados pelo motor.
- Modo escrita: a pasta precisa estar num repositório git.

Sem eles a delegação não quebra: o motor devolve JSON com `escalar: true` e o
motivo, e o Claude assume a tarefa. Login ausente ou cota esgotada escalam direto,
sem tentar outro modelo Gemini.

Gemini desligado: se a ponte não registrou ou se `agy`/`bwrap` faltam no início da
sessão, ou se o motor responde cota esgotada, sem login, `agy` ausente ou `bwrap`
ausente, as delegações que iriam ao Gemini vão ao Claude do nível, com um aviso só.
Cota desliga por 1 hora; os outros casos, até o fim da sessão (um reload que encontra
`agy` e `bwrap` religa o que o início desligou).

## Cadeia de modelos e tempos

Depois do modelo do nível, a cadeia tenta `gemini-4-neon-high` (`/route escalar`
muda; `escalar nenhum` desliga). O primeiro modelo tem até 2 tentativas, os demais
1; esgotada a cadeia, o JSON volta com `escalar: true`. Timeouts: 20 min por
execução, 60 min pela cadeia.

## Sandbox

O `agy` roda dentro do `bwrap`, e a verificação da escrita também, com as mesmas montagens. Dentro do sandbox:

- `/tmp` é privado;
- o `$HOME` e o `/run/user/<uid>` ficam escondidos (sem bus do D-Bus, ssh-agent nem gpg-agent);
- o ambiente é limpo: só `PATH`, `HOME`, `USER`, `LOGNAME`, idioma, `TERM`, `TZ` e `SHELL`.

- PIDs e sessão próprios (`--unshare-pid`, `--new-session`): o Gemini não vê os processos do host, o timeout mata
  todos os filhos do `agy` e da verificação, e não há terminal de controle (TIOCSTI).

Do `$HOME` voltam só:

- o repo (o topo do repositório git), somente leitura;
- os dados do `agy` em `~/.gemini` (login, conversas, cache, logs), leitura e escrita; os executáveis e a config dele
  (`bin`, `config`, `antigravity-cli/{bin,builtin,mcp,updater,settings.json}`, `antigravity-ide`, `antigravity`,
  `antigravity-backup`) ficam somente leitura, porque rodam fora do sandbox depois. O `agentapi` que o `agy` reescreve
  a cada comando vai para uma cópia descartável;
- o binário do `agy`;
- as ferramentas `~/.local/bin`, `~/.nvm`, `~/.cargo/bin` e `~/.local/share/uv` (menos `credentials/`), somente
  leitura.

Na escrita, só o worktree é gravável, e o `.git` dele não. Os comandos git do motor rodam fora do sandbox, com estas
travas: presos ao git-dir lido antes do `agy`; sem hooks, fsmonitor nem assinatura; o `.git` do worktree só leitura no
sandbox (se mudar mesmo assim, o motor para); e recusa de repositório aninhado. Depois de cada execução do `agy` e de
cada verificação, se o worktree ganhou um `.git` abaixo da raiz (pasta, arquivo ou symlink, em qualquer caixa), o motor não roda git
nenhum nele e devolve `falhou` com `escalar: true`, mantendo o worktree para inspeção. Sem isso, o `git add -A` desceria
no repositório pelo gitlink, e o git filho leria a config dele (um `filter.<x>.clean`, por exemplo), escrita pelo
Gemini. Repositórios aninhados que já existiam (um clone não rastreado copiado do repo) seguem aceitos, mas ficam
fora de todo `git status`/`add`/`clean` do motor (e, portanto, fora dos commits), e o `.git` deles, se for pasta ou
arquivo, fica só leitura no sandbox. O git do motor também roda com `submodule.recurse=false`. Comandos de shell liberados: `ls`, `find`, `grep`, `rg`, `wc`, `head`, `tail`,
`cat`, `git ls-files`, `git grep`; com `#revisao`, também `git diff`, `git log` e `git show`; e, na escrita, o
comando de `verificar:`.

Login: sem o bus, o `agy` guarda o token em arquivo (`~/.gemini/antigravity-cli/antigravity-oauth-token`). Faça o
login uma vez assim:

```
env -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$(mktemp -d)" agy
```

Limites conhecidos:

- a rede fica aberta, e com ela os sockets abstratos do host;
- o bus de sistema do D-Bus (`/run/dbus/system_bus_socket`) continua alcançável: o resto do `/run` fica visível
  porque o `/etc/resolv.conf` aponta para lá;
- `find -exec` e `rg --pre` funcionam dentro do sandbox;
- o git do motor ainda lê o `.gitattributes` do worktree, que o Gemini escreve, junto com as configs confiáveis (a
  do repo e o `~/.gitconfig`). Qualquer filtro ou driver definido nelas (`filter.<x>`, `diff.<x>`, `merge.<x>`) pode
  ser ligado pelo Gemini a arquivos dele. Um `filter=lfs`, por exemplo, faz o `git-lfs` (binário confiável) rodar no
  host sobre esses arquivos;
- uma verificação que cria um `.git` aninhado é recusada, mesmo que legítima: um `npm ci` com dependência git
  (`node_modules/x/.git`), por exemplo;
- as travas do `~/.gemini` pulam o que for symlink ou ainda não existir quando o motor começa: isso fica gravável;
- os dados do `agy` em `~/.gemini` são graváveis e legíveis, inclusive o token OAuth dele;
- fora do `$HOME` continuam legíveis `/etc`, `/usr`, `/run/media/$USER`, `/mnt`, `/srv` e as homes de outros
  usuários que você puder ler;
- a verificação só acha ferramentas do sistema e das quatro pastas acima: pnpm, bun, go, flutter e `~/bin` ficam
  de fora. O bin do nvm só entra se a versão ativa estiver no `PATH`.

## Worktrees da escrita

Cada tarefa de escrita roda em `<repo>/.worktrees/gemini-<slug>-<timestamp>`, na
branch `gemini/<slug>-<timestamp>` (`.worktrees/` entra em `.git/info/exclude`), no
topo do repositório mesmo que o Claude esteja num subdiretório. O motor commita o
resultado nessa branch; o repo principal não muda.

Com mudanças não commitadas na raiz, o worktree parte delas: o motor as commita
primeiro como "gemini: estado de partida", e esse commit é o `base` do JSON. Nesse
caso, integre só o trabalho do Gemini, nunca o commit de partida (que repetiria o que
já está na sua árvore):

```
git diff <base> <commit> | git apply      # ou: git cherry-pick <base>..<commit>
```

Sem mudanças não commitadas na partida, o `base` é o próprio `HEAD` de onde o worktree
saiu, e `git merge` ou `git cherry-pick <commit>` servem. Depois, limpe:

```
git worktree remove <caminho>
git branch -D <branch>
```

Execução que termina `falhou` sem nenhuma mudança (cota, login, ação negada sem
edição) já remove o worktree e a branch sozinha: o JSON volta com `worktree` nulo e o
`motivo` avisa. Com mudanças, o worktree fica para revisão.

## Modo auto do Claude Code

No modo auto, o classificador recusa uma vez toda chamada `Agent` reescrita pelo mod
("a hook changed this call's input"); basta reemitir a chamada com a entrada já
reescrita. O classificador também às vezes não dá veredito sobre `Edit`. Nenhum dos
dois está sob controle do mod.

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

## Verificação real

Feita em 2026-11-28 e 2026-11-29, na máquina de desenvolvimento, com o `agy` logado.

1. Leitura: a primeira execução voltou `concluido` com `resumo` vazio. O `agy`
   devolve SUCCESS com resposta vazia quando a chamada de Bash do Gemini é negada
   no modo headless. Corrigido: ação negada e saída vazia contam como falha, e o
   `motivo` nomeia a ação.
2. Escrita (`ok.txt`, ``verificar: `test -f ok.txt` ``): na primeira execução o
   `gemini-4-hydrogen-high` falhou duas vezes e o `gemini-4-neon-high` passou. Depois
   das correções, o `hydrogen-high` passou na 1a tentativa, com relato, verificação
   com exit 0 e commit na branch `gemini/…`; a raiz continuou limpa. Worktree e
   branch removidos.
3. Leitura voltou `bloqueado`: o `agy` headless não tem ferramentas de listar nem
   buscar, só Bash. Liberada a lista de comandos de leitura; depois `run_command`
   falhou no `/tmp` somente leitura, o que levou ao `/tmp` privado e ao `$HOME`
   escondido. Última execução: `concluido`, `ls` e `wc -l` rodaram de verdade e a
   resposta veio correta.
4. O toast e o aviso do subagente ponte em background apareceram na sessão.
5. Depois da revisão final (2026-11-29, `gemini-4-hydrogen-medium`): com `~/.gemini`
   travado, a leitura voltou `bloqueado` porque o `agy` reescreve
   `antigravity-cli/bin/agentapi` a cada comando; com a cópia descartável, a leitura
   voltou `concluido` (`ls` e `wc -l` corretos) e a escrita (`ok.txt`) passou na 1ª
   tentativa, com `--unshare-pid`, `--new-session`, `.git` travado e o commit pelo
   git-dir fixo. Worktree e branch removidos.
