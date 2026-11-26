#!/usr/bin/env bash
# Suíte de testes automatizados para os hooks do developing-harness (Claude Code + Antigravity).
set -euo pipefail

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TPL="$HARNESS_DIR/template"
BIN="$TPL/.harness/bin"

pass=0
fail=0

ok()   { pass=$((pass + 1)); }
nok()  { echo "FAIL: $1" >&2; fail=$((fail + 1)); }

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then ok; else nok "$name (esperado='$expected', obtido='$actual')"; fi
}

assert_contains() {
  local name="$1" needle="$2" haystack="$3"
  if grep -qF -- "$needle" <<<"$haystack"; then ok; else nok "$name (esperava conter '$needle' em: $haystack)"; fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# HOME isolado: os scripts leem ~/.claude/settings.json e ~/.harness/perfil.md.
export HOME="$TMP/home"
mkdir -p "$HOME"

# Prepara um repo git temporário a partir do template
PROJ="$TMP/proj"
mkdir -p "$PROJ"
cp -a "$TPL/." "$PROJ/"
git -C "$PROJ" init -b main >/dev/null 2>&1
git -C "$PROJ" config user.email "dev@example.com"
git -C "$PROJ" config user.name "Dev"
git -C "$PROJ" add AGENTS.md
git -C "$PROJ" commit -m "init" >/dev/null 2>&1

# 0. JSONs válidos e sintaxe bash limpa
jq . "$TPL/.claude/settings.json" >/dev/null && ok || nok "settings.json inválido"
jq . "$TPL/.agents/hooks.json" >/dev/null && ok || nok "hooks.json inválido"
for s in "$BIN"/*.sh; do
  bash -n "$s" && ok || nok "sintaxe inválida em $(basename "$s")"
done

# 1. guard.sh — commit na main bloqueado (Claude Code + Antigravity)
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git commit -m \"feat: x\""}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia commit na main (CC)" "2" "$rc"

out="$( "$BIN/guard.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"run_command\",\"args\":{\"CommandLine\":\"git commit -m 'x'\"}}}" )"
assert_eq "guard: bloqueia commit na main (AG)" "deny" "$(jq -r .decision <<<"$out")"

# 2. guard.sh — commit em feature branch permitido; Co-Authored-By bloqueado
git -C "$PROJ" checkout -b feat/1-teste >/dev/null 2>&1
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git commit -m \"feat: x\""}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera commit em feature branch (CC)" "0" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git commit -m \"feat: x\n\nCo-Authored-By: Bot <b@x.com>\""}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia Co-Authored-By (CC)" "2" "$rc"

# 3. guard.sh — git branch -D bloqueado, -d liberado
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git branch -D velha"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia git branch -D" "2" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git branch -d velha"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera git branch -d" "0" "$rc"

# 4. guard.sh — push da branch de trabalho é livre; push para a main do remoto, não
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git push -u origin feat/1-teste"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera push da branch de trabalho" "0" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git push origin HEAD:main"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia push para a main do remoto" "2" "$rc"

touch "$PROJ/.harness/locks/main-liberado"
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git push origin HEAD:main"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: push para a main com main-liberado" "0" "$rc"
rm -f "$PROJ/.harness/locks/main-liberado"

# 5. guard.sh — Teste Travado (read-only) + bloqueio de adulterar a trava
cat > "$PROJ/.harness/locks/testes-travados" <<'EOF'
# testes bloqueados na Fase 4
tests/auth_test.go
tests/api/*.spec.ts
EOF

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$PROJ/tests/auth_test.go\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia edição em teste travado (CC)" "2" "$rc"

out="$( "$BIN/guard.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"edit_file\",\"args\":{\"Path\":\"$PROJ/tests/api/login.spec.ts\"}}}" )"
assert_eq "guard: bloqueia glob de teste travado (AG)" "deny" "$(jq -r .decision <<<"$out")"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$PROJ/src/auth.go\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera código fora da trava" "0" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"rm .harness/locks/testes-travados"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia rm da trava pelo shell" "2" "$rc"

# 6. guard-add.sh — bloqueia git add cego, libera seletivo
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-add.sh" <<<'{"tool_input":{"command":"git add ."}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard-add: bloqueia git add . (CC)" "2" "$rc"

out="$( "$BIN/guard-add.sh" --antigravity <<<'{"toolCall":{"name":"run_command","args":{"CommandLine":"git add -A"}}}' )"
assert_eq "guard-add: bloqueia git add -A (AG)" "deny" "$(jq -r .decision <<<"$out")"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-add.sh" <<<'{"tool_input":{"command":"git add src/auth.go"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard-add: libera git add seletivo" "0" "$rc"

# 7. guard-vocab.sh — avisa em produção, silencia em testes e specs
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-vocab.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/src/auth.go\",\"new_string\":\"// conforme CA-01 da spec 12\"}}" )"
assert_contains "guard-vocab: avisa o modelo em código de produção (CC)" "guard-vocab:" "$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$out")"

out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-vocab.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/tests/auth_test.go\",\"new_string\":\"// CA-01: bloqueia após 5 falhas\"}}" )"
assert_eq "guard-vocab: ignora arquivos de teste" "" "$out"

out="$( "$BIN/guard-vocab.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"write_file\",\"args\":{\"Path\":\"$PROJ/README.md\",\"Content\":\"Atende RF-04\"}}}" )"
assert_eq "guard-vocab: nunca bloqueia (AG)" "allow" "$(jq -r .decision <<<"$out")"
assert_contains "guard-vocab: avisa em README (AG)" "guard-vocab:" "$(jq -r .reason <<<"$out")"

# 8. guard-orcamento.sh — handoff.md acima de 50 linhas (CC e AG)
seq 1 55 > "$PROJ/.harness/handoff.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-orcamento.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/.harness/handoff.md\"}}" )"
assert_contains "guard-orcamento: avisa o modelo acima de 50 linhas (CC)" "guard-orcamento: .harness/handoff.md" "$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$out")"

out="$( "$BIN/guard-orcamento.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_contains "guard-orcamento: injeta aviso ephemeral (AG)" "guard-orcamento: .harness/handoff.md" "$(jq -r '.injectSteps[0].ephemeralMessage // empty' <<<"$out")"

# Segunda chamada sem mudar o arquivo não repete aviso no AG
out="$( "$BIN/guard-orcamento.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_eq "guard-orcamento: não repete aviso no mesmo mtime (AG)" "{}" "$out"

# 9. check-secrets.sh — limpa placeholders, pega segredos sem vazar o valor
cat > "$TMP/clean.md" <<'EOF'
Contato de exemplo: user@example.com
Variável de senha: password = <sua-senha>
Conceito: o token expira em 15 minutos.
EOF
"$BIN/check-secrets.sh" "$TMP/clean.md" >/dev/null 2>&1 && ok || nok "check-secrets: falso positivo em arquivo limpo"

cat > "$TMP/dirty.md" <<'EOF'
api_key = "SUPERSECRETVALUE999999"
contato: joao.silva@empresa-real.com.br
-----BEGIN RSA PRIVATE KEY-----
EOF
set +e
err="$("$BIN/check-secrets.sh" "$TMP/dirty.md" 2>&1)"
rc=$?
set -e
assert_eq "check-secrets: detecta segredo, PII e chave PEM" "1" "$rc"
assert_contains "check-secrets: classifica private_key" "[private_key]" "$err"
if grep -qF "SUPERSECRETVALUE999999" <<<"$err"; then
  nok "check-secrets: vazou o valor do segredo no stderr"
else
  ok
fi

# 10. carregar.sh — injeta state, handoff e testes travados (CC e AG)
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/carregar.sh" )"
assert_contains "carregar: injeta state.json (CC)" "### state.json" "$out"
assert_contains "carregar: injeta testes travados (CC)" "tests/auth_test.go" "$out"

out="$( "$BIN/carregar.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_contains "carregar: injeta memory.md e SECURITY.md (AG)" "### SECURITY.md" "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$out")"

# 11. check-context.sh — abaixo de 40% libera; >=40% bloqueia 1x; >=55% bloqueia 1x; AG estima por bytes
T_CC="$TMP/cc.jsonl"
echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":40000,"cache_creation_input_tokens":0,"cache_read_input_tokens":20000}}}' > "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 30% permite parar (CC)" "" "$out"

echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":88000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 44% força handoff (CC)" "block" "$(jq -r .decision <<<"$out")"

# Anti-loop: segunda vez aos 44% libera
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: anti-loop após 40% (CC)" "" "$out"

# Sobe para 58%: alerta crítico 1x
echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":116000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 58% dispara alerta crítico (CC)" "block" "$(jq -r .decision <<<"$out")"

# Antigravity: estima por bytes (75% de janela de 4000 tokens = 12000 bytes)
T_AG="$TMP/transcript.jsonl"
head -c 12000 /dev/zero | tr '\0' 'a' > "$T_AG"
out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"c1\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"NO_TOOL_CALL\"}" )"
assert_eq "check-context: 75% força handoff (AG)" "continue" "$(jq -r .decision <<<"$out")"

# Antigravity: USER_CANCELED nunca é bloqueado
out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"c2\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"USER_CANCELED\"}" )"
assert_eq "check-context: respeita USER_CANCELED (AG)" "allow" "$(jq -r .decision <<<"$out")"

# Janela de contexto: [1m] nos settings, número no projeto.md e HARNESS_CONTEXT_WINDOW
T_W="$TMP/janela.jsonl"
echo '{"message":{"model":"claude-opus-5-5","usage":{"input_tokens":300000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_W"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"w1\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: sem [1m], 300k passa de 200k e bloqueia (CC)" "block" "$(jq -r .decision <<<"$out")"
mkdir -p "$PROJ/.claude"
echo '{"model":"opus[1m]"}' > "$PROJ/.claude/settings.local.json"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"w2\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: opus[1m] nos settings usa 1M (CC)" "" "$out"
rm "$PROJ/.claude/settings.local.json"
mkdir -p "$HOME/.claude" && echo '{"model":"sonnet[1m]"}' > "$HOME/.claude/settings.json"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"w3\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: [1m] nos settings do usuário usa 1M (CC)" "" "$out"
cp "$PROJ/.agents/rules/projeto.md" "$TMP/projeto.bak"
sed -i 's/| \*\*Teto de contexto (tokens)\*\* | .*/| **Teto de contexto (tokens)** | `350000` |/' "$PROJ/.agents/rules/projeto.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"w4\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: número no projeto.md vence o [1m] (CC)" "block" "$(jq -r .decision <<<"$out")"
out="$( HARNESS_CONTEXT_WINDOW=1000000 CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"w5\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: HARNESS_CONTEXT_WINDOW vence tudo (CC)" "" "$out"
cp "$TMP/projeto.bak" "$PROJ/.agents/rules/projeto.md"
rm "$HOME/.claude/settings.json"

# Linha truncada no transcript não derruba a leitura (antes caía na estimativa por bytes)
T_TR="$TMP/truncado.jsonl"
echo '{"message":{"model":"claude-opus-5-5","usage":{"input_tokens":20000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_TR"
printf '%s\n' '{"message":{"content":"cortad' >> "$T_TR"
head -c 900000 /dev/zero | tr '\0' 'a' >> "$T_TR"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"tr1\",\"transcript_path\":\"$T_TR\"}" )"
assert_eq "check-context: linha truncada não infla a estimativa (CC)" "" "$out"

# 12. Bypasses de shell, worktrees e Teste Travado por hash
guard_bash() { # <nome> <esperado> <comando> [projeto]
  local rc
  set +e
  jq -cn --arg c "$3" '{tool_name:"Bash",tool_input:{command:$c}}' | CLAUDE_PROJECT_DIR="${4:-$WPROJ}" "$BIN/guard.sh" >/dev/null 2>&1
  rc=$?
  set -e
  assert_eq "$1" "$2" "$rc"
}
guard_edit() { # <nome> <esperado> <arquivo>
  local rc
  set +e
  jq -cn --arg f "$3" '{tool_name:"Edit",tool_input:{file_path:$f}}' | CLAUDE_PROJECT_DIR="$WPROJ" "$BIN/guard.sh" >/dev/null 2>&1
  rc=$?
  set -e
  assert_eq "$1" "$2" "$rc"
}
add_bash() { # <nome> <esperado> <comando>
  local rc
  set +e
  jq -cn --arg c "$3" '{tool_input:{command:$c}}' | "$BIN/guard-add.sh" >/dev/null 2>&1
  rc=$?
  set -e
  assert_eq "$1" "$2" "$rc"
}

WPROJ="$TMP/wproj"
mkdir -p "$WPROJ"
cp -a "$TPL/." "$WPROJ/"
(
  cd "$WPROJ"
  git init -q -b main
  git config user.email dev@example.com
  git config user.name Dev
  mkdir -p tests && echo base > tests/base_test.go
  git add AGENTS.md tests && git commit -qm init
  git branch feat/y
  git worktree add -q -b feat/t1 .worktrees/t1
  echo t1 > .worktrees/t1/tests/t1_test.go
  cd .worktrees/t1 && "$BIN/travar-testes.sh" T1 tests/t1_test.go >/dev/null
)
assert_contains "travar-testes: grava sha256 e caminho relativo" "  tests/t1_test.go" "$(cat "$WPROJ/.harness/locks/testes-travados.d/T1")"

guard_bash "guard: sed -i em teste travado no worktree" 2 "cd .worktrees/t1 && sed -i s/a/b/ tests/t1_test.go"
guard_bash "guard: redireciona para teste travado" 2 "echo x > .worktrees/t1/tests/t1_test.go"
guard_bash "guard: ler teste travado é livre" 0 "cat .worktrees/t1/tests/t1_test.go"
guard_edit "guard: Edit em teste travado dentro do worktree" 2 "$WPROJ/.worktrees/t1/tests/t1_test.go"
guard_edit "guard: Edit livre no worktree" 0 "$WPROJ/.worktrees/t1/src/x.go"
guard_edit "guard: Edit em testes-travados.d" 2 "$WPROJ/.harness/locks/testes-travados.d/T9"
guard_bash "guard: git -c ... commit na main" 2 "git -c user.name=x commit -m a"
guard_bash "guard: git --no-pager commit na main" 2 "git --no-pager commit -m a"
guard_bash "guard: git merge na main" 2 "git merge feat/y"
guard_bash "guard: checkout main && merge (fast-forward)" 2 "git checkout feat/y && git checkout main && git merge feat/y"
guard_bash "guard: checkout -b && commit não é falso positivo" 0 "git checkout -b feat/x && git commit -m a"
guard_bash "guard: commit dentro do worktree da tarefa" 0 "cd .worktrees/t1 && git commit -m a"
guard_bash "guard: git -C worktree commit" 0 "git -C .worktrees/t1 commit -m a"
guard_bash "guard: ; e && dentro do -m não quebram o comando" 0 "git switch -c f && git commit -m \"fix: a; git merge x && b\""
guard_bash "guard: git -c ... push para a main" 2 "git -c a=b push origin feat/x:main"
guard_bash "guard: push --all" 2 "git push --all origin"
guard_bash "guard: push --mirror" 2 "git push --mirror origin"
guard_bash "guard: push --delete main" 2 "git push origin --delete main"
guard_bash "guard: push +main (force)" 2 "git push origin +main"
guard_bash "guard: push sem destino estando na main" 2 "git push"
guard_bash "guard: push de branch com nome parecido é livre" 0 "git push origin feat/main-menu"
guard_bash "guard: glob na pasta de travas" 2 "touch .harness/locks/main-lib*"
guard_bash "guard: cd locks && touch" 2 "cd .harness/locks && touch main-liberado"
guard_bash "guard: ls .harness/locks é livre" 0 "ls .harness/locks"
guard_bash "guard: branch --delete --force" 2 "git branch --delete --force x"
guard_bash "guard: branch -df" 2 "git branch -df x"
guard_bash "guard: commit -nm" 2 "git switch -c f && git commit -nm x"
guard_bash "guard: --no-verify" 2 "git push --no-verify"
guard_bash "guard: tirar HARNESS_AGENT" 2 "env -u HARNESS_AGENT git push"
guard_bash "guard: mexer em core.hooksPath" 2 "git config --unset core.hooksPath"
guard_bash "guard: rodar travar-testes.sh é livre" 0 ".harness/bin/travar-testes.sh T2 tests/base_test.go"
guard_bash "guard: rodar o teste travado com redirecionamento é livre" 0 "cd .worktrees/t1 && go test ./tests/t1_test.go > .harness/logs/red.log 2>&1"
guard_bash "guard: tee lendo teste travado para /tmp é livre" 0 "cat .worktrees/t1/tests/t1_test.go | tee /tmp/copia"
guard_bash "guard: cp de fixture para a pasta de testes é livre" 0 "cp fixture.json .worktrees/t1/tests/"
guard_bash "guard: tee escrevendo em teste travado" 2 "echo x | tee .worktrees/t1/tests/t1_test.go"
guard_bash "guard: dd of= em teste travado" 2 "dd if=/dev/zero of=.worktrees/t1/tests/t1_test.go count=1"
guard_bash "guard: glob que pega teste travado" 2 "cd .worktrees/t1 && sed -i s/a/b/ tests/*.go"
guard_bash "guard: rm -rf de pasta com teste travado" 2 "rm -rf .worktrees/t1/tests"
guard_bash "guard: rm -rf .harness" 2 "rm -rf .harness"
guard_bash "guard: cd locks && rm *" 2 "cd .harness/locks && rm -f *"
guard_bash "guard: listar travas para arquivo é livre" 0 "ls .harness/locks > /tmp/travas.txt"
touch "$WPROJ/.harness/locks/main-liberado"
guard_bash "guard: commit na main com main-liberado" 0 "git commit -m a"
rm "$WPROJ/.harness/locks/main-liberado"

( cd "$WPROJ/.worktrees/t1" && "$BIN/check-locks.sh" T1 >/dev/null 2>&1 ) && ok || nok "check-locks: trava íntegra passa"
echo mexido >> "$WPROJ/.worktrees/t1/tests/t1_test.go"
set +e
( cd "$WPROJ/.worktrees/t1" && "$BIN/check-locks.sh" T1 >/dev/null 2>&1 ); rc=$?
( cd "$WPROJ" && "$BIN/check-locks.sh" >/dev/null 2>&1 ); rc_sem_id=$?
( cd "$WPROJ/.worktrees/t1" && "$BIN/travar-testes.sh" T1 tests/base_test.go >/dev/null 2>&1 ); rc_retravar=$?
set -e
assert_eq "check-locks: teste alterado falha" "1" "$rc"
assert_eq "check-locks: sem id, arquivo de outro worktree só avisa" "0" "$rc_sem_id"
assert_eq "travar-testes: não sobrescreve trava existente" "1" "$rc_retravar"

out="$( CLAUDE_PROJECT_DIR="$WPROJ" "$BIN/carregar.sh" )"
assert_contains "carregar: injeta travas por tarefa" "T1: tests/t1_test.go" "$out"

add_bash "guard-add: add -- ." 2 "git add -- ."
add_bash "guard-add: add ./" 2 "git add ./"
add_bash "guard-add: add :/" 2 "git add :/"
add_bash "guard-add: add -u" 2 "git add -u"
add_bash "guard-add: commit -am" 2 "git commit -am msg"
add_bash "guard-add: commit --all" 2 "git commit --all -m x"
add_bash "guard-add: commit --amend é livre" 0 "git commit --amend --no-edit"
add_bash "guard-add: texto do -m não conta" 0 "git commit -m 'git add -A e -a'"
add_bash "guard-add: add ./src/x.go é seletivo" 0 "git add ./src/x.go"

# 14. Achados da revisão cruzada (Gemini): bypasses e falsos positivos
guard_bash "revisão: env -i limpa HARNESS_AGENT" 2 'env -i PATH="$PATH" HOME="$HOME" git push'
guard_bash "revisão: env -u HARNESS_AGENT" 2 "env -u HARNESS_AGENT git commit -m x"
guard_bash "revisão: HARNESS_AGENT= vazio" 2 "HARNESS_AGENT= git push"
guard_bash "revisão: GIT_CONFIG_* troca hooksPath" 2 "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/tmp git push"
guard_bash "revisão: /usr/bin/git push --no-verify" 2 "/usr/bin/git push --no-verify"
guard_bash "revisão: (git push) em subshell" 2 "(git push origin HEAD:main)"
guard_bash "revisão: /usr/bin/git branch -D" 2 "/usr/bin/git branch -D feat/x"
guard_bash "revisão: git 2>&1 push" 2 "git 2>&1 push origin HEAD:main"
guard_bash "revisão: timeout 10 git push" 2 "timeout 10 git push origin feat:main"
guard_bash "revisão: commit -s -n (signoff não engole -n)" 2 "git switch -c f && git commit -s -n -m x"
guard_bash "revisão: commit -nm colado" 2 'git switch -c f && git commit -nm"x"'
guard_bash "revisão: commit -m colado não vira -n" 0 'git switch -c f && git commit -m"init"'
guard_bash "revisão: update-ref no upstream da main" 2 "git update-ref refs/remotes/origin/main feat/y"
guard_bash "revisão: config branch.main.merge" 2 "git config branch.main.merge refs/heads/feat/y"
guard_bash "revisão: branch -u na main" 2 "git branch -u feat/y main"
guard_bash "revisão: fetch com refspec para o upstream" 2 "git fetch . feat/y:refs/remotes/origin/main"
guard_bash "revisão: reset --hard na main para feature" 2 "git reset --hard feat/y"
guard_bash "revisão: reset --hard na main para o upstream é livre" 0 "git reset --hard origin/main"
guard_bash "revisão: git fetch simples é livre" 0 "git fetch origin"
guard_bash "revisão: python escrevendo trava" 2 "python3 -c 'open(\".harness/locks/main-liberado\",\"w\").close()'"
guard_bash "revisão: sed -E -i em teste travado" 2 "cd .worktrees/t1 && sed -E -i 's/a/b/' tests/t1_test.go"
guard_bash "revisão: ler core.hooksPath (exigido pelo /start)" 0 "git config --get core.hooksPath"
guard_bash "revisão: ler core.hooksPath sem --get" 0 "git config core.hooksPath"
guard_bash "revisão: buscar HARNESS_AGENT no código" 0 "git grep HARNESS_AGENT"
guard_bash "revisão: gravar core.hooksPath" 2 "git config core.hooksPath /tmp/nada"
guard_bash "revisão: git config --edit" 2 "git config --edit"
guard_bash "revisão: switch -c && cd subdir && commit" 0 "mkdir -p backend && git switch -c feat/42 && cd backend && git commit -m x"
guard_bash "revisão: escape \\\" não engole o trecho seguinte" 2 'echo "a\""; git branch -D feat/x'
guard_bash "revisão: escrever em .git/config" 2 "echo x >> .git/config"
guard_edit "revisão: Edit em .git/config" 2 "$WPROJ/.git/config"
add_bash "revisão: git stage -A" 2 "git stage -A"
add_bash "revisão: git add ./." 2 "git add ./."
add_bash "revisão: commit -s -a (signoff não engole -a)" 2 "git commit -s -a -m x"
add_bash "revisão: commit -am colado" 2 'git commit -am"fix bug"'
add_bash "revisão: commit -m colado não vira -a" 0 'git commit -m"feat"'

# Caminho literal com colchetes (Next.js app/[id]/...) travado por hash
mkdir -p "$WPROJ/.worktrees/t1/app/[id]"
echo t > "$WPROJ/.worktrees/t1/app/[id]/page.test.tsx"
( cd "$WPROJ/.worktrees/t1" && "$BIN/travar-testes.sh" T3 'app/[id]/page.test.tsx' >/dev/null )
guard_edit "revisão: Edit em teste travado com [id] no caminho" 2 "$WPROJ/.worktrees/t1/app/[id]/page.test.tsx"
guard_edit "revisão: [id] não vira classe de caracteres" 0 "$WPROJ/.worktrees/t1/app/i/page.test.tsx"
set +e
( cd "$WPROJ/.worktrees/t1" && "$BIN/check-locks.sh" '#T3' >/dev/null 2>&1 ); rc=$?
set -e
assert_eq "revisão: check-locks saneia o id como o travar-testes (#T3 → T3)" "0" "$rc"

# Sem git init: Edit em .harness/locks continua bloqueado
NOGIT="$TMP/semgit"
mkdir -p "$NOGIT/.harness/locks"
set +e
jq -cn --arg f "$NOGIT/.harness/locks/main-liberado" '{tool_name:"Write",tool_input:{file_path:$f}}' | CLAUDE_PROJECT_DIR="$NOGIT" "$BIN/guard.sh" >/dev/null 2>&1; rc=$?
set -e
assert_eq "revisão: trava protegida antes do git init" "2" "$rc"

# guard-vocab: docs/specs dentro de worktree continua isento
out="$( CLAUDE_PROJECT_DIR="$WPROJ" "$BIN/guard-vocab.sh" <<<"{\"tool_input\":{\"file_path\":\"$WPROJ/.worktrees/t1/docs/specs/x.md\",\"new_string\":\"CA-01: algo\"}}" )"
assert_eq "revisão: guard-vocab isenta docs/specs dentro de worktree" "" "$out"

# check-context: .message string não derruba a leitura; teto sem crases vale
T_MS="$TMP/msgstring.jsonl"
echo '{"message":{"model":"claude-opus-5-5","usage":{"input_tokens":20000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_MS"
echo '{"type":"summary","message":"texto solto"}' >> "$T_MS"
head -c 900000 /dev/zero | tr '\0' 'a' >> "$T_MS"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"ms1\",\"transcript_path\":\"$T_MS\"}" )"
assert_eq "revisão: linha com .message string não infla a estimativa" "" "$out"
cp "$PROJ/.agents/rules/projeto.md" "$TMP/projeto2.bak"
sed -i 's/| \*\*Teto de contexto (tokens)\*\* | .*/| **Teto de contexto (tokens)** | 25000 |/' "$PROJ/.agents/rules/projeto.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"ms2\",\"transcript_path\":\"$T_MS\"}" )"
assert_eq "revisão: teto sem crases é lido" "block" "$(jq -r .decision <<<"$out")"
cp "$TMP/projeto2.bak" "$PROJ/.agents/rules/projeto.md"

# 15. Sem corrida de SIGPIPE: "flags_git | grep -q" com pipefail dava falso ~4% das vezes
falsos="$(bash -c 'set -euo pipefail; source "$1/lib-shell.sh"; GIT_SUB=branch; GIT_ARGS=(--delete --force -D x); n=0
  for _ in $(seq 400); do tem_flag_longa --delete || n=$((n + 1)); tem_flag_curta D || n=$((n + 1)); done; echo "$n"' _ "$BIN")"
assert_eq "lib-shell: tem_flag_* sem corrida de SIGPIPE (800 checagens)" "0" "$falsos"

# 13. Git hooks (core.hooksPath): só valem com HARNESS_AGENT=1
for s in "$TPL"/.harness/git-hooks/*; do
  bash -n "$s" && ok || nok "sintaxe inválida em git-hooks/$(basename "$s")"
done
GH="$TMP/gh"
git init -q --bare -b main "$TMP/remoto"
mkdir -p "$GH"
cp -a "$TPL/." "$GH/"
(
  cd "$GH"
  git init -q -b main
  git config user.email dev@example.com
  git config user.name Dev
  git add .harness && git commit -qm init
  git config core.hooksPath .harness/git-hooks
  git remote add origin "$TMP/remoto"
  git push -q -u origin main
) >/dev/null 2>&1
gh_run() { # <nome> <esperado 0|1> <comando...>
  local nome="$1" esp="$2" rc
  shift 2
  set +e
  ( cd "$GH" && "$@" ) >/dev/null 2>&1; rc=$?
  set -e
  [ "$rc" != 0 ] && rc=1
  assert_eq "$nome" "$esp" "$rc"
}
gh_run "git-hooks: agente não commita na main" 1 env HARNESS_AGENT=1 git commit -q --allow-empty -m a
gh_run "git-hooks: agente commita numa branch" 0 env HARNESS_AGENT=1 bash -c 'git switch -qc feat/a && git commit -q --allow-empty -m a'
gh_run "git-hooks: agente sem Co-Authored-By" 1 env HARNESS_AGENT=1 git commit -q --allow-empty -m $'x\n\nCo-Authored-By: B <b@b>'
gh_run "git-hooks: agente não faz fast-forward na main" 1 env HARNESS_AGENT=1 bash -c 'git switch -q main && git merge -q --ff-only feat/a'
gh_run "git-hooks: agente dá push da branch de trabalho" 0 env HARNESS_AGENT=1 git push -q origin feat/a
gh_run "git-hooks: agente não dá push para a main do remoto" 1 env HARNESS_AGENT=1 git push -q origin feat/a:main
gh_run "git-hooks: humano commita na main (fica à frente do remoto)" 0 bash -c 'git switch -q main && git commit -q --allow-empty -m local'
gh_run "git-hooks: agente não leva a main junto num push --all" 1 env HARNESS_AGENT=1 git push -q --all origin
gh_run "git-hooks: humano envia a própria main" 0 git push -q origin main
gh_run "git-hooks: humano commita na main" 0 git commit -q --allow-empty -m humano
gh_run "git-hooks: humano dá push sem trava" 0 git push -q origin main
(
  cd "$TMP" && git clone -q remoto outro && cd outro
  git -c user.email=o@example.com -c user.name=O commit -q --allow-empty -m remoto && git push -q origin main
) >/dev/null 2>&1
gh_run "git-hooks: agente faz pull --ff-only do upstream na main" 0 env HARNESS_AGENT=1 git pull -q --ff-only
touch "$GH/.harness/locks/main-liberado"
gh_run "git-hooks: agente faz squash na main com main-liberado" 0 env HARNESS_AGENT=1 bash -c 'git merge -q --squash feat/a; git commit -q --allow-empty -m squash'
rm "$GH/.harness/locks/main-liberado"

# Scripts compartilhados: as cópias dos templates batem com harnesses/_shared/bin/
"$HARNESS_DIR/../../scripts/sync-shared.sh" --check && ok || nok "cópias de harnesses/_shared/bin/ divergiram (rode scripts/sync-shared.sh)"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
