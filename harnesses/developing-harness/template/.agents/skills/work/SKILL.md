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
   - Crie branch curta a partir da `main` atualizada: `feat|fix|chore/<id>-<slug>`. Para tarefas paralelas, use worktree isolado (`git worktree add`).
   - Confirme baseline verde antes de editar.
   - Atualize `.harness/state.json` com tarefa, branch e comando de verificação.
2. **Fase 4a — Teste Travado (se `verificacao: teste-travado`):**
   - Acione `test-writer` na branch/worktree.
   - Confirme falha RED real e que `.harness/locks/testes-travados` foi gravado.
3. **Fase 4b — Implementação:**
   - Acione `implementer` na branch/worktree.
   - Se atingir o **Circuit Breaker (3 falhas seguidas)**, pare e escale ao usuário (*erro · tentativas · hipótese*).
4. **Fase 5 — Revisão independente:**
   - Acione `reviewer` em contexto limpo (ele re-roda os gates e lê o diff inteiro).
   - Se `CORRIGIR`: devolva ao `implementer` (que valida os apontamentos no código antes de aplicar) e re-acione o `reviewer`.
   - O coordenador sempre **re-roda** o comando de verificação antes de avançar.
5. **Fase 6 — Entrega (gate humano):**
   - **Modo `github`:** peça ao usuário liberar o push (`touch .harness/locks/push-liberado`), faça `git push -u origin <branch>` e abra PR com `.harness/templates/pr.md` (`Closes #N`). Aguarde o usuário aprovar e fazer **Squash & Merge** na `main`.
   - **Modo `local`:** apresente resumo e peça aprovação; após OK, faça squash-merge na `main` e marque `[x]` em `.harness/plan.md`.
   - Registre fechamento curto (`.harness/templates/close.md`), limpe worktree (`git worktree unlock` se travado → `git worktree remove`) e apague a branch com `git branch -d`.
   - Peça ao usuário remover `.harness/locks/testes-travados` se ainda ativo.
   - Derive `.harness/handoff.md` de comandos reais do repo (`git status`, `git log`, `git worktree list`, issues) e atualize `.harness/state.json`.
   - Se fechou a última Sub-Issue de um Epic/Slice, indique `/audit`.
