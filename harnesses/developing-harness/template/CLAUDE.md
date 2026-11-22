@AGENTS.md
@SECURITY.md
@.agents/rules/projeto.md
@.harness/memory.md

## Notas do Claude Code

- `SessionStart` (`.harness/bin/carregar.sh`) injeta `state.json`, `handoff.md` e `~/.harness/perfil.md` (se existir) ao abrir e após `/clear`.
- `PreToolUse` aplica travas reais: bloqueio de commit na `main` e `git push` (`guard.sh`), proteção de testes em `.harness/locks/testes-travados` (`guard.sh`), bloqueio de `git add` cego (`guard-add.sh`) e alerta de vocabulário de processo em artefatos entregues (`guard-vocab.sh`).
- `PostToolUse` vigia o orçamento de linhas do `.harness/handoff.md` (`guard-handoff.sh`).
- `Stop` monitora o contexto (`check-context.sh`): aos ~70% pede para salvar `handoff.md` e `state.json` antes do `/clear`; alerta novamente aos 85%.
- Subagentes vivem em `.claude/agents/` e skills sob demanda em `.claude/skills/`.
