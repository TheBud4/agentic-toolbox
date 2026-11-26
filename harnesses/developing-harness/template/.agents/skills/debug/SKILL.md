---
name: debug
description: >-
  Protocolo de debugging sistemático orientado à causa raiz: reproduzir com
  evidência, isolar causa raiz, travar teste RED e só então corrigir. Use quando
  o usuário rodar /debug ou relatar um bug, erro ou falha inesperada.
---

# /debug — debugging sistemático

Proibido chutar correção antes de provar a causa raiz e travar um teste que reproduz o bug.

## Passos (ordem obrigatória)

1. **Registrar (se ainda não houver issue):** no Modo Rápido, abra 1 issue enxuta (`bug`, `.harness/templates/issue.md`) antes de editar código.
2. **Reproduzir com evidência:**
   - Rode o comando mínimo que dispara o erro (`> .harness/logs/debug.log 2>&1`).
   - Leia o erro exato (`tail -n 50 .harness/logs/debug.log`). Sem reprodução, não edite código de produção.
3. **Isolar a causa raiz:**
   - Rastreie dados e chamadas no código até a origem real (nunca trate apenas o sintoma).
   - **Circuit Breaker:** se 3 hipóteses consecutivas falharem em explicar o erro, **pare** e reporte ao usuário (*evidência · 3 hipóteses descartadas · próximo diagnóstico sugerido*).
4. **Teste Travado (RED):**
   - Crie branch `fix/<id>-<slug>`.
   - Escreva (ou acione `test-writer`) o teste mínimo que reproduz o bug e falha **exatamente** pelo erro investigado.
   - Trave o arquivo: `.harness/bin/travar-testes.sh <id> <arquivo>`.
5. **Corrigir e verificar:**
   - Aplique a menor correção cirúrgica na causa raiz.
   - Rode a suíte completa (`> .harness/logs/test.log 2>&1`) e reporte números reais.
   - Se o erro for recorrente ou armadilha da stack, adicione 1 bullet curto em `## Armadilhas` no `.harness/memory.md`.
6. **Revisar e entregar:** siga as Fases 5 e 6 (`/work`: `reviewer` → PR enxuto → merge humano → handoff).
