#!/usr/bin/env bash
# Varre arquivos (ou stdin) atrás de segredos e PII antes de publicar issues ou commitar.
# Uso: check-secrets.sh <arquivo1> [arquivo2 ...]  (ou `-` / sem args para stdin)
# Sai 0 se limpo, 1 se encontrar achados (nunca imprime o valor do segredo).
set -euo pipefail

achados=0

varrer_texto() {
  local label="$1"
  local tmp="$2"
  local hits line_no line

  # Pré-filtro rápido por arquivo (evita spawn de grep por linha)
  hits="$(grep -niE -- '(-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|(password|senha|secret|token|api[_-]?key|signing[_-]?key)([_-][a-z0-9_-]+)?"?[[:space:]]*(=|:[[:space:]])[[:space:]]*["'\'']?[^[:space:]"'\''<>$]{8,}|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})' "$tmp" || true)"
  [ -n "$hits" ] || return 0

  while IFS= read -r entry; do
    line_no="${entry%%:*}"
    line="${entry#*:}"

    # Ignora placeholders óbvios
    if grep -qiE -- '(<[^>]+>|YOUR_[A-Z_]+|CHANGEME|REPLACE_ME|example\.(com|org|net)|noreply@github\.com|@localhost)' <<<"$line"; then
      continue
    fi

    if grep -qE -- '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----' <<<"$line"; then
      echo "$label:$line_no [private_key]" >&2
      achados=$((achados + 1))
    elif grep -qE -- '(AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})' <<<"$line"; then
      echo "$label:$line_no [token_ou_chave]" >&2
      achados=$((achados + 1))
    elif grep -qiE -- '(password|senha|secret|token|api[_-]?key|signing[_-]?key)([_-][a-z0-9_-]+)?"?[[:space:]]*(=|:[[:space:]])[[:space:]]*["'\'']?[^[:space:]"'\''<>$]{8,}' <<<"$line"; then
      echo "$label:$line_no [segredo_atribuido]" >&2
      achados=$((achados + 1))
    elif grep -qE -- '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' <<<"$line"; then
      echo "$label:$line_no [email_pii]" >&2
      achados=$((achados + 1))
    fi
  done <<<"$hits"
}

if [ "$#" -eq 0 ] || [ "${1:-}" = "-" ]; then
  tmp_in="$(mktemp)"
  trap 'rm -f "$tmp_in"' EXIT
  cat > "$tmp_in"
  varrer_texto "stdin" "$tmp_in"
else
  for f in "$@"; do
    if [ ! -f "$f" ]; then
      echo "check-secrets: arquivo não encontrado: $f" >&2
      exit 2
    fi
    varrer_texto "$f" "$f"
  done
fi

if (( achados > 0 )); then
  echo "check-secrets: $achados possível(is) segredo(s)/PII encontrado(s). Remova antes de prosseguir." >&2
  exit 1
fi

exit 0
