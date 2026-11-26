---
name: start
description: >-
  Inicializa o learning-harness em um projeto novo ou existente. Use quando o
  usuário rodar /start ou pedir para configurar o projeto de aprendizado.
---

# /start — onboarding do projeto de aprendizado

Configura o `learning-harness` neste repositório sem escrever o código que o aluno quer aprender.

## Passos

1. **Inspecionar o repositório (somente leitura):**
   - Detecte linguagem, versões reais nos manifestos (`go.mod`, `CMakeLists.txt`, `Cargo.toml`, `package.json`, `Makefile`), comandos de `build`/`test` e docs locais disponíveis (`go doc`, `man`).
   - Verifique se existem arquivos antigos em `.harness/legado/`.
2. **Perguntar em 1 único bloco curto** apenas o que não deu para detectar:
   - Idioma (chat e código);
   - O que entra em `.harness/livre.txt` (boilerplate que o agente pode escrever, deixando de fora o que você quer aprender);
   - Marco 1 (resultado verificável inicial).
3. **Preencher os arquivos de configuração:**
   - `.agents/rules/projeto.md` — tabela de configuração e regras do projeto.
   - `.harness/memory.md` — stack com versões e fontes oficiais (≤ 60 linhas).
   - `.harness/livre.txt` — globs aprovados pelo aluno.
   - `.harness/plan.md` — Marco 1 (e propor Tarefa 1 / Passo 1 se for tema novo).
   - `.harness/state.json` e `.harness/session.md` — passo inicial com critério de verificação e degrau 0.
   - `.claude/settings.json` — preencher `permissions.allow` com `WebFetch(domain:<doc oficial>)` das fontes listadas no `memory.md` e `Bash(<cmd de doc local>:*)` (ex.: `go doc`, `man`) da stack do projeto.
4. **Validar ambiente:** confirme `command -v jq`, permissão executável em `.harness/bin/*.sh` e os domínios/comandos de documentação em `.claude/settings.json`.
5. **Fechar (≤ 10 linhas):** mostre a âncora inicial, o que foi configurado e **Sua vez:** o primeiro passo.
