#!/usr/bin/env bash
# Suíte de testes automatizados para check-secrets.sh do developing-harness.
set -euo pipefail

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$HARNESS_DIR/template/.harness/bin/check-secrets.sh"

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

assert_not_contains() {
  local name="$1" needle="$2" haystack="$3"
  if grep -qF -- "$needle" <<<"$haystack"; then nok "$name (não devia conter '$needle' em: $haystack)"; else ok; fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 0. Sintaxe bash limpa
bash -n "$SCRIPT" && ok || nok "sintaxe inválida em check-secrets.sh"

# 1. FPs corrigidos — identificadores com "sk-" sem fronteira
cat > "$TMP/fp-sk.txt" <<'EOF'
task-management-dashboard-component
flask-sqlalchemy-extension-module
disk-space-monitoring-service-check
EOF
set +e
err="$("$SCRIPT" "$TMP/fp-sk.txt" 2>&1)"
rc=$?
set -e
assert_eq "FP: identificadores com sk- sem fronteira passam" "0" "$rc"

# 2. FPs corrigidos — SSH git não é e-mail
cat > "$TMP/fp-ssh.txt" <<'EOF'
git clone git@github.com:usuario/repo.git
remote = git@gitlab.empresa.com.br:org/proj.git
url: git@bitbucket.org:time/app.git
EOF
set +e
err="$("$SCRIPT" "$TMP/fp-ssh.txt" 2>&1)"
rc=$?
set -e
assert_eq "FP: URLs SSH git@<host>: não contam como e-mail" "0" "$rc"

# 3. FPs corrigidos — segredos atribuídos que são referências de ambiente
cat > "$TMP/fp-refs.txt" <<'EOF'
const api_key = process.env.API_KEY;
const token = import.meta.env.VITE_API_TOKEN;
secret = os.environ["APP_SECRET"]
secret_key = os.environ.get("APP_SECRET")
api_key = os.Getenv("API_KEY")
password = getenv(DB_PASSWORD_ENV)
token = os.getenv("API_TOKEN")
secret = std::getenv("APP_SECRET")
token = env::var("API_TOKEN").unwrap()
signing_key = std::env::var("SIGNING_KEY")
password = System.getenv("DB_PASSWORD");
API_KEY=${MY_API_KEY}
PASSWORD="${DB_PASSWORD:-dev}"
TOKEN=$MY_SECRET_TOKEN
SECRET="$APP_SECRET_VALUE"
EOF
set +e
err="$("$SCRIPT" "$TMP/fp-refs.txt" 2>&1)"
rc=$?
set -e
assert_eq "FP: atribuições por referência de ambiente passam" "0" "$rc"

# 4. FPs — placeholders isolados continuam ignorados
cat > "$TMP/fp-placeholders.txt" <<'EOF'
password = <sua-senha>
api_key = "YOUR_API_KEY_HERE"
secret = "CHANGEME12345"
token = "REPLACE_ME_NOW"
contato: user@example.com
suporte: help@example.org
admin: root@example.net
bot: noreply@github.com
local: dev@localhost
EOF
set +e
err="$("$SCRIPT" "$TMP/fp-placeholders.txt" 2>&1)"
rc=$?
set -e
assert_eq "FP: placeholders isolados passam" "0" "$rc"

# 5. FNs corrigidos — Stripe (sk_live_, sk_test_, rk_live_)
S_LIVE="sk_""live_1234567890abcdef12345678"
S_TEST="sk_""test_1234567890abcdef12345678"
R_LIVE="rk_""live_1234567890abcdef12345678"
for pair in "sk_live:$S_LIVE" "sk_test:$S_TEST" "rk_live:$R_LIVE"; do
  label="${pair%%:*}"
  val="${pair#*:}"
  printf 'stripe = "%s"\n' "$val" > "$TMP/fn-$label.txt"
  set +e
  err="$("$SCRIPT" "$TMP/fn-$label.txt" 2>&1)"
  rc=$?
  set -e
  assert_eq "FN: detecta Stripe $label" "1" "$rc"
  assert_contains "FN: Stripe $label como token_ou_chave" ":1 [token_ou_chave]" "$err"
  assert_not_contains "segurança: não vaza Stripe $label" "$val" "$err"
done

# 6. FN corrigido — Google API key (AIza + 35 chars)
G_KEY="AI""zaSyDaGmWKa4JsXZ-HjGw7ISLn_3namBGewQe"
printf 'const mapKey = "%s";\n' "$G_KEY" > "$TMP/fn-google.txt"
set +e
err="$("$SCRIPT" "$TMP/fn-google.txt" 2>&1)"
rc=$?
set -e
assert_eq "FN: detecta chave Google AIza" "1" "$rc"
assert_contains "FN: Google AIza como token_ou_chave" ":1 [token_ou_chave]" "$err"
assert_not_contains "segurança: não vaza chave Google" "$G_KEY" "$err"

# 7. FN corrigido — Slack tokens (xox[baprs]-)
SLACK_B="xo""xb-123456789012-1234567890123-AbCdEfGhIjKlMnOpQrStUvWx"
SLACK_P="xo""xp-123456789012-1234567890123-ZzYyXxWwVvUuTtSsRrQqPpOo"
SLACK_A="xo""xa-2-123456789012-AbCdEfGhIj"
printf 'bot=%s\nuser=%s\napp=%s\n' "$SLACK_B" "$SLACK_P" "$SLACK_A" > "$TMP/fn-slack.txt"
set +e
err="$("$SCRIPT" "$TMP/fn-slack.txt" 2>&1)"
rc=$?
set -e
assert_eq "FN: detecta tokens Slack xox[baprs]-" "1" "$rc"
assert_contains "FN: Slack xoxb linha 1" ":1 [token_ou_chave]" "$err"
assert_contains "FN: Slack xoxp linha 2" ":2 [token_ou_chave]" "$err"
assert_contains "FN: Slack xoxa linha 3" ":3 [token_ou_chave]" "$err"
assert_not_contains "segurança: não vaza Slack xoxb" "$SLACK_B" "$err"
assert_not_contains "segurança: não vaza Slack xoxp" "$SLACK_P" "$err"
assert_not_contains "segurança: não vaza Slack xoxa" "$SLACK_A" "$err"

# 8. FN corrigido — generic TS Array<string> ou placeholder na mesma linha não escondem segredo real
SK_REAL="sk-proj-1234567890abcdefghij1234"
MAIL_REAL="joao.silva@empresa-real.com.br"
PASS_REAL="SUPERSECRETVALUE999999"
cat > "$TMP/fn-generic.txt" <<EOF
const tokens: Array<string> = ["$SK_REAL"];
contatos: user@example.com e $MAIL_REAL
const cfg: Record<string, string> = { api_key: "$PASS_REAL" };
EOF
set +e
err="$("$SCRIPT" "$TMP/fn-generic.txt" 2>&1)"
rc=$?
set -e
assert_eq "FN: placeholder/generic não esconde segredo na mesma linha" "1" "$rc"
assert_contains "FN: token atrás de Array<string>" ":1 [token_ou_chave]" "$err"
assert_contains "FN: e-mail real ao lado de example.com" ":2 [email_pii]" "$err"
assert_contains "FN: segredo atribuído atrás de Record<string, string>" ":3 [segredo_atribuido]" "$err"
assert_not_contains "segurança: não vaza sk- real" "$SK_REAL" "$err"
assert_not_contains "segurança: não vaza e-mail real" "$MAIL_REAL" "$err"
assert_not_contains "segurança: não vaza api_key real" "$PASS_REAL" "$err"

# 9. Múltiplos achados na mesma linha (sem elif parando no primeiro)
printf 'const api_key = "%s"; // dono: %s\n' "$PASS_REAL" "$MAIL_REAL" > "$TMP/multi.txt"
set +e
err="$("$SCRIPT" "$TMP/multi.txt" 2>&1)"
rc=$?
set -e
assert_eq "multi: detecta dois achados na mesma linha" "1" "$rc"
assert_contains "multi: reporta segredo_atribuido na linha 1" ":1 [segredo_atribuido]" "$err"
assert_contains "multi: reporta email_pii na linha 1" ":1 [email_pii]" "$err"
assert_not_contains "multi: não vaza senha" "$PASS_REAL" "$err"
assert_not_contains "multi: não vaza e-mail" "$MAIL_REAL" "$err"

# 10. stdin (sem argumentos e com `-`)
set +e
err="$("$SCRIPT" <<<"texto limpo com git@github.com:org/repo.git e task-management-dashboard-component" 2>&1)"
rc=$?
set -e
assert_eq "stdin: entrada limpa sai 0" "0" "$rc"

set +e
err="$("$SCRIPT" <<<"chave=$S_LIVE" 2>&1)"
rc=$?
set -e
assert_eq "stdin: detecta segredo sem args" "1" "$rc"
assert_contains "stdin: rotula como stdin:1 [token_ou_chave]" "stdin:1 [token_ou_chave]" "$err"
assert_not_contains "stdin: não vaza segredo" "$S_LIVE" "$err"

set +e
err="$("$SCRIPT" - <<<"contato: $MAIL_REAL" 2>&1)"
rc=$?
set -e
assert_eq "stdin (-): detecta PII" "1" "$rc"
assert_contains "stdin (-): rotula como stdin:1 [email_pii]" "stdin:1 [email_pii]" "$err"
assert_not_contains "stdin (-): não vaza e-mail" "$MAIL_REAL" "$err"

# 11. Arquivo ausente sai 2
set +e
err="$("$SCRIPT" "$TMP/nao-existe.txt" 2>&1)"
rc=$?
set -e
assert_eq "arquivo ausente retorna exit 2" "2" "$rc"

# Atribuições sobrepostas: palavra-chave como rótulo não esconde nem inventa achado
printf '%s\n' 'Variável de senha: password = <sua-senha>' > "$TMP/rotulo-ok.txt"
set +e
"$SCRIPT" "$TMP/rotulo-ok.txt" >/dev/null 2>&1; rc=$?
set -e
assert_eq "FP: rótulo 'senha: password = <placeholder>' passa" "0" "$rc"

printf '%s\n' 'Variável de senha: password = hunter2realvalue' > "$TMP/rotulo-real.txt"
set +e
err="$("$SCRIPT" "$TMP/rotulo-real.txt" 2>&1)"; rc=$?
set -e
assert_eq "FN: valor real depois do rótulo é detectado" "1" "$rc"
assert_not_contains "FN: valor real depois do rótulo não vaza" "hunter2realvalue" "$err"

# Atribuição em Go (:=) e URL ssh://git@host/
printf '%s\n' 'apiKey := "REALSECRETVALUE123"' > "$TMP/go.txt"
set +e
err="$("$SCRIPT" "$TMP/go.txt" 2>&1)"; rc=$?
set -e
assert_eq "FN: atribuição Go com := é detectada" "1" "$rc"
assert_not_contains "FN: atribuição Go não vaza o valor" "REALSECRETVALUE123" "$err"

printf '%s\n' 'token := os.Getenv("API_TOKEN")' > "$TMP/go-env.txt"
set +e
"$SCRIPT" "$TMP/go-env.txt" >/dev/null 2>&1; rc=$?
set -e
assert_eq "FP: := com os.Getenv passa" "0" "$rc"

printf '%s\n' 'git clone ssh://git@github.com/org/repo.git' > "$TMP/ssh-url.txt"
set +e
"$SCRIPT" "$TMP/ssh-url.txt" >/dev/null 2>&1; rc=$?
set -e
assert_eq "FP: ssh://git@host/ não conta como e-mail" "0" "$rc"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
