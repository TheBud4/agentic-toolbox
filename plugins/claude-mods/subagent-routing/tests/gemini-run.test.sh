#!/usr/bin/env bash
# Testes do bin/gemini-run com um agy falso (tests/fake-agy). Rodam o bwrap de verdade.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="$DIR/bin/gemini-run"
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
nok() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }
assert_eq() { if [ "$2" = "$3" ]; then ok; else nok "$1 (esperado='$2', obtido='$3')"; fi; }
assert_contains() { if grep -qF -- "$2" <<<"$3"; then ok; else nok "$1 (esperava conter '$2' em: $3)"; fi; }
assert_not_contains() { if grep -qF -- "$2" <<<"$3"; then nok "$1 (não devia conter '$2')"; else ok; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME/.gemini"
export GEMINI_RUN_AGY="$DIR/tests/fake-agy"
export FAKE_AGY_LOG="$HOME/.gemini/fake.log"
export GEMINI_RUN_TS=20261126120000

REPO="$TMP/repo"
mkdir -p "$REPO"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email t@example.com
git -C "$REPO" config user.name T
echo base > "$REPO/a.txt"
git -C "$REPO" add a.txt
git -C "$REPO" commit -qm init

roda() { # <args...> ; tarefa via $TAREFA
  : > "$FAKE_AGY_LOG"
  printf '%s' "${TAREFA:-tarefa de teste}" | "$RUN" --raiz "$REPO" "$@"
}
campo() { jq -r "$1" <<<"$OUT"; }

# 1. Modelos excluídos
OUT="$(roda --modelo gemini-3.8-flash-high --modo leitura)"
assert_eq "flash recusado: status" "falhou" "$(campo .status)"
assert_contains "flash recusado: motivo" "descontinuação" "$(campo .motivo)"
assert_eq "flash recusado: não escala" "false" "$(campo .escalar)"
OUT="$(roda --modelo gemini-4-argon-high --modo leitura)"
assert_contains "argon recusado: motivo" "30/11/2026" "$(campo .motivo)"

# 2. Uso errado
set +e
printf 'x' | "$RUN" --modo leitura >/dev/null 2>&1; rc=$?
set -e
assert_eq "sem --modelo sai 2" "2" "$rc"

# 3. Leitura
OUT="$(roda --modelo gemini-4-hydrogen-medium --modo leitura)"
LOG="$(cat "$FAKE_AGY_LOG")"
assert_eq "leitura: status" "concluido" "$(campo .status)"
assert_eq "leitura: sem worktree" "null" "$(campo .worktree)"
assert_eq "leitura: resumo do agy" "resumo-fake" "$(campo .resumo)"
assert_contains "leitura: --mode plan" "arg: plan" "$LOG"
assert_contains "leitura: modelo" "arg: gemini-4-hydrogen-medium" "$LOG"
assert_contains "leitura: json" "arg: json" "$LOG"
assert_contains "leitura: cwd na raiz" "cwd: $REPO" "$LOG"
assert_not_contains "leitura: sem regra de comando" "command(" "$LOG"
assert_eq "leitura: tentativas" "1" "$(campo '.tentativas | length')"

# 4. Revisão libera git diff/log/show
OUT="$(roda --modelo gemini-4-neon-xhigh --modo leitura --revisao)"
LOG="$(cat "$FAKE_AGY_LOG")"
for c in "git diff" "git log" "git show"; do
  assert_contains "revisão: command($c)" "command($c)" "$LOG"
done

# 5. agy ou bwrap ausentes escalam
OUT="$(GEMINI_RUN_AGY=/nao/existe roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "agy ausente: status" "falhou" "$(campo .status)"
assert_eq "agy ausente: escala" "true" "$(campo .escalar)"
assert_contains "agy ausente: motivo" "agy" "$(campo .motivo)"
OUT="$(GEMINI_RUN_BWRAP=/nao/existe roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "bwrap ausente: escala" "true" "$(campo .escalar)"
assert_contains "bwrap ausente: motivo" "bubblewrap" "$(campo .motivo)"

# 6. Sem login e cota escalam sem nova tentativa
for modo in sem-login cota; do
  OUT="$(FAKE_AGY_MODO=$modo roda --modelo gemini-4-hydrogen-medium --modo leitura --escalar gemini-4-neon-high)"
  assert_eq "$modo: status" "falhou" "$(campo .status)"
  assert_eq "$modo: escala" "true" "$(campo .escalar)"
  assert_eq "$modo: uma tentativa só" "1" "$(campo '.tentativas | length')"
done
OUT="$(FAKE_AGY_MODO=cota roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_contains "cota: motivo" "cota" "$(campo .motivo)"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
