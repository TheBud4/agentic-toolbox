#!/usr/bin/env bash
# Funções compartilhadas pelos guards: lê um comando shell como o agente o escreveu.
# Carregada com `source`; não roda sozinha. Não é um parser de shell completo:
# cobre as formas comuns, e o que escapa daqui os git hooks pegam (Claude Code).

# Quebra o comando em trechos separados por NUL, cortando em &&, ||, ;, |, & e quebra de
# linha fora de aspas. Leia com: while IFS= read -r -d '' t; do ...; done < <(trechos "$cmd")
trechos() {
  local s="$1" i c q="" cur="" n=${#1}
  for (( i = 0; i < n; i++ )); do
    c="${s:i:1}"
    if [ -n "$q" ]; then
      if [ "$q" = '"' ] && [ "$c" = '\' ]; then cur+="$c${s:i+1:1}"; i=$((i + 1)); continue; fi
      cur+="$c"; [ "$c" = "$q" ] && q=""
      continue
    fi
    case "$c" in
      '\') cur+="$c${s:i+1:1}"; i=$((i + 1)) ;;   # \x fora de aspas simples: x é literal
      "'"|'"') q="$c"; cur+="$c" ;;
      ';'|$'\n') printf '%s\0' "$cur"; cur="" ;;
      '&'|'|')
        # 2>&1, >&2 e &> são redirecionamento, não separador.
        if [ "$c" = '&' ] && { [[ "${s:i-1:1}" == [\<\>] ]] || [ "${s:i+1:1}" = '>' ]; }; then
          cur+="$c"
        else
          [ "${s:i+1:1}" = "$c" ] && i=$((i + 1))
          printf '%s\0' "$cur"; cur=""
        fi ;;
      *) cur+="$c" ;;
    esac
  done
  printf '%s\0' "$cur"
}

# Preenche o array global TOKENS com as palavras de um trecho, respeitando aspas.
# Aspas sem par: cai para a separação por espaço.
tokenizar() {
  local saida
  if saida="$(printf '%s\n' "$1" | xargs -r -n1 printf '%s\n' 2>/dev/null)"; then :; else
    saida="$(printf '%s\n' "$1" | tr -s ' \t' '\n')"
  fi
  TOKENS=()
  [ -n "$saida" ] && mapfile -t TOKENS <<<"$saida"
  # Redirecionamentos não são argumentos: 2>&1, >log, 2> log, &>log, <in.
  local -a limpos=()
  local k=0 t
  while (( k < ${#TOKENS[@]} )); do
    t="${TOKENS[k]}"
    if [[ "$t" =~ ^[0-9]*(\>\>?|\<|\&\>)$ ]]; then k=$((k + 2)); continue; fi
    if [[ "$t" =~ ^[0-9]*(\>\>?|\<|\&\>)[^[:space:]]+$ ]]; then k=$((k + 1)); continue; fi
    limpos+=("$t"); k=$((k + 1))
  done
  TOKENS=("${limpos[@]}")
  # Tira subshell/grupo, atribuições de ambiente e prefixos que só repassam o comando
  # (FOO=1 env -i command sudo -u x git ...), com as flags deles.
  local prefixo=0
  while (( ${#TOKENS[@]} > 0 )); do
    case "${TOKENS[0]}" in
      '('|'{'|'!') TOKENS=("${TOKENS[@]:1}") ;;
      '('*) TOKENS[0]="${TOKENS[0]#(}" ;;
      [A-Za-z_]*=*) TOKENS=("${TOKENS[@]:1}") ;;
      env|command|exec|nice|nohup|time|sudo|doas|xargs|stdbuf|timeout) prefixo=1; TOKENS=("${TOKENS[@]:1}") ;;
      -*) if (( prefixo )); then TOKENS=("${TOKENS[@]:1}"); else break; fi ;;
      [0-9]*) if (( prefixo )); then TOKENS=("${TOKENS[@]:1}"); else break; fi ;;  # timeout 10, nice -n 5
      *) break ;;
    esac
  done
  # /usr/bin/git → git; ")" ou "}" que fecha subshell/grupo sai do último token.
  if (( ${#TOKENS[@]} > 0 )); then
    TOKENS[0]="${TOKENS[0]##*/}"
    local u=$(( ${#TOKENS[@]} - 1 ))
    TOKENS[u]="${TOKENS[u]%%[)\}]}"
  fi
  return 0
}

# Resolve um caminho relativo a um diretório base.
resolver_dir() {
  local base="$1" alvo="$2"
  # O ~ é literal: veio do texto do comando, sem expansão.
  # shellcheck disable=SC2088
  case "$alvo" in
    "~"|"~/"*) alvo="$HOME${alvo#\~}" ;;
    /*) ;;
    *) alvo="$base/$alvo" ;;
  esac
  realpath -m "$alvo"
}

# Para TOKENS que começam com `git`: pula as opções globais e define
#   GIT_DIR_CMD (diretório efetivo, após -C), GIT_SUB (subcomando) e GIT_ARGS (resto).
# $1 = diretório atual do trecho.
analisar_git() {
  local i=1 t
  GIT_DIR_CMD="$1"; GIT_SUB=""; GIT_ARGS=()
  while (( i < ${#TOKENS[@]} )); do
    t="${TOKENS[i]}"
    case "$t" in
      -C) GIT_DIR_CMD="$(resolver_dir "$GIT_DIR_CMD" "${TOKENS[i+1]:-.}")"; i=$((i + 2)) ;;
      -c|--git-dir|--work-tree|--namespace|--config-env) i=$((i + 2)) ;;
      -*) i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  GIT_SUB="${TOKENS[i]:-}"
  GIT_ARGS=("${TOKENS[@]:i+1}")
}

# Letras de opção curta que levam valor, por subcomando (o valor vem colado ou no token seguinte).
letras_com_valor() {
  case "$GIT_SUB" in
    merge|pull) printf 'mFsX' ;;
    branch) printf 'tu' ;;
    *) printf 'mFCct' ;;  # commit e o resto
  esac
}
OPCOES_LONGAS_COM_VALOR='^(--author|--date|--message|--file|--template|--cleanup|--fixup|--squash|--trailer|--reuse-message|--reedit-message|--strategy|--strategy-option|--set-upstream-to|--track)$'

# Imprime as flags de GIT_ARGS, uma por linha: cada letra de um grupo curto vira "-x"
# (-am"msg" → -a, -m), longas saem como estão; valores de opção (-m "texto") ficam de fora.
flags_git() {
  local i=0 t j l com_valor
  com_valor="$(letras_com_valor)"
  while (( i < ${#GIT_ARGS[@]} )); do
    t="${GIT_ARGS[i]}"
    i=$((i + 1))
    [ "$t" = "--" ] && break
    if [[ "$t" == --* ]]; then
      printf '%s\n' "${t%%=*}"
      [[ "$t" != *=* && "$t" =~ $OPCOES_LONGAS_COM_VALOR ]] && i=$((i + 1))
      continue
    fi
    [[ "$t" == -?* ]] || continue
    for (( j = 1; j < ${#t}; j++ )); do
      l="${t:j:1}"
      printf -- '-%s\n' "$l"
      if [[ "$com_valor" == *"$l"* ]]; then
        # Valor colado (-mtexto) ou no próximo token (-m texto).
        (( j == ${#t} - 1 )) && i=$((i + 1))
        break
      fi
    done
  done
}

# Verdadeiro se a flag curta -$1 aparece (sozinha ou num grupo como -am).
tem_flag_curta() {
  # Sem pipe: com pipefail, "flags_git | grep -q" dava falso quando o grep saía antes (SIGPIPE).
  local flags
  flags="$(flags_git)"
  grep -qxF -- "-$1" <<<"$flags"
}

# Verdadeiro se a flag longa $1 aparece.
tem_flag_longa() {
  local flags
  flags="$(flags_git)"
  grep -qxF -- "$1" <<<"$flags"
}

# Raiz principal do repo (igual em todos os worktrees). Fora de um repo, devolve $1.
raiz_principal() {
  local common
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -n "$common" ]; then dirname "$common"; else printf '%s\n' "$1"; fi
}
