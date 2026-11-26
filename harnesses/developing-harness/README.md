# 🛠️ Developing Harness

> **Harness de desenvolvimento com IA (Claude Code e Antigravity).**  
> Escrita enxuta (80% ASD-STE100), pipeline em 6 fases, Teste Travado estilo Karpathy, guardrails reais por hook e `/clear` seguro aos ~40% do contexto.

---

## 🎯 1. Princípios

- **Zero bloat:** baseado em arquivos legíveis, sem banco nem serviço em background.
- **80% ASD-STE100:** frases curtas, voz ativa, condição antes da ação, listas/tabelas e zero filler — no chat, docs, ADRs, issues e PRs. Idioma configurável por projeto.
- **Karpathy + rigor de engenharia:** pensar antes de codar, simplicidade primeiro, mudanças cirúrgicas, Teste Travado (read-only), Circuit Breaker de 3 falhas e debugging sistemático.
- **Segurança no topo:** `SECURITY.md > issue/spec > AGENTS.md > projeto.md > docs/`.
- **Sem compactação:** rode até ~40% do contexto, salve o handoff derivado do repo e dê `/clear`.
- **GitHub opcional:** funciona com GitHub (Issues/Epics/Projects/PRs) ou 100% local (`.harness/plan.md`).

---

## 🔄 2. Pipeline

### Modo Completo (6 fases)

| Fase | Skill / Agente | Saída principal |
| :--- | :--- | :--- |
| **1. Especificação** | `/spec` (+ `/design` se UI) | `docs/specs/`, ADRs em 2 camadas, `docs/incertezas.md`, `MER.dbml`, `docs/design/tokens.md` |
| **2. Planejamento** | `/plan` → `planner` *(read-only)* | Bloqueios/perguntas no topo + decomposição (`leve`/`pesado`), DoR e rascunhos |
| **3. Publicação** | `/plan` → `publisher` *(ensaio → confirmação)* | Varredura `check-secrets.sh` + Epic/Sub-Issues no GitHub ou `.harness/plan.md` |
| **4. Execução** | `/work` → `test-writer` + `implementer` | Branch/worktree isolado, Teste Travado (RED → GREEN), logs em `.harness/logs/` |
| **5. Revisão & Auditoria** | `reviewer` *(contexto limpo)* + `/audit` | Revisão em 2 passos por PR + auditoria arquitetural e destilação para `docs/` no fim do Epic |
| **6. Entrega & Handoff** | `/work` + gate humano | PR enxuto (`Closes #N`), Squash & Merge aprovado pelo usuário, `handoff.md` derivado do repo |

### Modo Rápido (bugfix ou ajuste pequeno)
Pula Epic, `planner` e `/audit`, mas registra **1 issue/tarefa enxuta**, branch curta (`fix|chore/<id>-<slug>`), verificação (ou `/debug` para bugs) e PR/merge. Nenhuma mudança fica sem registro.

---

## 🛡️ 3. Guardrails garantidos por hook

Mesmo script para Claude Code e Antigravity (`--antigravity`).

| Script | Evento | O que faz |
| :--- | :--- | :--- |
| `guard.sh` | `PreToolUse` | Bloqueia mudar a `main`/`master` (commit, merge, rebase…) e dar push para a `main` do remoto sem `main-liberado`, `Co-Authored-By`, `--no-verify`, `git branch -D`, escrita em `.harness/locks/` e em teste travado (por Edit/Write **e** pelo shell, inclusive dentro de worktrees), e mexer em `HARNESS_AGENT`/`core.hooksPath`. |
| `guard-add.sh` | `PreToolUse` | Bloqueia staging cego: `git add -A`, `--all`, `-u`, `.`, `./`, `:/` e `git commit -a` (exige add seletivo). |
| `git-hooks/` | `core.hooksPath` | `reference-transaction`, `commit-msg` e `pre-push` repetem as travas de `main` (local e no remoto) e `Co-Authored-By` dentro do git, onde nenhuma forma de invocação escapa. Valem só com `HARNESS_AGENT=1` (definido no `.claude/settings.json` para o agente); o seu terminal não é afetado. |
| `travar-testes.sh` / `check-locks.sh` | CLI (`test-writer` / `reviewer`) | Trava os testes de uma tarefa com hash (`.harness/locks/testes-travados.d/<id>`) e confere depois se algum mudou, por qualquer meio. |
| `guard-vocab.sh` | `PreToolUse` | Avisa se vocabulário de processo (`spec N`, `CA-NN`, `RF-NN`) vazar para produção, README ou docs públicas. |
| `guard-orcamento.sh` | `PostToolUse` (CC) / `PostInvocation` (AG) | Avisa se `.harness/handoff.md` ultrapassar 50 linhas (alvo: 25). |
| `check-secrets.sh` | CLI (usado por `publisher`/`implementer`/`reviewer`) | Detecta chaves PEM, tokens/JWT, segredos atribuídos e e-mails reais sem imprimir o valor no stderr. |
| `carregar.sh` | `SessionStart` | Injeta `state.json`, `handoff.md`, `~/.harness/perfil.md` (se existir) e as travas de teste ativas (no AG também injeta `memory.md` e `SECURITY.md`). |
| `check-context.sh` | `Stop` | Aos **40%** força 1 turno final para salvar handoff + avisar `/clear` (anti-loop); segundo alerta crítico aos **55%**. Exato no CC (janela de 1M quando o `model` dos settings tem `[1m]`); estimado por bytes no AG. |

---

## ⚡ 4. Comandos e skills

**Skills sob demanda:** `/start` (onboarding), `/spec`, `/design`, `/plan`, `/work`, `/debug`, `/audit` e `/continue` (depois do `/clear`, retoma a task em andamento ou começa direto a próxima; para só se algo bloquear).

**Comandos curtos no chat:**
- `anota: <ideia>` — guarda ideia paralela em `## Depois` no `.harness/plan.md`.
- `salvar` — deriva `.harness/handoff.md` e `.harness/state.json` do repo (pronto para `/clear`).
- `detalha` — libera o limite de 15 linhas na próxima resposta.

**Travas operadas por você no terminal:**
```bash
touch .harness/locks/main-liberado               # libera mudar a main (local e no remoto) por 10 min
rm .harness/locks/testes-travados.d/<id>         # destrava os testes de uma tarefa se a spec estiver errada
```

---

## 📁 5. Estrutura do `template/`

```text
template/
├── AGENTS.md                   # Regras invariantes enxutas (74 linhas)
├── CLAUDE.md                   # Imports e mapa de hooks (Claude Code)
├── SECURITY.md                 # Regras [MUST]/[SHOULD] e checklist de PR
├── .claude/
│   ├── settings.json           # Hooks (PreToolUse, PostToolUse, SessionStart, Stop) e env HARNESS_AGENT=1
│   ├── agents/                 # planner, publisher, test-writer, implementer, reviewer
│   └── skills/                 # Stubs /start, /spec, /design, /plan, /work, /debug, /audit, /continue
├── .agents/
│   ├── hooks.json              # Mesmos hooks com --antigravity (via ../.harness/bin/)
│   ├── rules/projeto.md        # Config do projeto (idioma, modo, WIP, fora de escopo)
│   └── skills/                 # Fonte única das 8 skills (SKILL.md)
└── .harness/
    ├── .gitignore              # Ignora state.json, logs/, locks/ e legado/
    ├── bin/                    # Scripts de hook e segurança (+ lib-shell.sh, travar-testes.sh, check-locks.sh)
    ├── git-hooks/              # reference-transaction, commit-msg, pre-push (core.hooksPath)
    ├── locks/                  # main-liberado e testes-travados.d/ (fora do Git)
    ├── logs/                   # Saídas redirecionadas de testes/builds (fora do Git)
    ├── templates/              # adr.md, inc.md, epic.md, issue.md, pr.md, close.md
    ├── handoff.md              # Snapshot descartável versionado (≤ 25 linhas)
    ├── memory.md               # Stack, comandos, fontes e ## Armadilhas (≤ 60 linhas)
    ├── plan.md                 # Backlog local (sem GitHub) + ## Depois
    └── state.json              # Estado ativo local (fora do Git)
```

---

## 🚀 6. Instalação

**Requisitos:** `jq`, `bash`/coreutils (Linux) e `gh` (só se usar modo GitHub).

1. **Se o projeto já tem configs de IA**, guarde antes de copiar:
   ```bash
   cd ~/caminho/do/projeto
   mkdir -p .harness/legado
   mv CLAUDE.md .harness/legado/CLAUDE.antigo.md
   ```
2. **Copie o template** (`-n` não sobrescreve arquivos existentes):
   ```bash
   cp -an ~/www/agentic-toolbox/harnesses/developing-harness/template/. ~/caminho/do/projeto/
   ```
   *(Preparado também para instalação automática via CLI [`ray`](https://github.com/TheBud4/ray) lendo o [`catalog.json`](../../catalog.json).)*
3. **Ligue os git hooks** (se o projeto não usa Husky, Lefthook ou `core.hooksPath` próprio) e esconda os worktrees do `git status`:
   ```bash
   git config core.hooksPath .harness/git-hooks
   printf '.worktrees/\n' >> .git/info/exclude
   ```
   O `/start` confere isso e pede o que faltar. Sem os git hooks, a trava da `main` fica só no `guard.sh`.
4. **Configure o projeto:** abra o Claude Code ou Antigravity na raiz e rode `/start`.

### Notas rápidas — Antigravity
- O Antigravity lê `AGENTS.md`, `.agents/rules/projeto.md`, `.agents/skills/` e `.agents/hooks.json` nativamente.
- Como `.agents/hooks.json` executa com CWD em `.agents/`, os comandos apontam para `../.harness/bin/*.sh --antigravity`.
- No `check-context.sh`, o percentual no Antigravity é estimado por bytes do transcript contra o campo `Teto de contexto` de `.agents/rules/projeto.md` (`auto` = 200000).
- O Antigravity não define `HARNESS_AGENT`: lá os git hooks não agem e a trava da `main` fica só no `guard.sh`.

---

## 🧪 7. Testes dos hooks

```bash
./harnesses/developing-harness/tests/hooks.test.sh
./harnesses/developing-harness/tests/check-secrets.test.sh
scripts/test-all.sh   # tudo do repositório
```

`check-context.sh`, `carregar.sh` e `guard-orcamento.sh` são comuns aos dois harnesses: a fonte fica em `harnesses/_shared/bin/` e `scripts/sync-shared.sh` copia para o template.
