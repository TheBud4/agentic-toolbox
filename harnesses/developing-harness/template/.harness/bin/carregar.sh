#!/usr/bin/env bash
# SessionStart: recarrega o estado do harness ao abrir ou após /clear.
#   Claude Code: carregar.sh                (stdout texto)
#   Antigravity: carregar.sh --antigravity  (JSON injectSteps; o AG não lê CLAUDE.md, então
#                                            também injeta memory.md e SECURITY.md)
# Serve aos dois harnesses: injeta o que existir (handoff.md no developing, session.md e
# dívidas no learning, travas de teste no developing).
# Fonte única em harnesses/_shared/bin/; os templates recebem cópias (scripts/sync-shared.sh).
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
# Travas ficam na raiz principal (a sessão pode abrir dentro de um worktree).
common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
locks="$h/locks"; [ -n "$common" ] && locks="$(dirname "$common")/.harness/locks"

texto() {
  echo "## Contexto do harness (recarregado automaticamente)"
  local arquivos="state.json handoff.md session.md" f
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
  if grep -qF -- '- [ ]' "$h/dividas.md" 2>/dev/null; then
    echo "### Dívidas de resgate pendentes"
    grep -F -- '- [ ]' "$h/dividas.md"
    echo
  fi
  local travas
  travas="$(
    [ -s "$locks/testes-travados" ] && cat "$locks/testes-travados"
    for f in "$locks"/testes-travados.d/*; do
      [ -f "$f" ] && sed -E "s/^[0-9a-f]{64}  /$(basename "$f"): /" "$f"
    done
    true
  )"
  if [ -n "$travas" ]; then
    echo "### Testes travados (read-only)"
    printf '%s\n' "$travas"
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
