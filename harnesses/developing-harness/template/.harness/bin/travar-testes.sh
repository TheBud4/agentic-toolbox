#!/usr/bin/env bash
# Trava os testes de uma tarefa (Teste Travado). Usado pelo test-writer depois do RED.
# Uso: travar-testes.sh <id-da-tarefa> <arquivo1> [arquivo2 ...]
# Grava .harness/locks/testes-travados.d/<id> no formato do sha256sum
# ("<hash>  <caminho relativo ao repo>"). A trava é imutável para o agente
# (guard.sh) e o check-locks.sh confere os hashes antes da revisão.
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "uso: travar-testes.sh <id-da-tarefa> <arquivo> [arquivo ...]" >&2
  exit 2
fi

id="$(printf '%s' "$1" | tr -cd 'A-Za-z0-9._-')"
shift
[[ -n "$id" && ! "$id" =~ ^\.+$ ]] || { echo "travar-testes: id inválido" >&2; exit 2; }

# Raiz principal do repo (a mesma vista de qualquer worktree): é onde o guard.sh lê as travas.
common="$(git rev-parse --path-format=absolute --git-common-dir)"
main_root="$(dirname "$common")"
dir="$main_root/.harness/locks/testes-travados.d"
lock="$dir/$id"

if [ -s "$lock" ]; then
  echo "travar-testes: $lock já existe. Só o usuário remove uma trava." >&2
  exit 1
fi

# Caminhos relativos ao toplevel do worktree atual (igual em todos os worktrees).
top="$(git rev-parse --show-toplevel)"
linhas=""
for f in "$@"; do
  [ -f "$f" ] || { echo "travar-testes: arquivo não encontrado: $f" >&2; exit 2; }
  abs="$(realpath "$f")"
  rel="$(realpath -m --relative-to="$top" "$abs")"
  case "$rel" in ../*) echo "travar-testes: fora do repo: $f" >&2; exit 2 ;; esac
  hash="$(sha256sum "$abs" | cut -d' ' -f1)"
  linhas+="$hash  $rel"$'\n'
done

mkdir -p "$dir"
printf '%s' "$linhas" > "$lock"
echo "travado: $lock ($# arquivo(s))"
