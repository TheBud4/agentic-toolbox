@AGENTS.md
@.harness/memory.md
@.agents/rules/projeto.md

## Notas do Claude Code

- `PreToolUse` (`.harness/bin/guard.sh`) bloqueia Edit/Write fora das exceções da regra 1 e impede tocar `.harness/locks/resgate` pelo Bash. Se bloquear, siga a regra 1.
- `PostToolUse` (`.harness/bin/guard-orcamento.sh`) avisa se `.harness/session.md` ultrapassar 30 linhas (alvo: 15).
- `SessionStart` (`.harness/bin/carregar.sh`) injeta `state.json`, `session.md`, `~/.harness/perfil.md` (se existir) e dívidas pendentes ao abrir e após `/clear`.
- `Stop` (`.harness/bin/check-context.sh`) monitora o contexto: aos ~40% pede para atualizar `state.json` e `session.md` antes do `/clear`; alerta novamente aos 55%.
- O `/start` libera os domínios de documentação oficial em `.claude/settings.json`; skills em `.claude/skills/` (`/start` e `/continue`).
