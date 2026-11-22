#!/usr/bin/env bash
# PreToolUse: travas reais do developing-harness (Claude Code e Antigravity).
#   Claude Code: guard.sh                (bloqueia com exit 2)
#   Antigravity: guard.sh --antigravity  (responde JSON {"decision":"allow"|"deny"})
# Bloqueia:
#   1. Edição de arquivos listados em .harness/locks/testes-travados (Teste Travado)
#   2. Modificação/remoção de travas em .harness/locks/ pelo agente
#   3. git commit direto em main/master e trailer Co-Authored-By
#   4. git push sem .harness/locks/push-liberado ativo (< 10 min)
#   5. git branch -D (exige git branch -d ou ação do usuário)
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
  tool="$(jq -r '.toolCall.name // empty' <<<"$in" 2>/dev/null || true)"
  file="$(jq -r '.toolCall.args.Path // .toolCall.args.TargetFile // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.toolCall.args.CommandLine // empty' <<<"$in" 2>/dev/null || true)"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  tool="$(jq -r '.tool_name // empty' <<<"$in" 2>/dev/null || true)"
  file="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null || true)"
fi

[ -n "$root" ] || root="$PWD"
h="$root/.harness"
locks_test="$h/locks/testes-travados"
locks_push="$h/locks/push-liberado"

# --- 1. Verificações de edição de arquivo ---
if [ -n "$file" ]; then
  file="${file//\\//}"
  case "$file" in /*) ;; *) file="$root/$file" ;; esac
  rel="$(realpath -m --relative-to="$root" "$file")"

  # push-liberado é exclusivo do usuário
  case "$rel" in
    .harness/locks/push-liberado)
      bloquear "Bloqueado: .harness/locks/push-liberado é exclusivo do usuário."
      ;;
    .harness/locks/testes-travados)
      if [ -s "$locks_test" ]; then
        bloquear "Bloqueado: testes-travados já está ativo. Só o usuário pode destravar (rm .harness/locks/testes-travados)."
      fi
      permitir
      ;;
  esac

  # Trava de Teste Imutável (Karpathy)
  if [ -s "$locks_test" ]; then
    while IFS= read -r pat; do
      pat="${pat%$'\r'}"
      [[ -z "$pat" || "$pat" == \#* ]] && continue
      # shellcheck disable=SC2053
      if [[ "$rel" == $pat ]]; then
        bloquear "Bloqueado (Teste Travado): $rel está em .harness/locks/testes-travados. Não altere o teste para fazê-lo passar; se a spec estiver errada, peça ao usuário: rm .harness/locks/testes-travados"
      fi
    done < "$locks_test"
  fi
  permitir
fi

# --- 2. Verificações de comando shell ---
if [ -n "$cmd" ]; then
  # Impede burlar travas pelo shell
  if grep -qE '\.harness/locks/push-liberado' <<<"$cmd"; then
    bloquear "Bloqueado: .harness/locks/push-liberado é exclusivo do usuário."
  fi
  if [ -s "$locks_test" ] && grep -qE '(rm|mv|truncate|>|tee|sed[[:space:]]+-i).*\.harness/locks/testes-travados' <<<"$cmd"; then
    bloquear "Bloqueado: não remova nem edite .harness/locks/testes-travados pelo shell. Peça ao usuário."
  fi

  # Bloqueia git branch -D
  if grep -qE '(^|[;&|[:space:]])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+branch[[:space:]]+.*-D([[:space:]]|$)' <<<"$cmd"; then
    bloquear "Bloqueado: use 'git branch -d' (apaga apenas branches mescladas). '-D' exige ação do usuário."
  fi

  # Bloqueia git commit direto na main/master e Co-Authored-By
  if grep -qE '(^|[;&|[:space:]])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([[:space:]]|$)' <<<"$cmd"; then
    if grep -qiE 'Co-Authored-By:' <<<"$cmd"; then
      bloquear "Bloqueado: não inclua trailer 'Co-Authored-By' em mensagens de commit."
    fi
    git_dir="$root"
    if [[ "$cmd" =~ git[[:space:]]+-C[[:space:]]+([^[:space:]]+) ]]; then
      cand="${BASH_REMATCH[1]//\"/}"
      cand="${cand//\'/}"
      [ -d "$cand" ] && git_dir="$cand"
    fi
    branch="$(git -C "$git_dir" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
    if [ "$branch" = "main" ] || [ "$branch" = "master" ]; then
      bloquear "Bloqueado: nunca commite direto na $branch. Crie uma branch antes: git checkout -b feat/<id>-<slug>"
    fi
  fi

  # Bloqueia git push sem liberação ativa (< 10 min)
  if grep -qE '(^|[;&|[:space:]])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+push([[:space:]]|$)' <<<"$cmd"; then
    if [ -z "$(find "$locks_push" -mmin -10 2>/dev/null || true)" ]; then
      bloquear "Bloqueado: 'git push' exige liberação explícita do usuário (touch .harness/locks/push-liberado — vale 10 min)."
    fi
  fi
fi

permitir
