#!/usr/bin/env bash
# PreToolUse(Bash/run_command): bloqueia staging cego.
#   git add|stage -A | --all | -u | --update | . | ./ | ./. | :/ | * (inclusive depois de --)
#   git commit -a | --all (e grupos como -am)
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

# Sem jq o guard.sh (mesmo matcher) já bloqueia tudo; aqui só não há o que ler.
command -v jq >/dev/null 2>&1 || permitir

# shellcheck source=lib-shell.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-shell.sh"

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  cmd="$(jq -r '.toolCall.args.CommandLine // empty' <<<"$in" 2>/dev/null || true)"
else
  cmd="$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null || true)"
fi
[ -n "$cmd" ] || permitir

MSG="guard-add: use 'git add <arquivos>' seletivo. -A, --all, -u, '.', ':/' e 'commit -a' arrastam mudanças fora do escopo."

while IFS= read -r -d '' trecho; do
  tokenizar "$trecho"
  [ "${TOKENS[0]:-}" = "git" ] || continue
  analisar_git "$PWD"
  case "$GIT_SUB" in
    add|stage)
      for a in "${GIT_ARGS[@]}"; do
        case "$a" in
          -A|--all|-u|--update|.|./|./.|:/|:/.|'*'|':(top)') bloquear "$MSG" ;;
          -[a-zA-Z]*) [[ "$a" =~ ^-[a-zA-Z]*[Au] ]] && bloquear "$MSG" ;;
        esac
      done
      ;;
    commit)
      if tem_flag_curta a || tem_flag_longa --all; then bloquear "$MSG"; fi
      ;;
  esac
done < <(trechos "$cmd")

permitir
