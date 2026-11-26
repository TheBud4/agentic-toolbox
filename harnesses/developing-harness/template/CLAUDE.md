@AGENTS.md
@SECURITY.md
@.agents/rules/projeto.md
@.harness/memory.md

## Notas do Claude Code

- `SessionStart` (`.harness/bin/carregar.sh`) injeta `state.json`, `handoff.md`, `~/.harness/perfil.md` (se existir) e as travas de teste ativas ao abrir e após `/clear`.
- `PreToolUse` aplica travas reais: mudança na `main` (local ou push para a do remoto) sem trava do usuário, escrita em `.harness/locks/` e em testes travados (`guard.sh`), staging cego (`guard-add.sh`) e alerta de vocabulário de processo em artefatos entregues (`guard-vocab.sh`).
- Git hooks em `.harness/git-hooks/` (`core.hooksPath`, instalado no `/start`) repetem as travas de `main` e `Co-Authored-By` dentro do git. Valem só com `HARNESS_AGENT=1`, que o `.claude/settings.json` define para os comandos do agente.
- `PostToolUse` vigia o orçamento de linhas do `.harness/handoff.md` (`guard-orcamento.sh`).
- `Stop` monitora o contexto (`check-context.sh`): aos ~40% pede para salvar `handoff.md` e `state.json` antes do `/clear`; alerta novamente aos 55%.
- Subagentes vivem em `.claude/agents/` e skills sob demanda em `.claude/skills/`.
