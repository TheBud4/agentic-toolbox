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

# 4. guard.sh — git push bloqueado sem lock e liberado com push-liberado
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git push origin feat/1-teste"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia git push sem trava" "2" "$rc"

touch "$PROJ/.harness/locks/push-liberado"
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_name":"Bash","tool_input":{"command":"git push origin feat/1-teste"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera git push com trava ativa" "0" "$rc"
rm -f "$PROJ/.harness/locks/push-liberado"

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
assert_contains "guard-vocab: avisa em código de produção (CC)" "guard-vocab:" "$out"

out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-vocab.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/tests/auth_test.go\",\"new_string\":\"// CA-01: bloqueia após 5 falhas\"}}" )"
assert_eq "guard-vocab: ignora arquivos de teste" "" "$out"

out="$( "$BIN/guard-vocab.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"write_file\",\"args\":{\"Path\":\"$PROJ/README.md\",\"Content\":\"Atende RF-04\"}}}" )"
assert_eq "guard-vocab: nunca bloqueia (AG)" "allow" "$(jq -r .decision <<<"$out")"
assert_contains "guard-vocab: avisa em README (AG)" "guard-vocab:" "$(jq -r .reason <<<"$out")"

# 8. guard-handoff.sh — avisa acima de 50 linhas (CC e AG)
seq 1 55 > "$PROJ/.harness/handoff.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-handoff.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/.harness/handoff.md\"}}" )"
assert_contains "guard-handoff: avisa acima de 50 linhas (CC)" "guard-handoff:" "$out"

out="$( "$BIN/guard-handoff.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_contains "guard-handoff: injeta aviso ephemeral (AG)" "guard-handoff:" "$(jq -r '.injectSteps[0].ephemeralMessage // empty' <<<"$out")"

# Segunda chamada sem mudar o arquivo não repete aviso no AG
out="$( "$BIN/guard-handoff.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_eq "guard-handoff: não repete aviso no mesmo mtime (AG)" "{}" "$out"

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

# 11. check-context.sh — abaixo de 70% libera; >=70% bloqueia 1x; >=85% bloqueia 1x; AG estima por bytes
T_CC="$TMP/cc.jsonl"
echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":100000,"cache_creation_input_tokens":0,"cache_read_input_tokens":20000}}}' > "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 60% permite parar (CC)" "" "$out"

echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":144000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 72% força handoff (CC)" "block" "$(jq -r .decision <<<"$out")"

# Anti-loop: segunda vez aos 72% libera
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: anti-loop após 70% (CC)" "" "$out"

# Sobe para 88%: alerta crítico 1x
echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":176000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"s1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 88% dispara alerta crítico (CC)" "block" "$(jq -r .decision <<<"$out")"

# Antigravity: estima por bytes (75% de janela de 4000 tokens = 12000 bytes)
T_AG="$TMP/transcript.jsonl"
head -c 12000 /dev/zero | tr '\0' 'a' > "$T_AG"
out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"c1\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"NO_TOOL_CALL\"}" )"
assert_eq "check-context: 75% força handoff (AG)" "continue" "$(jq -r .decision <<<"$out")"

# Antigravity: USER_CANCELED nunca é bloqueado
out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"c2\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"USER_CANCELED\"}" )"
assert_eq "check-context: respeita USER_CANCELED (AG)" "allow" "$(jq -r .decision <<<"$out")"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
