#!/usr/bin/env bash
# Testes do scripts/check-skills.sh numa árvore de harness falsa.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$raiz/scripts/check-skills.sh"
pass=0; fail=0
assert_eq() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else echo "FAIL: $1 (esperado='$2', obtido='$3')" >&2; fail=$((fail + 1)); fi; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
T="$TMP/harnesses/h/template"
skill() { mkdir -p "$T/.agents/skills/$1"; echo "# $1" > "$T/.agents/skills/$1/SKILL.md"; }
stub()  { mkdir -p "$T/.claude/skills/$1"; echo "Leia \`.agents/skills/$2/SKILL.md\`." > "$T/.claude/skills/$1/SKILL.md"; }
roda()  { set +e; "$CHECK" "$TMP" >/dev/null 2>&1; local rc=$?; set -e; echo "$rc"; }

skill a; stub a a
assert_eq "skill com stub certo passa" 0 "$(roda)"
skill b
assert_eq "skill sem stub falha" 1 "$(roda)"
stub b a
assert_eq "stub que aponta para outro skill falha" 1 "$(roda)"
stub b b
stub orfao orfao
assert_eq "stub órfão (sem fonte) falha" 1 "$(roda)"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
