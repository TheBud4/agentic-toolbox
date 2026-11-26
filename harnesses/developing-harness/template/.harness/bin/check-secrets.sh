#!/usr/bin/env bash
# Varre arquivos (ou stdin) atrás de segredos e PII antes de publicar issues ou commitar.
# Uso: check-secrets.sh <arquivo1> [arquivo2 ...]  (ou `-` / sem args para stdin)
# Sai 0 se limpo, 1 se encontrar achados, 2 se arquivo ausente (nunca imprime o valor do segredo).
set -euo pipefail

achados=0

# Padrões por categoria (ERE). Prefixos de token exigem início ou caractere fora de [A-Za-z0-9_-].
RE_PRIVATE_KEY='-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----'
RE_TOKEN='(^|[^A-Za-z0-9_-])(AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|(sk|rk)_(live|test)_[0-9A-Za-z]{16,}|AIza[0-9A-Za-z_-]{35}|xox[baprs]-[0-9A-Za-z_-]{10,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})'
RE_ASSIGN='(password|senha|secret|token|api[_-]?key|signing[_-]?key)([_-][a-z0-9_-]+)?"?[[:space:]]*(:=|=|:[[:space:]])[[:space:]]*["'\''`]?[^[:space:]"'\''`]{8,}'
RE_EMAIL='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}:?'

# Descarta apenas o valor casado quando for placeholder ou referência de ambiente.
RE_PLACEHOLDER='(<[^>]+>|YOUR_[A-Z_]+|CHANGEME|REPLACE_ME|example\.(com|org|net)|noreply@github\.com|@localhost)'
RE_REF='^(process\.env\.|import\.meta\.env\.|os\.environ|os\.Getenv|([A-Za-z0-9_.:]*[.:])?getenv\(|([A-Za-z0-9_:]*::)?env::var|System\.getenv|\$\{[^}]+\}|\$[A-Za-z_][A-Za-z0-9_]*([^A-Za-z0-9_]|$))'

varrer_categoria() {
  local label="$1" tmp="$2" cat="$3" flags="$4" regex="$5"
  local hits entry line_no val rhs prev_line=""

  hits="$(grep "$flags" -- "$regex" "$tmp" || true)"
  [ -n "$hits" ] || return 0

  while IFS= read -r entry; do
    line_no="${entry%%:*}"
    val="${entry#*:}"
    val="${val%$'\r'}"
    [ "$line_no" = "$prev_line" ] && continue

    case "$cat" in
      email_pii)
        # Usuário git@ (git@host:org/repo, ssh://git@host/org/repo) não é e-mail de pessoa
        if grep -qiE -- '^git@' <<<"$val"; then
          continue
        fi
        ;;
    esac

    if grep -qiE -- "$RE_PLACEHOLDER" <<<"$val"; then
      continue
    fi

    echo "$label:$line_no [$cat]" >&2
    achados=$((achados + 1))
    prev_line="$line_no"
  done <<<"$hits"
}

# Atribuições se sobrepõem ("senha: password = valor"): varre cada linha em sequência e,
# ao descartar um casamento, recomeça logo depois da palavra-chave, não depois do valor.
varrer_atribuicoes() {
  local label="$1" tmp="$2" entry line_no resto m chave rhs
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    line_no="${entry%%:*}"
    resto="${entry#*:}"
    resto="${resto%$'\r'}"
    while m="$(grep -oiE -- "$RE_ASSIGN" <<<"$resto" | head -n 1)" && [ -n "$m" ]; do
      chave="$(grep -oiE -- '^(password|senha|secret|token|api[_-]?key|signing[_-]?key)' <<<"$m")"
      rhs="${m#*[=:]}"
      rhs="${rhs#=}"  # := (Go)
      rhs="${rhs#"${rhs%%[![:space:]]*}"}"
      case "$rhs" in \"*|\'*|\`*) rhs="${rhs#?}" ;; esac
      if grep -qE -- "$RE_REF" <<<"$rhs" ||
         grep -qiE -- '^(password|senha|secret|token|api[_-]?key|signing[_-]?key)$' <<<"${rhs%%[[:space:]\"\'\`]*}" ||
         grep -qiE -- "$RE_PLACEHOLDER" <<<"$rhs"; then
        # Recomeça depois da primeira ocorrência da chave casada.
        resto="${resto#*"$chave"}"
        continue
      fi
      echo "$label:$line_no [segredo_atribuido]" >&2
      achados=$((achados + 1))
      break
    done
  done <<<"$(grep -niE -- "$RE_ASSIGN" "$tmp" || true)"
}

varrer_texto() {
  local label="$1"
  local tmp="$2"

  varrer_categoria "$label" "$tmp" "private_key"       "-noE"  "$RE_PRIVATE_KEY"
  varrer_categoria "$label" "$tmp" "token_ou_chave"    "-noE"  "$RE_TOKEN"
  varrer_atribuicoes "$label" "$tmp"
  varrer_categoria "$label" "$tmp" "email_pii"         "-noE"  "$RE_EMAIL"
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
