---
name: work
description: >-
  Orquestra as Fases 4, 5 e 6 (execução em branch/worktree, Teste Travado com
  test-writer, implementação com implementer, revisão independente com reviewer,
  PR e handoff) nos modos Completo e Rápido. Use quando o usuário rodar /work.
---

# /work — execução, revisão e entrega (Fases 4 a 6)

Executa tarefas com isolamento de branch/worktree, verificação real e entrega limpa na `main`.

## Escolha do modo

- **Modo Completo:** selecione no backlog (GitHub ou `.harness/plan.md`) **1 tarefa pesada** OU até **3 tarefas leves** de arquivos disjuntos (`WIP` em `.agents/rules/projeto.md`). Nunca rode duas migrations em paralelo.
- **Modo Rápido (bugfix/ajuste pequeno):** crie primeiro **1 issue/tarefa enxuta** usando `.harness/templates/issue.md` (no GitHub com `gh issue create` ou em `.harness/plan.md`), sem Epic/Planner. Nunca altere sem registro.

## Fluxo por tarefa

1. **Branch/Worktree e baseline:**
   - Crie branch curta a partir da `main` atualizada (`git pull --ff-only` na `main` é permitido): `feat|fix|chore/<id>-<slug>`. Para tarefas paralelas, use worktree isolado: `git worktree add .worktrees/<branch com / trocado por -> -b <branch>`.
   - Confirme baseline verde antes de editar.
   - Atualize `.harness/state.json` com `fase: "execucao"`, tarefa, branch, `verificacao.tipo` (da issue) e `verificacao.cmd`.
2. **Fase 4a — Teste Travado (se `verificacao.tipo` for `teste-travado`):**
   - Acione `test-writer` na branch/worktree.
   - Confirme falha RED real e que `.harness/locks/testes-travados.d/<id>` foi gravado.
3. **Fase 4b — Implementação:**
   - Acione `implementer` na branch/worktree.
   - Se atingir o **Circuit Breaker (3 falhas seguidas)**, pare e escale ao usuário (*erro · tentativas · hipótese*).
4. **Fase 5 — Revisão independente (`fase: "revisao"`):**
   - Acione `reviewer` em contexto limpo (ele re-roda os gates e lê o diff inteiro).
   - Se `CORRIGIR`: devolva ao `implementer` (que valida os apontamentos no código antes de aplicar) e re-acione o `reviewer`.
   - O coordenador sempre **re-roda** o comando de verificação (e `check-locks.sh <id>`, se houver trava) antes de avançar.
5. **Fase 6 — Entrega (gate humano, `fase: "entrega"`):**
   - **Modo `github`:** faça `git push -u origin <branch>` e abra PR com `.harness/templates/pr.md` (`Closes #N`). Aguarde o usuário aprovar e fazer **Squash & Merge** na `main`.
   - **Modo `local`:** apresente resumo e peça aprovação. Após OK, peça ao usuário liberar a `main` (`touch .harness/locks/main-liberado`), faça `git switch main && git merge --squash <branch> && git commit` e marque `[x]` em `.harness/plan.md`.
   - Registre fechamento curto (`.harness/templates/close.md`), limpe worktree (`git worktree unlock` se travado → `git worktree remove`) e apague a branch com `git branch -d`.
   - Peça ao usuário remover a trava da tarefa (`rm .harness/locks/testes-travados.d/<id>`).
   - Derive `.harness/handoff.md` de comandos reais do repo (`git status`, `git log`, `git worktree list`, issues) e volte `.harness/state.json` para `fase: "planejado"` (ou `"pronto"` se o backlog esvaziou), com `tarefa` e `branch` vazios.
   - Se fechou a última Sub-Issue de um Epic/Slice, indique `/audit`.
