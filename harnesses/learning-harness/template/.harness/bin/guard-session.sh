#!/usr/bin/env bash
# Vigia o orçamento de linhas do .harness/session.md (alvo 15, limite 30).
#   Claude Code (PostToolUse):    guard-session.sh                (JSON additionalContext para o modelo + systemMessage para o usuário)
#   Antigravity (PostInvocation): guard-session.sh --antigravity  (JSON injectSteps ephemeralMessage)
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1
budget=30

sair_limpo() { [ "$ag" = 1 ] && echo '{}'; exit 0; }
command -v jq >/dev/null 2>&1 || sair_limpo

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  [ -n "$root" ] || root="$PWD"
  target="$root/.harness/session.md"
  [ -f "$target" ] || sair_limpo
  lines="$(wc -l < "$target" | tr -d ' ')"
  if (( lines > budget )); then
    mtime="$(stat -c %Y "$target" 2>/dev/null || echo 0)"
    marker="$root/.harness/logs/.session-warned"
    prev="$(cat "$marker" 2>/dev/null || true)"
    if [ "$prev" != "$mtime" ]; then
      mkdir -p "$root/.harness/logs"
      echo "$mtime" > "$marker"
      msg="guard-session: .harness/session.md tem $lines linhas (alvo 15, limite $budget). Enxugue mantendo só o passo atual."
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
  [ "$rel" = ".harness/session.md" ] || exit 0
  [ -f "$file" ] || exit 0
  lines="$(wc -l < "$file" | tr -d ' ')"
  if (( lines > budget )); then
    msg="guard-session: .harness/session.md tem $lines linhas (alvo 15, limite $budget). Enxugue mantendo só o passo atual."
    jq -cn --arg m "$msg" '{systemMessage:$m, hookSpecificOutput:{hookEventName:"PostToolUse", additionalContext:$m}}' || true
  fi
fi

exit 0
