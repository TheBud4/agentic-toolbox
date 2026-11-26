---
name: continue
description: >-
  Retoma o passo atual ou avança para o próximo passo do plano, depois de um
  /clear. Lê o estado salvo e apresenta o passo; o código continua sendo do
  aluno. Use quando o usuário rodar /continue.
---

# /continue — retomar ou seguir para o próximo passo

O aluno terminou um passo (ou parou no meio), deu `/clear` e quer seguir. `/continue` é o sinal de ir: decida e apresente, sem pedir confirmação.

**Nunca escreva o código do aluno.** Vale tudo do `AGENTS.md` (regra 1, escada de dicas, teto de 12 linhas).

## 1. Ler

- `.harness/state.json` e `.harness/session.md` (já injetados pelo `SessionStart`; leia de novo se faltarem).
- `.harness/plan.md` e os itens `- [ ]` de `.harness/dividas.md`.
- `state.json` ausente ou inválido: siga pelo `session.md` e pelo `plan.md` (o primeiro Passo `- [ ]`) e diga numa linha `Estado reconstruído do session.md e do plan.md.`

## 2. Decidir

- **Passo em andamento** (`status` diferente de `concluido`): retome. Responda com a âncora, `Carreguei: degrau <n> · <hipótese atual> · <próxima ação>` e **Sua vez:** a próxima ação do `session.md`.
- **Passo concluído:** marque `[x]` no `plan.md`, avance o `state.json` para o próximo Passo `- [ ]` da mesma Tarefa, reinicie o `session.md` com o cabeçalho do novo passo e degrau 0, e apresente o passo no modo Apresentar.
- **Tarefa concluída** (todos os Passos dela com `[x]`, mas o Marco ainda tem Tarefas abertas): marque a Tarefa com `[x]` e vá para o primeiro Passo da próxima Tarefa do mesmo Marco, como acima.
- **Marco concluído:** pare. Diga `Marco <n> concluído.` e siga a regra do `plan.md` (seção 10 do `AGENTS.md`): em tema novo, proponha as próximas Tarefas e Passos e espere a aprovação; nos demais, peça ao aluno para dividir.
- **Plano vazio ou só com placeholder** (`<...>`): sugira `/start`.

## 3. Ao apresentar um passo novo

- Defina a `verificacao` no `state.json` (`tipo`, `cmd`, `criterio`) antes de o aluno codar.
- Se houver dívida de resgate pendente, uma linha: `Dívida: <arquivo> — reescrever sem olhar (opcional)`.
