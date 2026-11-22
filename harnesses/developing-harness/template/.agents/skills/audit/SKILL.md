---
name: audit
description: >-
  Auditoria arquitetural enxuta e destilação para docs/ ao fechar um Epic ou
  Slice. Verifica fronteiras, segurança, regressões e atualiza docs/ apenas com
  o estado comprovado no código. Use quando o usuário rodar /audit.
---

# /audit — auditoria arquitetural e destilação para `docs/`

Fecha um Epic ou Slice garantindo saúde arquitetural e documentação sincronizada com o código real.

## Parte 1 — Auditoria arquitetural (evidência real, sem arquivos burocráticos)

1. Rode os gates completos do projeto (`> .harness/logs/audit.log 2>&1`) e confira números reais.
2. Inspecione os módulos alterados no Epic/Slice (`git log`, `git diff`, estrutura de pastas):
   - **Fronteiras e acoplamento:** alguma camada vazou responsabilidade ou criou dependência circular?
   - **Contratos e banco:** API, migrations e `MER.dbml` batem com o código real?
   - **Segurança (`SECURITY.md`):** rode `.harness/bin/check-secrets.sh` e confira auth/IDOR, validação e logs.
   - **Simplicidade:** surgiu duplicação crítica ou código morto?
3. Classifique cada achado em 3 baldes curtos:
   - `Corrigir agora` (gera issue antes de fechar o Epic);
   - `Dívida aceita` (gera issue futura ou nota em ADR);
   - `Preservar` (arquitetura saudável — não refatore sem ganho claro).

## Parte 2 — Destilação para `docs/` (só estado comprovado)

**Regra de ouro:** `docs/` descreve como o sistema **é hoje**. Candidato sem evidência concreta no código **não entra** (reporte a divergência). Escreva sempre como **fato**, sem vocabulário de processo (`spec N`, `CA-NN`, `RF-NN`).

1. Atualize os arquivos de estado que mudaram:
   - `docs/architecture/` (`overview.md`, `MER.dbml`, guias técnicos);
   - `docs/conventions.md` (só convenções permanentes);
   - `docs/design/tokens.md` (se UI mudou);
   - `docs/incertezas.md`: mova `INC` respondidas para 1 linha em `## Histórico`.
2. **Decisões travadas** (`.harness/memory.md` ou novas ADRs): **proponha o texto e aguarde OK** antes de gravar.

## Parte 3 — Encerramento formal (gate humano)

1. Apresente o relatório curto (≤ 20 linhas): números dos gates · achados da auditoria · o que foi destilado para `docs/` · o que foi recusado por falta de evidência · propostas de decisão travada.
2. **Não feche o Epic automaticamente.** Aguarde aprovação do usuário para fechar o Epic (no GitHub ou `.harness/plan.md`) e regenerar `.harness/handoff.md`.
