#!/usr/bin/env bash
# PreToolUse(Edit/Write): avisa (nunca bloqueia) se vocabulário de processo
# vazar para artefato entregue (código de produção, README, docs públicas).
#   Claude Code: guard-vocab.sh                (JSON systemMessage, exit 0)
#   Antigravity: guard-vocab.sh --antigravity  (JSON allow + reason)
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

permitir() { [ "$ag" = 1 ] && echo '{"decision":"allow"}'; exit 0; }
avisar() {
  if [ "$ag" = 1 ]; then
    jq -cn --arg r "$1" '{decision:"allow",reason:$r}' || echo '{"decision":"allow"}'
  else
    jq -cn --arg m "$1" '{systemMessage:$m}' || true
  fi
  exit 0
}

command -v jq >/dev/null 2>&1 || permitir

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  file="$(jq -r '.toolCall.args.Path // .toolCall.args.TargetFile // empty' <<<"$in" 2>/dev/null || true)"
  added="$(jq -r '[.toolCall.args.Content, .toolCall.args.Replacement, .toolCall.args.CodeContent, .toolCall.args.ReplacementContent, (.toolCall.args.ReplacementChunks[]?.ReplacementContent)] | map(select(type == "string")) | join("\n")' <<<"$in" 2>/dev/null || true)"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  file="$(jq -r '.tool_input.file_path // empty' <<<"$in" 2>/dev/null || true)"
  added="$(jq -r '[.tool_input.content, .tool_input.new_string, (.tool_input.edits[]?.new_string)] | map(select(type == "string")) | join("\n")' <<<"$in" 2>/dev/null || true)"
fi

[ -n "$file" ] && [ -n "$added" ] || permitir
[ -n "$root" ] || root="$PWD"

file="${file//\\//}"
case "$file" in /*) ;; *) file="$root/$file" ;; esac
rel="$(realpath -m --relative-to="$root" "$file")"

# Isentos: testes (CA-NN é esperado), processo interno, specs, ADRs e incertezas.
case "$rel" in
  ../*|*_test.*|*.test.*|*.spec.*|test/*|tests/*|*/test/*|*/tests/*|*Tests/*)
    permitir ;;
  AGENTS.md|CLAUDE.md|SECURITY.md|.claude/*|.agents/*|.harness/*|docs/specs/*|docs/adr/*|docs/incertezas.md|docs/casos-de-uso.md)
    permitir ;;
esac

hits="$(grep -E '(spec [0-9]|CA-[0-9]|RF-[0-9]|RN-[0-9]|[Cc]ritério de aceite|[Aa]cceptance criteria)' <<<"$added" || true)"
if [ -n "$hits" ]; then
  resumo="$(head -n 3 <<<"$hits")"
  avisar "guard-vocab: vocabulário de processo em artefato entregue ($rel): $resumo — Reescreva a decisão como fato."
fi

permitir
