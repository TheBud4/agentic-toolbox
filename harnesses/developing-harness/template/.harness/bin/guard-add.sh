#!/usr/bin/env bash
# PreToolUse(Bash/run_command): bloqueia `git add` cego (-A, --all ou `.`).
#   Claude Code: guard-add.sh                (exit 2)
#   Antigravity: guard-add.sh --antigravity  (JSON deny)
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

permitir() { [ "$ag" = 1 ] && echo '{"decision":"allow"}'; exit 0; }
bloquear() {
  if [ "$ag" = 1 ]; then
    jq -cn --arg r "$1" '{decision:"deny",reason:$r}'
    exit 0
  fi
  echo "$1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || permitir

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  cmd="$(jq -r '.toolCall.args.CommandLine // empty' <<<"$in" 2>/dev/null || true)"
else
  cmd="$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null || true)"
fi

if [ -n "$cmd" ] && grep -qE '(^|[;&|[:space:]])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+add[[:space:]]+(-A|--all|\.)([[:space:];&|]|$)' <<<"$cmd"; then
  bloquear "guard-add: use 'git add <arquivos>' seletivo. '-A', '--all' e '.' podem arrastar mudanças fora do escopo."
fi

permitir
