#!/usr/bin/env bash
# Stop: monitora uso de contexto e força 1 turno final para salvar handoff aos 70% (e alerta crítico aos 85%).
#   Claude Code: check-context.sh                (exato via transcript_path; bloqueia com {"decision":"block"})
#   Antigravity: check-context.sh --antigravity  (estimado por bytes do transcript; continua com {"decision":"continue"})
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

permitir() { [ "$ag" = 1 ] && echo '{"decision":"allow"}'; exit 0; }
forcar_salvamento() {
  if [ "$ag" = 1 ]; then
    jq -cn --arg r "$1" '{decision:"continue",reason:$r}' || echo '{"decision":"allow"}'
  else
    jq -cn --arg r "$1" '{decision:"block",reason:$r}' || true
  fi
  exit 0
}

command -v jq >/dev/null 2>&1 || permitir

in="$(cat || true)"

if [ "$ag" = 1 ]; then
  term_reason="$(jq -r '.terminationReason // empty' <<<"$in" 2>/dev/null || true)"
  case "$term_reason" in
    USER_CANCELED|ERROR|MAX_INVOCATIONS|MAX_FORCED_INVOCATIONS|MAX_TOKEN_BUDGET_EXCEEDED)
      permitir ;;
  esac
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  sid="$(jq -r '.conversationId // empty' <<<"$in" 2>/dev/null || true)"
  tpath="$(jq -r '.transcriptPath // empty' <<<"$in" 2>/dev/null || true)"
else
  stop_active="$(jq -r '.stop_hook_active // false' <<<"$in" 2>/dev/null || true)"
  [ "$stop_active" = "true" ] && permitir
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  sid="$(jq -r '.session_id // empty' <<<"$in" 2>/dev/null || true)"
  tpath="$(jq -r '.transcript_path // empty' <<<"$in" 2>/dev/null || true)"
fi

[ -n "$root" ] || root="$PWD"
[ -n "$tpath" ] && [ -f "$tpath" ] || permitir

# Janela de contexto: env var > projeto.md > padrão (200k; 1M se modelo [1m] no Claude Code)
window="${HARNESS_CONTEXT_WINDOW:-}"
if [ -z "$window" ] && [ -f "$root/.agents/rules/projeto.md" ]; then
  cfg_win="$(grep -E 'Teto de contexto' "$root/.agents/rules/projeto.md" | grep -oE '[0-9]{5,7}' | head -n 1 || true)"
  [ -n "$cfg_win" ] && window="$cfg_win"
fi

tokens=0
if [ "$ag" = 0 ]; then
  # Claude Code: lê o último turno assistente com usage real no transcript JSONL
  parsed="$(jq -s -r '
    [ .[] | select(.message.usage != null) ] | last |
    if . == null then "" else
      ((.message.usage.input_tokens // 0)
       + (.message.usage.cache_creation_input_tokens // 0)
       + (.message.usage.cache_read_input_tokens // 0) | tostring)
      + " " + (.message.model // "")
    end
  ' "$tpath" 2>/dev/null || true)"
  if [ -n "$parsed" ]; then
    tokens="${parsed%% *}"
    model="${parsed#* }"
    if [ -z "$window" ] && [[ "$model" == *"[1m]"* || "$model" == *"1m"* ]]; then
      window=1000000
    fi
  fi
fi

[ -n "$window" ] || window=200000
(( window > 0 )) || permitir

# Fallback / Antigravity: estima tokens por tamanho em bytes (~4 chars/token)
if ! [[ "$tokens" =~ ^[0-9]+$ ]] || (( tokens == 0 )); then
  full_path="${tpath%transcript.jsonl}transcript_full.jsonl"
  [ -f "$full_path" ] && tpath="$full_path"
  bytes="$(wc -c < "$tpath" | tr -d ' ')"
  tokens=$(( bytes / 4 ))
fi

pct=$(( tokens * 100 / window ))
(( pct < 70 )) && permitir

safe_id="$(printf '%s' "${sid:-default}" | tr -cd 'A-Za-z0-9._-')"
[ -n "$safe_id" ] || safe_id="default"
logs_dir="$root/.harness/logs"
mkdir -p "$logs_dir"
m70="$logs_dir/.ctx-${safe_id}-70"
m85="$logs_dir/.ctx-${safe_id}-85"

if (( pct >= 85 )) && [ ! -f "$m85" ]; then
  touch "$m70" "$m85"
  forcar_salvamento "Contexto crítico (~${pct}%). Atualize .harness/handoff.md (≤ 25 linhas, derivado do repo) e .harness/state.json agora e avise o usuário para rodar /clear (ou abrir nova conversa) imediatamente."
fi

if (( pct >= 70 )) && [ ! -f "$m70" ]; then
  touch "$m70"
  forcar_salvamento "Contexto em ~${pct}% (atingiu o teto de 70%). Atualize .harness/handoff.md (≤ 25 linhas, derivado de comandos reais do repo) e .harness/state.json agora, e avise o usuário que está pronto para /clear."
fi

permitir
