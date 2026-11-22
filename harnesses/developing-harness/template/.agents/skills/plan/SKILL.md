---
name: plan
description: >-
  Executa as Fases 2 e 3 do pipeline: aciona o subagente planner (read-only),
  apresenta bloqueios e rascunhos ao usuário, roda ensaio do publisher com
  varredura de segredos e publica após confirmação literal. Use quando o usuário
  rodar /plan.
---

# /plan — planejamento e publicação (Fases 2 e 3)

Transforma uma spec aprovada em Epic e Sub-Issues prontos para execução.

## Passos

1. **Conferir entrada:** confirme qual spec/UC será planejada e verifique se não há lacuna bloqueante em `docs/incertezas.md`.
2. **Fase 2 — Chamar `planner` (read-only):**
   - Passe o caminho da spec, ADRs citadas, `docs/incertezas.md`, `.agents/rules/projeto.md` e `.harness/memory.md`.
   - Apresente ao usuário **primeiro** a seção **Bloqueios e Perguntas**, depois a tabela de decomposição/paralelismo e os rascunhos.
   - Se houver bloqueios ou perguntas, resolva com o usuário e atualize `docs/` antes de prosseguir.
3. **Gate humano:** aguarde aprovação explícita do plano.
4. **Fase 3 — Chamar `publisher` em ensaio:**
   - Envie o plano aprovado ao `publisher` (sem a frase de confirmação).
   - O `publisher` faz diagnóstico, roda `.harness/bin/check-secrets.sh` e mostra exatamente o que será criado.
5. **Confirmação literal e publicação:**
   - Peça ao usuário confirmar com: `CONFIRMADO PELO USUÁRIO: publicar`.
   - Só após receber essa confirmação, acione o `publisher` novamente incluindo a frase literal + plano aprovado.
6. **Atualizar estado:**
   - Atualize `.harness/state.json` (`fase: "planejado"`, próximo item) e `.harness/handoff.md` com os números reais criados.
   - Indique o próximo comando: `/work`.
