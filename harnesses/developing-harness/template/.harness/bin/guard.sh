#!/usr/bin/env bash
# PreToolUse: travas reais do developing-harness (Claude Code e Antigravity).
#   Claude Code: guard.sh                (bloqueia com exit 2)
#   Antigravity: guard.sh --antigravity  (responde JSON {"decision":"allow"|"deny"})
# Edição de arquivo (Edit/Write):
#   1. nada em .harness/locks/ (as travas são do usuário; testes se travam com travar-testes.sh)
#   2. nenhum teste travado (.harness/locks/testes-travados.d/* e o legado testes-travados)
# Comando shell:
#   3. escrever em .harness/locks/ ou num teste travado
#   4. desligar os git hooks: mudar HARNESS_AGENT, env -i/-u, core.hooksPath, GIT_CONFIG_*,
#      .git/ (ler é livre: git config --get core.hooksPath)
#   5. --no-verify, git commit -n, git branch -D / --delete --force
#   6b. mexer no upstream da main (update-ref, config branch.main.*, branch -u, fetch x:y),
#      que a exceção "igual ao upstream" do reference-transaction aceitaria
#   6. commit, merge, rebase, cherry-pick, revert ou am na main/master sem
#      .harness/locks/main-liberado (< 10 min)
#   7. git push para main/master no remoto (HEAD:main, feat:main, --all, --mirror, --delete main)
#      sem .harness/locks/main-liberado. Push de branch de trabalho é livre.
# Os git hooks de .harness/git-hooks/ repetem 6 e 7 dentro do próprio git (onde nenhuma
# forma de invocação escapa) quando HARNESS_AGENT=1. Este script cobre o Antigravity,
# que não define essa variável, e os casos que o git não vê.
set -euo pipefail

ag=0; [ "${1:-}" = "--antigravity" ] && ag=1

permitir() { [ "$ag" = 1 ] && echo '{"decision":"allow"}'; exit 0; }
bloquear() {
  if [ "$ag" = 1 ]; then
    if command -v jq >/dev/null 2>&1; then
      jq -cn --arg r "$1" '{decision:"deny",reason:$r}'
    else
      echo '{"decision":"deny","reason":"guard.sh: instale o jq para o bloqueio funcionar."}'
    fi
    exit 0
  fi
  echo "$1" >&2
  exit 2
}

command -v jq >/dev/null 2>&1 || bloquear "guard.sh: instale o jq para o bloqueio funcionar."

# shellcheck source=lib-shell.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-shell.sh"

in="$(cat || true)"
if [ "$ag" = 1 ]; then
  root="$(jq -r '.workspacePaths[0] // empty' <<<"$in" 2>/dev/null || true)"
  file="$(jq -r '.toolCall.args.Path // .toolCall.args.TargetFile // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.toolCall.args.CommandLine // empty' <<<"$in" 2>/dev/null || true)"
else
  root="${CLAUDE_PROJECT_DIR:-$PWD}"
  file="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$in" 2>/dev/null || true)"
  cmd="$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null || true)"
fi

[ -n "$root" ] || root="$PWD"
root="$(realpath -m "$root")"
# As travas ficam na raiz principal: vale a mesma de qualquer worktree.
main="$(raiz_principal "$root")"
locks="$main/.harness/locks"
eh_repo=0; git -C "$root" rev-parse --git-dir >/dev/null 2>&1 && eh_repo=1

liberado() { [ -n "$(find "$locks/$1" -mmin -10 2>/dev/null || true)" ]; }

# Caminhos travados, um por linha, com marca: "G <glob>" (legado testes-travados) ou
# "L <caminho>" (testes-travados.d/*, comparado como texto: app/[id]/x.test.tsx é literal).
travados() {
  if [ -s "$locks/testes-travados" ]; then
    sed -E 's/\r$//' "$locks/testes-travados" | grep -vE '^[[:space:]]*(#|$)' | sed 's/^/G /' || true
  fi
  local f
  for f in "$locks"/testes-travados.d/*; do
    [ -f "$f" ] && sed -E 's/\r$//; s/^[0-9a-f]{64}  /L /' "$f"
  done
  return 0
}

# Verdadeiro se $1 (relativo ao worktree) é um teste travado. Com $2 = 1, também se
# $1 é um glob que pega um travado; com $3 = 1 (apagar/mover), se é uma pasta que contém um.
eh_travado() {
  local rel="$1" glob="${2:-0}" apaga="${3:-0}" tipo pat
  while read -r tipo pat; do
    [ -n "$pat" ] || continue
    if [ "$tipo" = L ]; then
      [ "$rel" = "$pat" ] && return 0
    else
      # shellcheck disable=SC2053
      [[ "$rel" == $pat ]] && return 0
    fi
    # shellcheck disable=SC2053
    [ "$glob" = 1 ] && [[ "$pat" == $rel ]] && return 0
    [ "$apaga" = 1 ] && [[ "$pat" == "$rel"/* || "$rel" == "." ]] && return 0
  done < <(travados)
  return 1
}

# Worktree (toplevel) que contém o diretório $1; fora de repo, a raiz do projeto.
toplevel_de() {
  git -C "$1" rev-parse --show-toplevel 2>/dev/null || printf '%s\n' "$root"
}

# Verdadeiro se o diretório $1 está fora deste projeto: outro repo, ou fora da raiz sem git.
fora_do_projeto() {
  if (( eh_repo )); then
    [ "$(raiz_principal "$1")" != "$main" ]
  else
    case "$1/" in "$root"/*) return 1 ;; *) return 0 ;; esac
  fi
}

# --- Edição de arquivo ---
if [ -n "$file" ]; then
  file="${file//\\//}"
  case "$file" in /*) ;; *) file="$root/$file" ;; esac
  file="$(realpath -m "$file")"
  dir="$(dirname "$file")"
  while [ ! -d "$dir" ]; do dir="$(dirname "$dir")"; done
  case "$file" in
    "$main/.git"|"$main/.git/"*) bloquear "Bloqueado: .git/ é do git e do usuário (config, hooks)." ;;
  esac
  # Arquivo de outro repositório (ou fora da raiz): as travas deste não se aplicam.
  fora_do_projeto "$dir" && permitir
  # Relativo ao worktree que contém o arquivo: tests/x vale na raiz e em .worktrees/<t>/.
  rel="$(realpath -m --relative-to="$(toplevel_de "$dir")" "$file")"

  case "$rel" in
    .harness/locks/*)
      bloquear "Bloqueado: .harness/locks/ é do usuário. Para travar testes, rode .harness/bin/travar-testes.sh <id> <arquivos>." ;;
    .git|.git/*) bloquear "Bloqueado: .git é do git e do usuário." ;;
  esac

  if eh_travado "$rel"; then
    bloquear "Bloqueado (Teste Travado): $rel está travado. Não altere o teste para fazê-lo passar; se a spec estiver errada, pare e peça ao usuário para destravar."
  fi
  permitir
fi

[ -n "$cmd" ] || permitir

# --- Comando shell: checagens no texto inteiro ---
MSG_HOOKS="Bloqueado: HARNESS_AGENT, core.hooksPath e .git/ ligam os git hooks do harness. Só o usuário muda (ler é livre)."
if grep -qE 'HARNESS_AGENT[[:space:]]*=|(unset|export|declare|typeset|readonly|local)[[:space:]].*HARNESS_AGENT|GIT_CONFIG_(COUNT|KEY|VALUE|PARAMETERS|GLOBAL|SYSTEM|NOSYSTEM)' <<<"$cmd"; then
  bloquear "$MSG_HOOKS"
fi
# env -i / -u / - limpam o ambiente (e o HARNESS_AGENT junto).
if grep -qE '(^|[^[:alnum:]_./-])env([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[a-zA-Z]*[iu][a-zA-Z]*|--ignore-environment|--unset(=[^[:space:]]*)?|-)([[:space:]]|$)' <<<"$cmd"; then
  bloquear "$MSG_HOOKS"
fi
# Interpretador escrevendo trava: o parser de shell não enxerga dentro de python -c, node -e...
if grep -qE '(^|[^[:alnum:]_-])(python[0-9.]*|node|deno|bun|ruby|perl|php|awk|gawk|lua|tclsh|(ba|z|da|k)?sh[[:space:]]+-c)([[:space:]]|$)' <<<"$cmd" &&
   grep -qE 'main-liberado|testes-travados|\.harness/locks|\.git/(config|hooks)' <<<"$cmd"; then
  bloquear "Bloqueado: interpretador citando travas ou .git/. Leia com cat/ls; as travas são do usuário."
fi

if grep -qE '(^|[^[:alnum:]_-])git([[:space:]]|$)' <<<"$cmd" && grep -qE -- '--no-verify' <<<"$cmd"; then
  bloquear "Bloqueado: --no-verify pula os git hooks do harness."
fi

# Verdadeiro se escrever em $1 (caminho absoluto) mexe numa trava, em .git/ ou num teste
# travado. $2 = 1 quando o comando apaga ou move (rm, mv, rsync): aí também vale apagar uma
# pasta que contém travas ou testes travados.
alvo_protegido() {
  local abs="$1" apaga="$2" dir rel glob=0
  case "$abs" in
    "$main/.harness/locks"|"$main/.harness/locks/"*|*/.harness/locks|*/.harness/locks/*) return 0 ;;
    "$main/.git"|"$main/.git/"*) return 0 ;;
  esac
  if [ "$apaga" = 1 ] && [[ "$main/.harness/locks" == "$abs"/* ]]; then return 0; fi
  dir="$(dirname "$abs")"
  while [ ! -d "$dir" ]; do dir="$(dirname "$dir")"; done
  fora_do_projeto "$dir" && return 1
  rel="$(realpath -m --relative-to="$(toplevel_de "$dir")" "$abs")"
  [[ "$rel" == *[\*\?\[]* ]] && glob=1
  eh_travado "$rel" "$glob" "$apaga"
}

# Alvos de escrita de um trecho, um por linha: o que vem depois de > ou >> e os
# argumentos de comandos que escrevem. Imprime "1" ou "0" (apaga?) antes de cada alvo.
alvos_escrita() {
  local trecho="$1" a
  grep -oE '(^|[^0-9&<>])[0-9]*>>?[[:space:]]*[^[:space:];&|<>]+' <<<"$trecho" |
    sed -E 's/^[^>]*>>?[[:space:]]*//; s/^/0 /' | grep -vE '^0 (&|/dev/)' || true
  case "${TOKENS[0]:-}" in
    rm|mv|rsync|unlink) for a in "${TOKENS[@]:1}"; do [[ "$a" == -* ]] || printf '1 %s\n' "$a"; done ;;
    touch|tee|cp|ln|install|truncate|chmod|chown)
      for a in "${TOKENS[@]:1}"; do [[ "$a" == -* ]] || printf '0 %s\n' "$a"; done ;;
    dd) for a in "${TOKENS[@]:1}"; do [[ "$a" == of=* ]] && printf '0 %s\n' "${a#of=}"; done ;;
    sed|perl)
      if grep -qE '^(-[a-zA-Z]*i|--in-place)' <<<"$(printf '%s\n' "${TOKENS[@]:1}")"; then
        for a in "${TOKENS[@]:1}"; do [[ "$a" == -* ]] || printf '0 %s\n' "$a"; done
      fi ;;
  esac
}

# --- Comando shell: trecho a trecho, acompanhando cd e troca de branch ---
cwd="$root"
branch_simulada=""
dir_simulado=""
branch_em() {
  if [ -n "$branch_simulada" ] && [ "$dir_simulado" = "$(toplevel_de "$1")" ]; then
    printf '%s\n' "$branch_simulada"
  else
    git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null || true
  fi
}

while IFS= read -r -d '' trecho; do
  tokenizar "$trecho"
  (( ${#TOKENS[@]} > 0 )) || continue

  while read -r apaga alvo; do
    [ -n "$alvo" ] || continue
    if alvo_protegido "$(resolver_dir "$cwd" "$alvo")" "$apaga"; then
      bloquear "Bloqueado: o comando escreve em $alvo, que é trava do usuário ou teste travado (leitura é livre). Para travar testes, rode .harness/bin/travar-testes.sh <id> <arquivos>; para mudar um teste travado, peça ao usuário."
    fi
  done < <(alvos_escrita "$trecho")

  if [ "${TOKENS[0]}" = "cd" ]; then
    cwd="$(resolver_dir "$cwd" "${TOKENS[1]:-$HOME}")"
    continue
  fi
  [ "${TOKENS[0]}" = "git" ] || continue

  analisar_git "$cwd"
  gdir="$GIT_DIR_CMD"
  branch="$(branch_em "$gdir")"

  case "$GIT_SUB" in
    checkout|switch)
      nova=""
      i=0
      while (( i < ${#GIT_ARGS[@]} )); do
        a="${GIT_ARGS[i]}"
        case "$a" in
          -b|-B|-c|-C|--create|--force-create|--orphan) nova="${GIT_ARGS[i+1]:-}"; break ;;
          --) break ;;
          -*) ;;
          *) if [ "$a" = main ] || [ "$a" = master ] || git -C "$gdir" show-ref --verify -q "refs/heads/$a" 2>/dev/null; then nova="$a"; fi; break ;;
        esac
        i=$((i + 1))
      done
      if [ -n "$nova" ]; then branch_simulada="$nova"; dir_simulado="$(toplevel_de "$gdir")"; fi
      ;;
    commit|merge|rebase|cherry-pick|revert|am)
      if [ "$GIT_SUB" = commit ] && grep -qiE 'Co-Authored-By:' <<<"$trecho"; then
        bloquear "Bloqueado: não inclua trailer 'Co-Authored-By' em mensagens de commit."
      fi
      if [ "$GIT_SUB" = commit ] && tem_flag_curta n; then
        bloquear "Bloqueado: git commit -n pula os git hooks do harness."
      fi
      if { [ "$branch" = main ] || [ "$branch" = master ]; } && ! liberado main-liberado; then
        bloquear "Bloqueado: '$GIT_SUB' na $branch exige liberação do usuário (touch .harness/locks/main-liberado, vale 10 min). Para trabalhar, crie uma branch: git switch -c feat/<id>-<slug>"
      fi
      ;;
    config)
      # Ler é livre (git config --get core.hooksPath); escrever hooksPath ou o upstream da main, não.
      if grep -qxE -- '-e|--edit' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")"; then bloquear "$MSG_HOOKS"; fi
      chave="$(printf '%s\n' "${GIT_ARGS[@]}" | grep -vE '^-' | head -n 1 || true)"
      leitura=0
      grep -qxE -- '--get|--get-all|--get-regexp|--list|-l|--show-origin|--show-scope|--name-only' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")" && leitura=1
      if [ "$(printf '%s\n' "${GIT_ARGS[@]}" | grep -vcE '^-' || true)" -le 1 ] &&
         ! grep -qE -- '^--(unset|unset-all|replace-all|add|rename-section|remove-section)$' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")"; then
        leitura=1
      fi
      if (( ! leitura )) && grep -qiE '^core\.hookspath$|^branch\.(main|master)\.' <<<"$chave"; then
        bloquear "$MSG_HOOKS"
      fi
      ;;
    update-ref)
      bloquear "Bloqueado: git update-ref mexe em refs direto (inclusive no upstream da main). Use commit/merge numa branch."
      ;;
    fetch)
      refspecs="$(grep -vE '^-' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")" || true)"
      if grep -qF ':' <<<"$refspecs"; then
        bloquear "Bloqueado: git fetch com refspec <origem>:<destino> pode reescrever a main ou o upstream dela. Use git fetch [remoto]."
      fi
      ;;
    reset)
      if { [ "$branch" = main ] || [ "$branch" = master ]; } && ! liberado main-liberado &&
         ! grep -qE '^(origin/(main|master)|@\{u(pstream)?\}|(main|master)@\{u(pstream)?\})$' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")"; then
        bloquear "Bloqueado: git reset na $branch só para o upstream (git reset --hard origin/$branch) ou com main-liberado."
      fi
      ;;
    push)
      # Livre, menos atingir main/master no remoto (o pre-push repete isso dentro do git).
      if ! liberado main-liberado; then
        destinos="$(printf '%s\n' "${GIT_ARGS[@]}" | grep -vE '^-' | tail -n +2 || true)"  # 1º = remoto
        if tem_flag_longa --all || tem_flag_longa --mirror ||
           grep -qE '(^|:|/)(main|master)$|^\+?(main|master)(:|$)' <<<"$destinos" ||
           { [ -z "$destinos" ] && { [ "$branch" = main ] || [ "$branch" = master ]; }; }; then
          bloquear "Bloqueado: push para main/master no remoto só por PR (Squash & Merge do usuário) ou com main-liberado. Faça push da sua branch: git push -u origin <branch>"
        fi
      fi
      ;;
    branch)
      if tem_flag_curta D || { { tem_flag_curta d || tem_flag_longa --delete; } && { tem_flag_curta f || tem_flag_longa --force; }; }; then
        bloquear "Bloqueado: use 'git branch -d' (apaga só branches mescladas). Apagar à força exige ação do usuário."
      fi
      # Upstream, força, renomear ou copiar envolvendo a main.
      if grep -qE '(^|[=/])(main|master)$' <<<"$(printf '%s\n' "${GIT_ARGS[@]}")" &&
         { tem_flag_curta u || tem_flag_curta t || tem_flag_curta f || tem_flag_curta m || tem_flag_curta M ||
           tem_flag_curta c || tem_flag_curta C || tem_flag_longa --set-upstream-to ||
           tem_flag_longa --unset-upstream || tem_flag_longa --track || tem_flag_longa --force; }; then
        bloquear "Bloqueado: git branch com -u/-f/-m/-c na main mexe no upstream ou na própria main. Peça ao usuário."
      fi
      ;;
  esac
done < <(trechos "$cmd")

permitir
