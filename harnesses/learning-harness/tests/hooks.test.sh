#!/usr/bin/env bash
# Suíte de testes automatizados para os hooks do learning-harness (Claude Code + Antigravity).
set -euo pipefail

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TPL="$HARNESS_DIR/template"
BIN="$TPL/.harness/bin"

pass=0
fail=0

ok()  { pass=$((pass + 1)); }
nok() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }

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

PROJ="$TMP/proj"
mkdir -p "$PROJ"
cp -a "$TPL/." "$PROJ/"
mkdir -p "$PROJ/.harness/locks" "$PROJ/.harness/logs"

# 0. JSONs válidos e sintaxe bash limpa
jq . "$TPL/.claude/settings.json" >/dev/null && ok || nok "settings.json inválido"
jq . "$TPL/.agents/hooks.json" >/dev/null && ok || nok "hooks.json inválido"
for s in "$BIN"/*.sh; do
  bash -n "$s" && ok || nok "sintaxe inválida em $(basename "$s")"
done

# 1. guard.sh — bloqueia código do aluno no Claude Code, Antigravity 2.0 (Path) e IDE (TargetFile)
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/main.cpp\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia código do aluno (CC)" "2" "$rc"

out="$( "$BIN/guard.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"write_file\",\"args\":{\"Path\":\"$PROJ/main.cpp\"}}}" )"
assert_eq "guard: bloqueia write_file com Path (AG 2.0)" "deny" "$(jq -r .decision <<<"$out")"

out="$( "$BIN/guard.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"replace_file_content\",\"args\":{\"TargetFile\":\"$PROJ/main.cpp\"}}}" )"
assert_eq "guard: bloqueia TargetFile (AG IDE)" "deny" "$(jq -r .decision <<<"$out")"

# 2. guard.sh — libera .harness/ (menos locks/) e bloqueia adulteração de resgate via shell
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/.harness/session.md\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera .harness/session.md" "0" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/.harness/locks/resgate\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia escrita em .harness/locks/resgate" "2" "$rc"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_input":{"command":"touch .harness/locks/resgate"}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: bloqueia touch resgate pelo Bash (CC)" "2" "$rc"

out="$( "$BIN/guard.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"toolCall\":{\"name\":\"run_command\",\"args\":{\"CommandLine\":\"touch .harness/locks/resgate\"}}}" )"
assert_eq "guard: bloqueia touch resgate pelo run_command (AG)" "deny" "$(jq -r .decision <<<"$out")"

set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<'{"tool_input":{"command":"go test ./..."}}' >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera comando de teste no Bash" "0" "$rc"

for cmd_ok in \
  "find .harness/locks/resgate -mmin -10" \
  "find .harness/locks/resgate -mmin -10 2>/dev/null" \
  "ls .harness/locks"
do
  set +e
  jq -cn --arg c "$cmd_ok" '{tool_input:{command:$c}}' | CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" >/dev/null 2>&1
  rc=$?
  set -e
  assert_eq "guard: libera leitura em locks ($cmd_ok)" "0" "$rc"
done

out="$( jq -cn --arg p "$PROJ" --arg c "find .harness/locks/resgate -mmin -10" '{workspacePaths:[$p],toolCall:{name:"run_command",args:{CommandLine:$c}}}' | "$BIN/guard.sh" --antigravity )"
assert_eq "guard: libera find resgate (AG)" "allow" "$(jq -r .decision <<<"$out")"

for cmd_blk in \
  "cd .harness && touch locks/resgate" \
  "echo > .harness/locks/resgate" \
  "rm -rf .harness/locks" \
  "cp x .harness/locks/resgate" \
  "ln -s /tmp/x locks/resgate" \
  "sed -i 's/a/b/' .harness/locks/resgate" \
  "perl -i -pe 's/a/b/' .harness/locks/resgate" \
  "echo x | tee .harness/locks/resgate"
do
  set +e
  jq -cn --arg c "$cmd_blk" '{tool_input:{command:$c}}' | CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" >/dev/null 2>&1
  rc=$?
  set -e
  assert_eq "guard: bloqueia escrita em locks ($cmd_blk)" "2" "$rc"
done

out="$( jq -cn --arg p "$PROJ" --arg c "cd .harness && touch locks/resgate" '{workspacePaths:[$p],toolCall:{name:"run_command",args:{CommandLine:$c}}}' | "$BIN/guard.sh" --antigravity )"
assert_eq "guard: bloqueia touch relativo em locks/resgate (AG)" "deny" "$(jq -r .decision <<<"$out")"

# 3. guard.sh — libera caminhos em livre.txt
echo "CMakeLists.txt" >> "$PROJ/.harness/livre.txt"
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/CMakeLists.txt\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: libera arquivo listado em livre.txt" "0" "$rc"

# 4. guard.sh — resgate ativo libera e registra dívida sem duplicar
touch "$PROJ/.harness/locks/resgate"
set +e
CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/main.cpp\"}}" >/dev/null 2>&1
rc=$?
set -e
assert_eq "guard: resgate ativo libera escrita" "0" "$rc"
assert_contains "guard: registra dívida em dividas.md" "- [ ] main.cpp " "$(cat "$PROJ/.harness/dividas.md")"
rm -f "$PROJ/.harness/locks/resgate"

# 5. guard-orcamento.sh — session.md acima de 30 linhas (CC e AG)
seq 1 35 > "$PROJ/.harness/session.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/guard-orcamento.sh" <<<"{\"tool_input\":{\"file_path\":\"$PROJ/.harness/session.md\"}}" )"
assert_contains "guard-orcamento: avisa o modelo acima de 30 linhas (CC)" "guard-orcamento: .harness/session.md" "$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$out")"

out="$( "$BIN/guard-orcamento.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_contains "guard-orcamento: injeta aviso ephemeral (AG)" "guard-orcamento: .harness/session.md" "$(jq -r '.injectSteps[0].ephemeralMessage // empty' <<<"$out")"

out="$( "$BIN/guard-orcamento.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_eq "guard-orcamento: não repete no mesmo mtime (AG)" "{}" "$out"

# 6. carregar.sh — injeta state, session, dívidas (CC e AG) + memory no AG
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/carregar.sh" )"
assert_contains "carregar: injeta state.json (CC)" "### state.json" "$out"
assert_contains "carregar: injeta dívidas pendentes (CC)" "main.cpp" "$out"

out="$( "$BIN/carregar.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"]}" )"
assert_contains "carregar: injeta memory.md (AG)" "### memory.md" "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$out")"

# 7. check-context.sh — 40% auto-salva, anti-loop, 55% alerta crítico, AG estima por bytes
T_CC="$TMP/cc.jsonl"
echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":60000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"l1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 30% permite parar (CC)" "" "$out"

echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":88000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"l1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 44% força salvamento (CC)" "block" "$(jq -r .decision <<<"$out")"

out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"l1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: anti-loop após 40% (CC)" "" "$out"

echo '{"message":{"model":"claude-sonnet-4-6","usage":{"input_tokens":116000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' >> "$T_CC"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"l1\",\"transcript_path\":\"$T_CC\"}" )"
assert_eq "check-context: 58% dispara alerta crítico (CC)" "block" "$(jq -r .decision <<<"$out")"

T_AG="$TMP/transcript.jsonl"
head -c 12000 /dev/zero | tr '\0' 'a' > "$T_AG"
out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"ag1\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"NO_TOOL_CALL\"}" )"
assert_eq "check-context: 75% força salvamento (AG)" "continue" "$(jq -r .decision <<<"$out")"

out="$( HARNESS_CONTEXT_WINDOW=4000 "$BIN/check-context.sh" --antigravity <<<"{\"workspacePaths\":[\"$PROJ\"],\"conversationId\":\"ag2\",\"transcriptPath\":\"$T_AG\",\"terminationReason\":\"USER_CANCELED\"}" )"
assert_eq "check-context: respeita USER_CANCELED (AG)" "allow" "$(jq -r .decision <<<"$out")"

# Janela de contexto: [1m] nos settings, número no projeto.md e HARNESS_CONTEXT_WINDOW
T_W="$TMP/janela.jsonl"
echo '{"message":{"model":"claude-opus-5-5","usage":{"input_tokens":300000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_W"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"lw1\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: sem [1m], 300k passa de 200k e bloqueia (CC)" "block" "$(jq -r .decision <<<"$out")"
mkdir -p "$PROJ/.claude"
echo '{"model":"opus[1m]"}' > "$PROJ/.claude/settings.local.json"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"lw2\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: opus[1m] nos settings usa 1M (CC)" "" "$out"
rm "$PROJ/.claude/settings.local.json"
mkdir -p "$HOME/.claude" && echo '{"model":"sonnet[1m]"}' > "$HOME/.claude/settings.json"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"lw3\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: [1m] nos settings do usuário usa 1M (CC)" "" "$out"
cp "$PROJ/.agents/rules/projeto.md" "$TMP/projeto.bak"
sed -i 's/| \*\*Teto de contexto (tokens)\*\* | .*/| **Teto de contexto (tokens)** | `350000` |/' "$PROJ/.agents/rules/projeto.md"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"lw4\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: número no projeto.md vence o [1m] (CC)" "block" "$(jq -r .decision <<<"$out")"
out="$( HARNESS_CONTEXT_WINDOW=1000000 CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"lw5\",\"transcript_path\":\"$T_W\"}" )"
assert_eq "check-context: HARNESS_CONTEXT_WINDOW vence tudo (CC)" "" "$out"
cp "$TMP/projeto.bak" "$PROJ/.agents/rules/projeto.md"
rm "$HOME/.claude/settings.json"

# Linha truncada no transcript não derruba a leitura (antes caía na estimativa por bytes)
T_TR="$TMP/truncado.jsonl"
echo '{"message":{"model":"claude-opus-5-5","usage":{"input_tokens":20000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}' > "$T_TR"
printf '%s\n' '{"message":{"content":"cortad' >> "$T_TR"
head -c 900000 /dev/zero | tr '\0' 'a' >> "$T_TR"
out="$( CLAUDE_PROJECT_DIR="$PROJ" "$BIN/check-context.sh" <<<"{\"session_id\":\"ltr1\",\"transcript_path\":\"$T_TR\"}" )"
assert_eq "check-context: linha truncada não infla a estimativa (CC)" "" "$out"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
