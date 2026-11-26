#!/usr/bin/env bash
# Vigia o orçamento de linhas do .harness/handoff.md (alvo 25, limite 50).
#   Claude Code (PostToolUse):    guard-handoff.sh                (JSON additionalContext para o modelo + systemMessage para o usuário)
#   Antigravity (PostInvocation): guard-handoff.sh --antigravity  (JSON injectSteps ephemeralMessage)
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1
budget=50

sair_limpo() { [ "$ag" = 1 ] && echo '{}'; exit 0; }
command -v jq >/dev/null 2>&1 || sair_limpo

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  [ -n "$root" ] || root="$PWD"
  target="$root/.harness/handoff.md"
  [ -f "$target" ] || sair_limpo
  lines="$(wc -l < "$target" | tr -d ' ')"
  if (( lines > budget )); then
    mtime="$(stat -c %Y "$target" 2>/dev/null || echo 0)"
    marker="$root/.harness/logs/.handoff-warned"
    prev="$(cat "$marker" 2>/dev/null || true)"
    if [ "$prev" != "$mtime" ]; then
      mkdir -p "$root/.harness/logs"
      echo "$mtime" > "$marker"
      msg="guard-handoff: .harness/handoff.md tem $lines linhas (alvo 25, limite $budget). Enxugue mantendo só o snapshot atual."
      jq -cn --arg m "$msg" '{injectSteps:[{ephemeralMessage:$m}]}' || echo '{}'
      exit 0
    fi
  fi
  sair_limpo
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  file="$(jq -r '.tool_input.file_path // empty' <<<"$in" 2>/dev/null || true)"
  [ -n "$file" ] || exit 0
  file="${file//\\//}"
  case "$file" in /*) ;; *) file="$root/$file" ;; esac
  rel="$(realpath -m --relative-to="$root" "$file")"
  [ "$rel" = ".harness/handoff.md" ] || exit 0
  [ -f "$file" ] || exit 0
  lines="$(wc -l < "$file" | tr -d ' ')"
  if (( lines > budget )); then
    msg="guard-handoff: .harness/handoff.md tem $lines linhas (alvo 25, limite $budget). Enxugue mantendo só o snapshot atual."
    jq -cn --arg m "$msg" '{systemMessage:$m, hookSpecificOutput:{hookEventName:"PostToolUse", additionalContext:$m}}' || true
  fi
fi

exit 0
