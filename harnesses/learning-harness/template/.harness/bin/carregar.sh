#!/usr/bin/env bash
# SessionStart: injeta no contexto onde paramos.
#   Claude Code: carregar.sh                (texto no stdout; roda ao abrir e após /clear)
#   Antigravity: carregar.sh --antigravity  (JSON injectSteps; roda a cada conversa nova)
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
  local arquivos="state.json session.md"
  [ "$ag" = 1 ] && arquivos="$arquivos memory.md"
  for f in $arquivos; do
    if [ -f "$h/$f" ]; then
      echo "### $f"
      cat "$h/$f"
      echo
    fi
  done
  if [ -f "$HOME/.harness/perfil.md" ]; then
    echo "### perfil.md"
    cat "$HOME/.harness/perfil.md"
    echo
  fi
  if grep -qF -- '- [ ]' "$h/dividas.md" 2>/dev/null; then
    echo "### Dívidas de resgate pendentes"
    grep -F -- '- [ ]' "$h/dividas.md"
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
