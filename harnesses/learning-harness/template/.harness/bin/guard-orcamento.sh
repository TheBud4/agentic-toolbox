#!/usr/bin/env bash
# PostToolUse / PostInvocation: vigia o orçamento de linhas dos arquivos de retomada.
#   developing-harness: .harness/handoff.md (alvo 25, limite 50)
#   learning-harness:   .harness/session.md (alvo 15, limite 30)
#   Claude Code: guard-orcamento.sh                (additionalContext para o modelo + systemMessage)
#   Antigravity: guard-orcamento.sh --antigravity  (JSON injectSteps ephemeralMessage)
# Fonte única em harnesses/_shared/bin/; os templates recebem cópias (scripts/sync-shared.sh).
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

sair_limpo() { [ "$ag" = 1 ] && echo '{}'; exit 0; }
command -v jq >/dev/null 2>&1 || sair_limpo

# arquivo:alvo:limite:o que manter
ORCAMENTOS=("handoff.md:25:50:só o snapshot atual" "session.md:15:30:só o passo atual")

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
fi
[ -n "$root" ] || root="$PWD"

# Claude Code: só olha o arquivo que a ferramenta acabou de escrever.
editado=""
if [ "$ag" = 0 ]; then
  file="$(jq -r '.tool_input.file_path // empty' <<<"$in" 2>/dev/null || true)"
  [ -n "$file" ] || exit 0
  file="${file//\\//}"
  case "$file" in /*) ;; *) file="$root/$file" ;; esac
  editado="$(realpath -m --relative-to="$root" "$file")"
fi

for item in "${ORCAMENTOS[@]}"; do
  IFS=: read -r nome alvo limite manter <<<"$item"
  target="$root/.harness/$nome"
  [ -f "$target" ] || continue
  [ "$ag" = 1 ] || [ "$editado" = ".harness/$nome" ] || continue
  lines="$(wc -l < "$target" | tr -d ' ')"
  (( lines > limite )) || continue
  msg="guard-orcamento: .harness/$nome tem $lines linhas (alvo $alvo, limite $limite). Enxugue mantendo $manter."
  if [ "$ag" = 1 ]; then
    # No AG o hook roda a cada invocação: avisa uma vez por versão do arquivo.
    mtime="$(stat -c %Y "$target" 2>/dev/null || echo 0)"
    marker="$root/.harness/logs/.orcamento-${nome%.md}"
    [ "$(cat "$marker" 2>/dev/null || true)" != "$mtime" ] || continue
    mkdir -p "$root/.harness/logs"
    echo "$mtime" > "$marker"
    jq -cn --arg m "$msg" '{injectSteps:[{ephemeralMessage:$m}]}' || echo '{}'
  else
    jq -cn --arg m "$msg" '{systemMessage:$m, hookSpecificOutput:{hookEventName:"PostToolUse", additionalContext:$m}}' || true
  fi
  exit 0
done

sair_limpo
