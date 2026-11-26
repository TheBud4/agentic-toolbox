#!/usr/bin/env bash
# Copia os scripts de harnesses/_shared/bin/ para o .harness/bin/ de cada harness.
# A instalação copia o template para o projeto, por isso cada template guarda uma cópia
# real (um symlink quebraria lá). Edite só em _shared/ e rode este script.
#   scripts/sync-shared.sh          copia
#   scripts/sync-shared.sh --check  só confere; sai 1 se alguma cópia divergir
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fonte="$raiz/harnesses/_shared/bin"
harnesses=(developing-harness learning-harness)
checar=0; [ "${1:-}" = "--check" ] && checar=1

divergentes=0
for h in "${harnesses[@]}"; do
  destino="$raiz/harnesses/$h/template/.harness/bin"
  for f in "$fonte"/*; do
    alvo="$destino/$(basename "$f")"
    if cmp -s "$f" "$alvo"; then continue; fi
    if (( checar )); then
      echo "divergente: harnesses/$h/template/.harness/bin/$(basename "$f") (edite em harnesses/_shared/bin/ e rode scripts/sync-shared.sh)" >&2
      divergentes=$((divergentes + 1))
    else
      cp "$f" "$alvo"
      chmod +x "$alvo"
      echo "copiado: $h/$(basename "$f")"
    fi
  done
done

(( divergentes == 0 ))
