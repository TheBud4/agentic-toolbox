#!/usr/bin/env bash
# PreToolUse: bloqueia escrita no código do aluno e adulteração do resgate.
#   Claude Code: guard.sh                (bloqueia com exit 2)
#   Antigravity: guard.sh --antigravity  (responde JSON com "decision")
# Libera: .harness/ (menos locks/), caminhos de livre.txt, arquivos fora do projeto
# e tudo durante um resgate ativo (o usuário cria .harness/locks/resgate; vale 10 min).
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

permitir() { [ "$ag" = 1 ] && echo '{"decision":"allow"}'; exit 0; }
bloquear() {
  if [ "$ag" = 1 ]; then
    if command -v jq >/dev/null 2>&1; then
      jq -cn --arg r "$1" '{decision:"deny",reason:$r}'
    else
      echo '{"decision":"deny","reason":"guard.sh: instale o jq para o bloqueio funcionar."}'
    fi
    exit 0
  fi
  echo "$1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || bloquear "guard.sh: instale o jq para o bloqueio funcionar."

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  f="$(jq -r '.toolCall.args.Path // .toolCall.args.TargetFile // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.toolCall.args.CommandLine // empty' <<<"$in" 2>/dev/null || true)"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  f="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null || true)"
fi

[ -n "$root" ] || root="$PWD"
h="$root/.harness"

# 1. Proteção via shell: libera comandos só de leitura; bloqueia escrita/remoção
# sobre resgate ou locks/. Ofuscação deliberada (ex.: variáveis, eval, subshell) é limite conhecido.
if [ -n "$cmd" ]; then
  if grep -qE '(^|[^A-Za-z0-9_-])(resgate([^A-Za-z0-9_-]|$)|locks/)|\.harness/locks([^A-Za-z0-9_-]|$)' <<<"$cmd"; then
    cmd_clean="$(sed -E 's/[0-9&]*>>?[[:space:]]*(\/dev\/null|&[0-9])//g' <<<"$cmd")"
    if grep -qE '>|(^|[^A-Za-z0-9_-])(touch|tee|cp|mv|ln|install|dd|truncate|rm|unlink|chmod)([^A-Za-z0-9_-]|$)|(^|[^A-Za-z0-9_-])(sed|perl)[[:space:]]+([^;&|]*[[:space:]])?(-[A-Za-z]*i|--in-place)' <<<"$cmd_clean"; then
      bloquear "Bloqueado: .harness/locks/resgate é exclusivo do usuário. Peça para ele rodar: touch .harness/locks/resgate"
    fi
  fi
  permitir
fi

# 2. Proteção de escrita em arquivos
[ -z "$f" ] && permitir
f="${f//\\//}"
case "$f" in /*) ;; *) f="$root/$f" ;; esac
rel="$(realpath -m --relative-to="$root" "$f")"

case "$rel" in
  .harness/locks/*) bloquear "Bloqueado: .harness/locks/ é só do usuário." ;;
  .harness/*)       permitir ;;
  ../*)             permitir ;;  # fora do projeto
esac

# Caminhos fora do escopo de aprendizado (um glob por linha).
if [ -f "$h/livre.txt" ]; then
  while IFS= read -r pat; do
    pat="${pat%$'\r'}"
    [[ -z "$pat" || "$pat" == \#* ]] && continue
    # shellcheck disable=SC2053
    [[ "$rel" == $pat ]] && permitir
  done < "$h/livre.txt"
fi

# Resgate ativo: libera e registra a dívida (uma linha por arquivo).
if [ -n "$(find "$h/locks/resgate" -mmin -10 2>/dev/null || true)" ]; then
  grep -qF -- "- [ ] $rel " "$h/dividas.md" 2>/dev/null ||
    echo "- [ ] $rel ($(date +%F)) — reescrever sem olhar" >> "$h/dividas.md"
  permitir
fi

bloquear "Bloqueado: $rel é código do aluno. Ofereça o próximo degrau da escada ou explique como ativar o resgate (touch .harness/locks/resgate)."
