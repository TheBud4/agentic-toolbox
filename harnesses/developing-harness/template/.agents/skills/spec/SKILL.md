---
name: spec
description: >-
  Conduz a Fase 1 (especificação, ADRs, incertezas e design técnico/dados) com
  diálogo em blocos curtos e trade-offs antes de escrever código. Use quando o
  usuário rodar /spec ou quiser especificar uma nova feature, caso de uso ou
  decisão arquitetural.
---

# /spec — especificação e design técnico (Fase 1)

Define requisitos, decisões e incertezas antes de planejar ou codar.

## Regras

- **Sem código nesta fase.** Não crie código de produção nem altere dependências antes de aprovar a spec.
- **Diálogo em blocos curtos:** pergunte 1 bloco por vez; para decisões relevantes, apresente **2–3 opções com trade-offs** em tabela curta.
- **Zero arquivo paralelo:** nunca escreva em `docs/superpowers/`. Grave direto nos destinos canônicos abaixo.
- **80% ASD-STE100:** frases curtas, voz ativa, listas e tabelas.

## Destinos canônicos

| Conteúdo | Destino único | Template |
| :--- | :--- | :--- |
| Requisitos, fluxos e critérios | `docs/specs/<slug>.md` (ou `docs/casos-de-uso.md` se já existir) | — |
| Decisão e tabela de alternativas | `docs/adr/ADR-NNN-<slug>.md` | `.harness/templates/adr.md` |
| Dúvida sem resposta | `docs/incertezas.md` (só `Aberta` e `Mitigada`) | `.harness/templates/inc.md` |
| Modelo de banco (se houver) | `docs/architecture/MER.dbml` | — |
| Diagrama Mermaid (se ajudar) | Dentro do doc dono do assunto ou `docs/architecture/overview.md` (com legenda nas setas) | — |

## Passos

1. Leia `.agents/rules/projeto.md`, `.harness/memory.md`, `SECURITY.md` e docs já existentes da área.
2. Mapeie lacunas e proponha 2–3 opções com trade-offs para cada decisão aberta.
3. Após aprovação do usuário, grave nos destinos canônicos acima.
4. Confirme que não restou lacuna crítica sem `INC` registrada.
5. Atualize `.harness/state.json` (`fase: "spec"`) e indique o próximo passo: `/design` (se houver UI) ou `/plan`.
