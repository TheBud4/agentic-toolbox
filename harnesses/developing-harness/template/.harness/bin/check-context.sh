#!/usr/bin/env bash
# Stop: monitora uso de contexto e força 1 turno final para salvar handoff aos 70% (e alerta crítico aos 85%).
#   Claude Code: check-context.sh                (tokens exatos do transcript; bloqueia com {"decision":"block"})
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

# Janela de contexto, nesta ordem:
#   1. HARNESS_CONTEXT_WINDOW (número);
#   2. campo "Teto de contexto" do .agents/rules/projeto.md, se for número (CC e AG);
#   3. só no Claude Code: sufixo [1m] no "model" dos settings (local > projeto > usuário)
#      ou em ANTHROPIC_MODEL. O transcript grava o ID da API (claude-…), que nunca traz [1m];
#   4. 200000.
window="${HARNESS_CONTEXT_WINDOW:-}"
[[ "$window" =~ ^[0-9]+$ ]] || window=""
if [ -z "$window" ] && [ -f "$root/.agents/rules/projeto.md" ]; then
  # Número no início da 2ª coluna, com ou sem crases: o texto de ajuda depois pode ter números.
  cfg_win="$(grep -m1 -E 'Teto de contexto' "$root/.agents/rules/projeto.md" | awk -F'|' '{print $3}' | sed -nE 's/^[[:space:]]*`?([0-9]+)([`[:space:]].*)?$/\1/p' || true)"
  [[ "$cfg_win" =~ ^[0-9]+$ ]] && window="$cfg_win"
fi
if [ -z "$window" ] && [ "$ag" = 0 ]; then
  modelo="${ANTHROPIC_MODEL:-}"
  if [ -z "$modelo" ]; then
    for cfg in "$root/.claude/settings.local.json" "$root/.claude/settings.json" "$HOME/.claude/settings.json"; do
      [ -f "$cfg" ] || continue
      modelo="$(jq -r '.model // empty' "$cfg" 2>/dev/null || true)"
      [ -n "$modelo" ] && break
    done
  fi
  [[ "$modelo" == *"[1m]"* ]] && window=1000000
fi
[ -n "$window" ] || window=200000
(( window > 0 )) || permitir

tokens=0
if [ "$ag" = 0 ]; then
  # Claude Code: soma o input do último turno com usage real no transcript JSONL.
  # Linha a linha (fromjson?): uma linha truncada não derruba a leitura do resto.
  parsed="$(jq -nR -r '
    [ inputs | fromjson? | objects | .message? | objects | select((.usage? | type) == "object") ] | last |
    if . == null then "" else
      ((.usage.input_tokens // 0)
       + (.usage.cache_creation_input_tokens // 0)
       + (.usage.cache_read_input_tokens // 0) | tostring)
    end
  ' "$tpath" 2>/dev/null || true)"
  [ -n "$parsed" ] && tokens="$parsed"
fi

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
