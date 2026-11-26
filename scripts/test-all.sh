#!/usr/bin/env bash
# Roda todas as verificações do repositório e resume no fim.
#   scripts/test-all.sh            tudo o que a máquina permite
#   scripts/test-all.sh --harness  só a parte de shell (o que o CI exige)
# Partes que dependem de ferramenta ausente (claude, shellcheck, tsc) são puladas com aviso;
# o CI instala o que precisa.
set -uo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$raiz" || exit 1
so_harness=0; [ "${1:-}" = "--harness" ] && so_harness=1

falhas=()
pulados=()
etapa() { # <nome> <comando...>
  local nome="$1"; shift
  printf '\n== %s\n' "$nome"
  if "$@"; then echo "ok: $nome"; else echo "FALHOU: $nome"; falhas+=("$nome"); fi
}
pular() { printf '\n== %s\npulado: %s\n' "$1" "$2"; pulados+=("$1 ($2)"); }

scripts_shell=(harnesses/_shared/bin/*.sh harnesses/*/template/.harness/bin/*.sh
  harnesses/developing-harness/template/.harness/git-hooks/* harnesses/*/tests/*.sh scripts/*.sh
  plugins/claude-mods/subagent-routing/bin/gemini-run plugins/claude-mods/subagent-routing/tests/*.sh
  plugins/claude-mods/subagent-routing/tests/fake-agy)

etapa "scripts compartilhados em sincronia" scripts/sync-shared.sh --check
etapa "sintaxe bash" bash -c 'for f in "$@"; do bash -n "$f" || exit 1; done' _ "${scripts_shell[@]}"
etapa "skills com stub" scripts/check-skills.sh
etapa "check-skills: testes" scripts/check-skills.test.sh
if command -v shellcheck >/dev/null 2>&1; then
  etapa "shellcheck" shellcheck -S warning -x "${scripts_shell[@]}"
else
  pular "shellcheck" "instale o shellcheck (ou: uvx --from shellcheck-py shellcheck)"
fi
etapa "developing-harness: hooks" harnesses/developing-harness/tests/hooks.test.sh
etapa "developing-harness: check-secrets" harnesses/developing-harness/tests/check-secrets.test.sh
etapa "learning-harness: hooks" harnesses/learning-harness/tests/hooks.test.sh
etapa "subagent-routing: motor gemini-run" plugins/claude-mods/subagent-routing/tests/gemini-run.test.sh

if (( ! so_harness )); then
  mods=(subagent-routing usage-band cassino)
  if command -v claude >/dev/null 2>&1; then
    (cd plugins/claude-mods && etapa "plugins: marketplace" claude plugin validate .)
    for m in "${mods[@]}"; do
      etapa "plugin $m: test" bash -c "cd plugins/claude-mods && claude plugin test $m"
      etapa "plugin $m: validate" bash -c "cd plugins/claude-mods && claude plugin validate $m"
    done
  else
    pular "plugins (test/validate)" "claude CLI ausente"
  fi
  for m in "${mods[@]}"; do
    if [ ! -d "plugins/claude-mods/$m/.claude-plugin/types" ]; then
      pular "plugin $m: tsc" "tipos ausentes (o Claude Code escreve ao carregar o mod)"
    elif command -v npx >/dev/null 2>&1; then
      etapa "plugin $m: tsc" npx --no-install tsc -p "plugins/claude-mods/$m"
    else
      pular "plugin $m: tsc" "npx ausente"
    fi
  done
fi

printf '\n== Resumo\n'
for p in "${pulados[@]}"; do echo "pulado: $p"; done
if (( ${#falhas[@]} > 0 )); then
  for f in "${falhas[@]}"; do echo "FALHOU: $f"; done
  exit 1
fi
echo "tudo verde"
