---
name: design
description: >-
  Define direção visual, design tokens, estados obrigatórios, acessibilidade
  WCAG 2.1 AA e critérios de verificação visual para projetos com UI/frontend/mobile.
  Use quando o usuário rodar /design ou antes de implementar novas telas.
---

# /design — design de UI/UX e verificação visual

Fixa decisões visuais e de acessibilidade antes de escrever telas, evitando UI genérica de IA.

## Regras

- **Só para projetos/features com UI.** Pule em projetos puramente CLI/backend.
- **Fonte única:** grave em `docs/design/tokens.md` (ou atualize o arquivo existente).
- **Zero visual genérico:** defina paleta intencional, tipografia, hierarquia e espaçamento antes de gerar markup/estilos.
- **80% ASD-STE100:** tabelas de tokens e checklists secos, sem adjetivos vazios.

## Passos

1. Leia `.agents/rules/projeto.md`, `docs/design/tokens.md` (se existir) e a spec da tela. Pergunte se há referência externa (Figma, Stitch, Penpot ou design system já adotado).
2. Defina ou confirme em `docs/design/tokens.md`:
   - **Tokens:** cores (superfície, texto, ação primária, erro, sucesso, foco), tipografia, escala de espaçamento, bordas e breakpoints.
   - **Componentes-base:** botões, inputs, tabelas/listas, feedback (alert/toast/modal).
   - **4 estados obrigatórios** de cada fluxo/tela: `loading`, `empty`, `error` e `disabled`.
   - **Acessibilidade (WCAG 2.1 AA):** contraste ≥ 4.5:1 (texto normal), foco visível por teclado, navegação completa sem mouse, labels/ARIA semânticos e alvos de toque adequados.
3. **Critério de verificação visual (obrigatório na Fase 4/5):**
   - Inspecione a tela renderizada em desktop e mobile via browser (Playwright / Chrome DevTools) quando disponível.
   - Confirme zero erro de console, zero overflow de layout e os 4 estados funcionando.
   - Se o ambiente não tiver browser headless, declare explicitamente como verificação manual no PR.
4. Atualize `.harness/state.json` e indique o próximo passo (`/plan` ou `/work`).
