#!/usr/bin/env bash
# Confere que cada skill dos harnesses tem o stub do Claude Code.
# A fonte de um skill é harnesses/<h>/template/.agents/skills/<nome>/SKILL.md (lida pelo
# Antigravity); o Claude Code lê harnesses/<h>/template/.claude/skills/<nome>/SKILL.md, um stub
# que aponta para a fonte. Também acusa stub órfão (fonte apagada ou renomeada).
# Uso: check-skills.sh [raiz]   (padrão: a raiz deste repositório)
# Sai 1 e lista o que falta; sai 0 se tudo bate.
set -euo pipefail

raiz="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
problemas=0

for fonte in "$raiz"/harnesses/*/template/.agents/skills/*/SKILL.md; do
  [ -f "$fonte" ] || continue
  nome="$(basename "$(dirname "$fonte")")"
  template="${fonte%/.agents/skills/*}"
  stub="$template/.claude/skills/$nome/SKILL.md"
  if [ ! -f "$stub" ] || ! grep -qF ".agents/skills/$nome/SKILL.md" "$stub"; then
    echo "faltando: ${stub#"$raiz"/} (stub que aponta para .agents/skills/$nome/SKILL.md)" >&2
    problemas=$((problemas + 1))
  fi
done

for stub in "$raiz"/harnesses/*/template/.claude/skills/*/SKILL.md; do
  [ -f "$stub" ] || continue
  nome="$(basename "$(dirname "$stub")")"
  template="${stub%/.claude/skills/*}"
  if [ ! -f "$template/.agents/skills/$nome/SKILL.md" ]; then
    echo "órfão: ${stub#"$raiz"/} (não existe .agents/skills/$nome/SKILL.md)" >&2
    problemas=$((problemas + 1))
  fi
done

(( problemas == 0 ))
