#!/usr/bin/env bash
# Confere que cada skill dos harnesses tem o stub do Claude Code.
# A fonte de um skill é harnesses/<h>/template/.agents/skills/<nome>/SKILL.md (lida pelo
# Antigravity); o Claude Code lê harnesses/<h>/template/.claude/skills/<nome>/SKILL.md, um stub
# que aponta para a fonte. Sai 1 e lista o que falta; sai 0 se tudo bate.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

(( problemas == 0 ))
