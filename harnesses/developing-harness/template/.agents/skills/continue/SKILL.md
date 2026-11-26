---
name: continue
description: >-
  Retoma a task em andamento ou começa direto a próxima do backlog, depois de um
  /clear. Lê o estado real do repo, para só em bloqueio e segue o fluxo do /work.
  Use quando o usuário rodar /continue.
---

# /continue — retomar ou seguir para a próxima task

O usuário terminou uma task, deu `/clear` e quer seguir. `/continue` é o sinal de ir: decida e comece, sem pedir confirmação. Pare só nos bloqueios abaixo.

## 1. Ler o estado (comandos reais, nunca memória)

- `.harness/state.json` e `.harness/handoff.md` (já injetados pelo `SessionStart`; leia de novo se faltarem).
- `git status --short`, `git branch --show-current` e `git worktree list`.
- Modo `github` (`.agents/rules/projeto.md`): `gh pr list --state open` e as issues abertas do Epic ativo. Modo `local`: `.harness/plan.md`.
- `state.json` ausente ou inválido: siga pelo `handoff.md` e pelo git, e diga numa linha `Estado reconstruído do handoff e do git.`

## 2. Decidir

- **Task em andamento** (`state.json` com `status: em_andamento`, branch existente e ainda não mesclada): retome essa task na fase registrada. Se a branch está num worktree, trabalhe em `.worktrees/<branch>`, não na raiz. Nunca crie uma segunda branch ou worktree para a mesma task (vale também quando o usuário roda `/continue` sem `/clear` antes).
- **Task anterior concluída:** a próxima é a do "Próximo passo" do `handoff.md`. Se ele não nomeia uma task, use o primeiro item pronto do backlog: em `local`, o primeiro `- [ ]` de `## Ativo` e depois de `## Backlog` no `.harness/plan.md`; em `github`, a próxima Sub-Issue aberta do Epic ativo. Respeite dependências e o WIP de `.agents/rules/projeto.md`.
- Backlog com placeholder do template (`<id>`, `<título curto>`) conta como vazio.

## 3. Bloqueios — pare e diga em 1 linha o que falta

| Situação | O que dizer |
| :--- | :--- |
| A próxima depende de um PR ainda aberto | `Bloqueado: #<N> depende do PR #<P>, ainda não mesclado. Mescle e rode /continue.` |
| Trava de testes da task anterior ainda ativa | `Bloqueado: remova a trava da task anterior (rm .harness/locks/testes-travados.d/<id>) e rode /continue.` |
| Mudanças sem commit | `Bloqueado: há mudanças sem commit (<arquivos>). Commite, descarte ou diga o que fazer.` |
| Backlog vazio | `Backlog vazio. Próximo: /spec para uma feature nova ou /plan para uma spec aprovada.` |
| Duas candidatas empatadas | Liste as duas (`#<id> — <título>`) e pergunte qual seguir. |

## 4. Começar

1. Responda com a âncora e uma linha: `Próxima: #<id> — <título> (<peso>, <verificação>). Começando.` (ao retomar: `Retomando: #<id> — <título> (<fase>). Continuando.`).
2. Atualize `.harness/state.json` (tarefa, branch, `fase`, `verificacao`).
3. Siga `.agents/skills/work/SKILL.md`: task nova a partir do passo 1 do "Fluxo por tarefa"; task retomada a partir da fase em que parou.
