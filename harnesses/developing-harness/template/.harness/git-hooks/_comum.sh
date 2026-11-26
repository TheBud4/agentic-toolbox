#!/usr/bin/env bash
# Comum aos git hooks do harness. Carregado com `source`.
# Os hooks só valem para o agente: o .claude/settings.json define HARNESS_AGENT=1 no
# ambiente dos comandos dele, e o guard.sh impede que ele mexa nessa variável.
# No terminal do usuário a variável não existe e os hooks não fazem nada.

agente() { [ "${HARNESS_AGENT:-}" = 1 ]; }

# Travas ficam na raiz principal (a mesma vista de qualquer worktree).
locks_dir() {
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir)"
  printf '%s/.harness/locks\n' "$(dirname "$common")"
}

liberado() { [ -n "$(find "$(locks_dir)/$1" -mmin -10 2>/dev/null || true)" ]; }
