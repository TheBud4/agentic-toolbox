#!/usr/bin/env bash
# SessionStart: recarrega o estado do developing-harness ao abrir ou após /clear.
#   Claude Code: carregar.sh                (stdout texto)
#   Antigravity: carregar.sh --antigravity  (JSON injectSteps)
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

if [ "$ag" = 1 ]; then
  in="$(cat || true)"
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  [ -n "$root" ] || root="$PWD"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
fi

h="$root/.harness"

texto() {
  echo "## Contexto do harness (recarregado automaticamente)"
  local arquivos="state.json handoff.md"
  [ "$ag" = 1 ] && arquivos="$arquivos memory.md"
  for f in $arquivos; do
    if [ -f "$h/$f" ]; then
      echo "### $f"
      cat "$h/$f"
      echo
    fi
  done
  if [ "$ag" = 1 ] && [ -f "$root/SECURITY.md" ]; then
    echo "### SECURITY.md (precedência máxima)"
    cat "$root/SECURITY.md"
    echo
  fi
  if [ -f "$HOME/.harness/perfil.md" ]; then
    echo "### perfil.md"
    cat "$HOME/.harness/perfil.md"
    echo
  fi
  if [ -s "$h/locks/testes-travados" ]; then
    echo "### Testes travados (read-only)"
    cat "$h/locks/testes-travados"
    echo
  fi
}

if [ "$ag" = 1 ]; then
  if command -v jq >/dev/null 2>&1; then
    texto | jq -Rs '{injectSteps: [{systemMessage: {systemMessage: .}}]}'
  else
    echo '{}'
  fi
else
  texto
fi
exit 0
