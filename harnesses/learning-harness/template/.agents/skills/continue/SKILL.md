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

## 2. Decidir (nesta ordem)

1. **Plano vazio ou só com placeholder** (`<...>`): sugira `/start` e pare.
2. **Passo em andamento:** o Passo do `state.json` ainda está `- [ ]` no `plan.md` e o `status` não é `concluido`. Retome: âncora, `Carreguei: degrau <n> · <hipótese atual> · <próxima ação>` e **Sua vez:** a próxima ação do `session.md`.
3. **Passo concluído** (`status: concluido`, ou o Passo do `state.json` já está `[x]`):
   - Se o Passo do `state.json` ainda está `- [ ]`, marque `[x]`. Nunca marque outro Passo.
   - O próximo é o **primeiro Passo `- [ ]` do `plan.md`**, em qualquer Tarefa do Marco atual. Marque com `[x]` a Tarefa cujos Passos terminaram.
   - Avance o `state.json` para esse Passo com `status: em_andamento`, reinicie o `session.md` com o cabeçalho do novo passo e degrau 0, e apresente o passo no modo Apresentar.
4. **Próxima Tarefa sem Passos:** em tema novo, proponha os Passos e espere a aprovação; nos demais, peça ao aluno para dividir (regra do `plan.md`, seção 10 do `AGENTS.md`).
5. **Marco concluído** (nenhum `- [ ]` no Marco): pare. Diga `Marco <n> concluído.` e siga a mesma regra: em tema novo, proponha as próximas Tarefas e Passos e espere a aprovação; nos demais, peça ao aluno para dividir.

## 3. Ao apresentar um passo novo

- Defina a `verificacao` no `state.json` (`tipo`, `cmd`, `criterio`) antes de o aluno codar.
- Se houver dívida de resgate pendente, uma linha: `Dívida: <arquivo> — reescrever sem olhar (opcional)`.
