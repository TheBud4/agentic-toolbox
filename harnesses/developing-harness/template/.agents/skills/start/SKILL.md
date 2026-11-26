---
name: start
description: >-
  Inicializa o developing-harness em um projeto novo ou existente. Use quando o
  usuário rodar /start ou pedir para configurar, inicializar ou adaptar o
  harness ao repositório atual.
---

# /start — onboarding do projeto

Configura o `developing-harness` neste repositório sem sobrescrever contexto útil existente.

## Passos

1. **Inspecionar o repositório (somente leitura):**
   - Detecte stack e versões reais nos manifestos (`package.json`, `go.mod`, `*.csproj`, `pubspec.yaml`, `pyproject.toml`, `Cargo.toml`, `Makefile`). Nunca chute versão.
   - Detecte comandos reais de `build`, `test`, `lint` e `typecheck`.
   - Verifique Git e GitHub: `git status --short`, `git branch --show-current`, `git remote -v`, `gh auth status` (se `gh` existir).
   - Verifique se existem arquivos em `.harness/legado/` ou docs prévios (`README.md`, `docs/`).
2. **Perguntar em 1 único bloco curto** apenas o que não deu para detectar:
   - Idioma (chat · docs/issues/PRs · código/UI);
   - Modo de tarefas (`github` ou `local`) e entrega (`pr-squash` ou `local-squash`);
   - Áreas fora de escopo (não tocar sem aprovação).
3. **Preencher os arquivos do projeto:**
   - `.agents/rules/projeto.md` — tabela de configuração e regras específicas.
   - `.harness/memory.md` — stack, comandos reais, fontes oficiais com versão e convenções existentes (≤ 60 linhas).
   - `.harness/state.json` — `fase: "pronto"`, `branch` atual e `verificacao.cmd`.
   - `.harness/handoff.md` — snapshot inicial derivado do repo (≤ 25 linhas).
4. **Validar ambiente e hooks:**
   - Confirme que `jq` está instalado (`command -v jq`) e que `.harness/bin/*.sh` e `.harness/git-hooks/*` são executáveis.
   - Git hooks: rode `git config --get core.hooksPath` e procure `.husky/`, `lefthook.yml` ou hooks próprios em `.git/hooks/`. Se não houver nada, peça ao usuário rodar `git config core.hooksPath .harness/git-hooks` (o `guard.sh` não deixa o agente mexer em `core.hooksPath`). Se já houver, não troque: avise que a trava da `main` fica só no `guard.sh` até ele integrar os hooks.
   - Peça ao usuário rodar `printf '.worktrees/\n' >> .git/info/exclude`, para os worktrees paralelos não aparecerem no `git status`.
   - Rode o comando de teste/build base (`> .harness/logs/baseline.log 2>&1`) e reporte o número real.
5. **Fechar (≤ 10 linhas):** mostre o que foi configurado, se o baseline passou e sugira o próximo comando (`/spec` para feature nova ou `/work` no Modo Rápido).
