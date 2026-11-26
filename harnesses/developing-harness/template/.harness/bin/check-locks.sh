#!/usr/bin/env bash
# Confere se algum teste travado mudou, por qualquer meio (Edit, shell, gerador).
# Uso: check-locks.sh [<id-da-tarefa>]   (rode na raiz do worktree da tarefa)
#   Com id: confere só a trava da tarefa; arquivo ausente é falha.
#   Sem id: confere todas; arquivo ausente só avisa (pode ser de outro worktree).
# Sai 0 se tudo bate, 1 se algum arquivo mudou (ou sumiu, com id). Rodado pelo reviewer e pelo /work.
set -euo pipefail

# Mesmo saneamento do travar-testes.sh (#42 → 42).
id="$(printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9._-')"
if [ -n "${1:-}" ] && [[ -z "$id" || "$id" =~ ^\.+$ ]]; then echo "check-locks: id inválido" >&2; exit 2; fi
top="$(git rev-parse --show-toplevel)"
common="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir)"
main_root="$(dirname "$common")"
dir="$main_root/.harness/locks/testes-travados.d"

shopt -s nullglob
if [ -n "$id" ]; then
  travas=("$dir/$id")
  [ -f "${travas[0]}" ] || { echo "check-locks: trava $id não existe" >&2; exit 1; }
else
  travas=("$dir"/*)
fi
[ "${#travas[@]}" -gt 0 ] || { echo "check-locks: nenhuma trava ativa"; exit 0; }

falhas=0
for lock in "${travas[@]}"; do
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    esperado="${linha%%  *}"
    rel="${linha#*  }"
    alvo="$top/$rel"
    if [ ! -f "$alvo" ]; then
      if [ -n "$id" ]; then
        echo "check-locks: $(basename "$lock"): $rel sumiu" >&2
        falhas=$((falhas + 1))
      else
        echo "check-locks: aviso: $(basename "$lock"): $rel não está neste worktree" >&2
      fi
    elif [ "$(sha256sum "$alvo" | cut -d' ' -f1)" != "$esperado" ]; then
      echo "check-locks: $(basename "$lock"): $rel mudou depois de travado" >&2
      falhas=$((falhas + 1))
    fi
  done < "$lock"
done

if (( falhas > 0 )); then
  echo "check-locks: $falhas teste(s) travado(s) alterado(s). Reverta ou peça ao usuário para destravar." >&2
  exit 1
fi
echo "check-locks: ${#travas[@]} trava(s) conferida(s), tudo igual"
