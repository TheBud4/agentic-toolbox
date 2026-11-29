#!/usr/bin/env bash
# Testes do bin/gemini-run com um agy falso (tests/fake-agy). Rodam o bwrap de verdade.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="$DIR/bin/gemini-run"
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
nok() { echo "FAIL: $1" >&2; fail=$((fail + 1)); }
assert_eq() { if [ "$2" = "$3" ]; then ok; else nok "$1 (esperado='$2', obtido='$3')"; fi; }
assert_contains() { if grep -qF -- "$2" <<<"$3"; then ok; else nok "$1 (esperava conter '$2' em: $3)"; fi; }
assert_not_contains() { if grep -qF -- "$2" <<<"$3"; then nok "$1 (não devia conter '$2')"; else ok; fi; }

TMP="$(mktemp -d)"
# `|| true`: sob set -e, um rm que falha no EXIT trocaria o status de saída da suíte.
trap 'rm -rf "$TMP" || true' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME/.gemini"
export GEMINI_RUN_AGY="$DIR/tests/fake-agy"
export FAKE_AGY_LOG="$HOME/.gemini/fake.log"
export GEMINI_RUN_TS=20261126120000
# O motor limpa o ambiente do sandbox (--clearenv); só os testes repassam as variáveis do agy falso.
export GEMINI_RUN_ENV_EXTRA="FAKE_AGY_LOG FAKE_AGY_MODO FAKE_SONDA_SEGREDOS FAKE_SONDA_TMP FAKE_SONDA_FORA FAKE_SONDA_RUNTIME FAKE_SONDA_GEMINI FAKE_SENTINELA"
# Sentinelas de ambiente: nenhuma pode chegar ao sandbox.
export GEMINI_RUN_SEGREDO_TESTE=vazou DBUS_SESSION_BUS_ADDRESS=unix:path=/nao/existe/bus SSH_AUTH_SOCK=/nao/existe/agent

# Ferramentas no $HOME (montadas só leitura no sandbox): ~/.local/bin, ~/.cargo/bin e
# ~/.local/share/uv existem; ~/.nvm não, e não pode ser montado.
mkdir -p "$HOME/.local/bin" "$HOME/.cargo/bin" "$HOME/.local/share/uv" "$HOME/.local/share/outro"
printf '#!/bin/sh\necho ferramenta-ok\n' > "$HOME/.local/bin/ferramenta-falsa"
printf '#!/bin/sh\necho cargo-ok\n' > "$HOME/.cargo/bin/cargo-falsa"
chmod +x "$HOME/.local/bin/ferramenta-falsa" "$HOME/.cargo/bin/cargo-falsa"
echo segredo > "$HOME/.local/share/outro/segredo.txt"
# Credenciais do uv (índices privados) ficam dentro de ~/.local/share/uv: escondidas.
mkdir -p "$HOME/.local/share/uv/credentials"; echo segredo > "$HOME/.local/share/uv/credentials/credentials.toml"

# ~/.gemini como o do agy real: executáveis e config (só leitura no sandbox) e dados (graváveis).
GEMINI_SO_LEITURA=(bin config antigravity-cli/bin antigravity-cli/builtin antigravity-cli/mcp
  antigravity-cli/updater antigravity-cli/settings.json antigravity-ide)
mkdir -p "$HOME/.gemini/bin" "$HOME/.gemini/config/plugins" "$HOME/.gemini/antigravity-cli/"{bin,builtin,mcp,updater,brain,conversations,cache,log} \
  "$HOME/.gemini/antigravity-ide/bin"
printf '#!/bin/sh\n' > "$HOME/.gemini/bin/agy"; echo '{}' > "$HOME/.gemini/config/mcp_config.json"
echo '{}' > "$HOME/.gemini/antigravity-cli/settings.json"; echo token > "$HOME/.gemini/antigravity-cli/antigravity-oauth-token"
# O agy reescreve antigravity-cli/bin/agentapi a cada comando de shell: no sandbox, uma cópia descartável.
printf '#!/bin/sh\necho agentapi-original\n' > "$HOME/.gemini/antigravity-cli/bin/agentapi"; chmod +x "$HOME/.gemini/antigravity-cli/bin/agentapi"

REPO="$TMP/repo"
mkdir -p "$REPO"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email t@example.com
git -C "$REPO" config user.name T
echo base > "$REPO/a.txt"
git -C "$REPO" add a.txt
git -C "$REPO" commit -qm init

roda() { # <args...> ; tarefa via $TAREFA
  : > "$FAKE_AGY_LOG"
  printf '%s' "${TAREFA:-tarefa de teste}" | "$RUN" --raiz "$REPO" "$@"
}
campo() { jq -r "$1" <<<"$OUT"; }

# 1. Modelos excluídos
OUT="$(roda --modelo gemini-3.8-flash-high --modo leitura)"
assert_eq "flash recusado: status" "falhou" "$(campo .status)"
assert_contains "flash recusado: motivo" "descontinuação" "$(campo .motivo)"
assert_eq "flash recusado: não escala" "false" "$(campo .escalar)"
OUT="$(roda --modelo gemini-4-argon-high --modo leitura)"
assert_contains "argon recusado: motivo" "30/11/2026" "$(campo .motivo)"

# 2. Uso errado
set +e
printf 'x' | "$RUN" --modo leitura >/dev/null 2>&1; rc=$?
set -e
assert_eq "sem --modelo sai 2" "2" "$rc"

# 3. Leitura
OUT="$(roda --modelo gemini-4-hydrogen-medium --modo leitura)"
LOG="$(cat "$FAKE_AGY_LOG")"
assert_eq "leitura: status" "concluido" "$(campo .status)"
assert_eq "leitura: sem worktree" "null" "$(campo .worktree)"
assert_eq "leitura: resumo do agy" "resumo-fake" "$(campo .resumo)"
assert_contains "leitura: --mode plan" "arg: plan" "$LOG"
assert_contains "leitura: modelo" "arg: gemini-4-hydrogen-medium" "$LOG"
assert_contains "leitura: json" "arg: json" "$LOG"
assert_contains "leitura: cwd na raiz" "cwd: $REPO" "$LOG"
for c in ls find grep rg wc head tail cat "git ls-files" "git grep"; do
  assert_contains "leitura: command($c)" "command($c)" "$LOG"
done
assert_not_contains "leitura: sem command(*)" "command(*)" "$LOG"
assert_not_contains "leitura: sem command vazio" "command()" "$LOG"
assert_not_contains "leitura: sem git diff fora da revisão" "command(git diff)" "$LOG"
assert_eq "leitura: tentativas" "1" "$(campo '.tentativas | length')"
assert_contains "leitura: prompt lista os comandos de leitura" "ls, find, grep, rg, wc, head, tail, cat, git ls-files e git grep" "$LOG"
assert_contains "leitura: prompt avisa que o resto é negado" "será negado" "$LOG"
assert_not_contains "leitura: prompt não diz mais que não há shell" "Não há shell" "$LOG"
assert_contains "leitura: prompt pede o schema" "responda no schema pedido" "$LOG"
assert_contains "leitura: prompt traz a tarefa" "tarefa de teste" "$LOG"

# 3b. Ação negada no headless ou saída vazia não são sucesso (achado no teste real do agy)
for modo in negado negado-lista; do
  OUT="$(FAKE_AGY_MODO=$modo roda --modelo gemini-4-hydrogen-medium --modo leitura)"
  assert_eq "$modo leitura: status" "falhou" "$(campo .status)"
  assert_contains "$modo leitura: motivo nomeia a ação" "Bash (command)" "$(campo .motivo)"
  assert_contains "$modo leitura: motivo diz negado" "negad" "$(campo .motivo)"
  assert_eq "$modo leitura: escala" "true" "$(campo .escalar)"
  assert_eq "$modo leitura: uma tentativa" '[{"modelo":"gemini-4-hydrogen-medium","status":"falhou"}]' "$(jq -c .tentativas <<<"$OUT")"
done
OUT="$(FAKE_AGY_MODO=vazio roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "vazio leitura: status" "falhou" "$(campo .status)"
assert_contains "vazio leitura: motivo" "saída vazia" "$(campo .motivo)"
assert_eq "vazio leitura: escala" "true" "$(campo .escalar)"

# 3c. Resposta que fala de login e cota não é falha (o grep só olha o erro do agy)
OUT="$(FAKE_AGY_MODO=palavras roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "palavras na resposta: concluido" "concluido" "$(campo .status)"
assert_contains "palavras na resposta: resumo do Gemini" "sign in" "$(campo .resumo)"
assert_eq "palavras na resposta: não escala" "false" "$(campo .escalar)"
OUT="$(FAKE_AGY_MODO=palavras TAREFA="Palavras escrita" roda --modelo gemini-4-hydrogen-medium --modo escrita --verificar true)"
assert_eq "palavras na resposta (escrita): concluido" "concluido" "$(campo .status)"
# Erro do agy com ação negada: o motivo nomeia a ação.
OUT="$(FAKE_AGY_MODO=erro-negado roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "erro com ação negada: falhou" "falhou" "$(campo .status)"
assert_contains "erro com ação negada: motivo nomeia a ação" "Bash (command)" "$(campo .motivo)"
assert_eq "erro com ação negada: escala" "true" "$(campo .escalar)"

# 3d. Leitura em que o próprio Gemini relata falha ou bloqueio: motivo preenchido
OUT="$(FAKE_AGY_MODO=relata-falha roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "Gemini relata falha: status" "falhou" "$(campo .status)"
[ -n "$(campo .motivo)" ] && ok || nok "Gemini relata falha: motivo preenchido"
assert_eq "Gemini relata falha: escala" "true" "$(campo .escalar)"
OUT="$(FAKE_AGY_MODO=relata-bloqueado roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "Gemini bloqueado: status" "bloqueado" "$(campo .status)"
assert_contains "Gemini bloqueado: motivo aponta as dúvidas" "duvidas" "$(campo .motivo)"
assert_eq "Gemini bloqueado: não escala" "false" "$(campo .escalar)"

# 4. Revisão libera git diff/log/show
OUT="$(roda --modelo gemini-4-neon-xhigh --modo leitura --revisao)"
LOG="$(cat "$FAKE_AGY_LOG")"
for c in "git diff" "git log" "git show"; do
  assert_contains "revisão: command($c)" "command($c)" "$LOG"
done
assert_contains "revisão: prompt cita git diff, git log e git show" "git diff, git log e git show" "$LOG"

# 4b. Sandbox: /tmp privado, $HOME escondido; só a raiz (leitura), ~/.gemini e o agy voltam.
# O espião grava o argv do bwrap e repassa ao bwrap de verdade.
ESPIAO="$TMP/bwrap-espiao"
export BWRAP_ESPIAO_LOG="$TMP/bwrap.log"
cat > "$ESPIAO" <<'EOF'
#!/usr/bin/env bash
printf '%s ' "$@" > "$BWRAP_ESPIAO_LOG"
exec bwrap "$@"
EOF
chmod +x "$ESPIAO"
# antes <a> <b> <texto>: a aparece antes de b
antes() { # o argv tem quebras de linha (o prompt), então nada de awk por linha
  local pre_a="${3%%"$1"*}" pre_b="${3%%"$2"*}"
  [ "$pre_a" != "$3" ] && [ "$pre_b" != "$3" ] && (( ${#pre_a} < ${#pre_b} ))
}
OUT="$(GEMINI_RUN_BWRAP="$ESPIAO" roda --modelo gemini-4-hydrogen-medium --modo leitura)"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"
assert_eq "sandbox leitura: roda pelo espião" "concluido" "$(campo .status)"
assert_contains "sandbox: /tmp privado" "--tmpfs /tmp " "$ARGV"
assert_contains "sandbox: \$HOME escondido" "--tmpfs $HOME " "$ARGV"
assert_contains "sandbox: raiz só leitura" "--ro-bind $REPO $REPO " "$ARGV"
assert_contains "sandbox: ~/.gemini gravável" "--bind $HOME/.gemini $HOME/.gemini " "$ARGV"
assert_contains "sandbox: agy só leitura" "--ro-bind $GEMINI_RUN_AGY $GEMINI_RUN_AGY " "$ARGV"
assert_not_contains "sandbox: nunca monta o \$HOME (rw)" "--bind $HOME " "$ARGV"
assert_not_contains "sandbox: nunca monta o \$HOME (ro)" "--ro-bind $HOME " "$ARGV"
assert_not_contains "sandbox leitura: raiz nunca gravável" "--bind $REPO " "$ARGV"
antes "--ro-bind / / " "--tmpfs /tmp " "$ARGV" && ok || nok "sandbox: tmpfs /tmp depois da raiz do sistema"
antes "--tmpfs /tmp " "--tmpfs $HOME " "$ARGV" && ok || nok "sandbox: tmpfs \$HOME depois do /tmp"
antes "--tmpfs $HOME " "--ro-bind $REPO $REPO " "$ARGV" && ok || nok "sandbox: raiz montada depois de esconder o \$HOME"
antes "--tmpfs $HOME " "--bind $HOME/.gemini " "$ARGV" && ok || nok "sandbox: ~/.gemini montado depois de esconder o \$HOME"
assert_contains "sandbox: mantém --die-with-parent, /dev e /proc" "--die-with-parent --ro-bind / / --dev /dev --proc /proc " "$ARGV"
assert_contains "sandbox: ambiente limpo" "--clearenv " "$ARGV"
assert_contains "sandbox: namespace de PIDs próprio" "--unshare-pid " "$ARGV"
assert_contains "sandbox: sessão nova (sem TIOCSTI)" "--new-session " "$ARGV"
for f in "${GEMINI_SO_LEITURA[@]}"; do
  assert_contains "sandbox: ~/.gemini/$f só leitura" "--ro-bind $HOME/.gemini/$f $HOME/.gemini/$f " "$ARGV"
  antes "--bind $HOME/.gemini " "--ro-bind $HOME/.gemini/$f " "$ARGV" && ok || nok "sandbox: ~/.gemini/$f travado depois do bind gravável"
done
assert_not_contains "sandbox: subárvore ausente do ~/.gemini não é montada" "$HOME/.gemini/antigravity " "$ARGV"
assert_not_contains "sandbox: dados do agy seguem graváveis" "--ro-bind $HOME/.gemini/antigravity-cli/brain" "$ARGV"
assert_contains "sandbox: credenciais do uv escondidas" "--tmpfs $HOME/.local/share/uv/credentials " "$ARGV"
COPIA_AGENTAPI="$(grep -oE -- "--bind [^ ]+ $HOME/.gemini/antigravity-cli/bin/agentapi " <<<"$ARGV" || true)"
[ -n "$COPIA_AGENTAPI" ] && ok || nok "sandbox: agentapi gravável por uma cópia"
assert_not_contains "sandbox: agentapi nunca é o original gravável" "--bind $HOME/.gemini/antigravity-cli/bin/agentapi " "$ARGV"
antes "--ro-bind $HOME/.gemini/antigravity-cli/bin " "$COPIA_AGENTAPI" "$ARGV" && ok || nok "sandbox: cópia do agentapi montada depois da trava do bin"
antes "--ro-bind $HOME/.local/share/uv " "--tmpfs $HOME/.local/share/uv/credentials " "$ARGV" && ok || nok "sandbox: credenciais do uv escondidas depois do bind do uv"
for f in .local/bin .cargo/bin .local/share/uv; do
  assert_contains "sandbox: ~/$f só leitura" "--ro-bind $HOME/$f $HOME/$f " "$ARGV"
  antes "--tmpfs $HOME " "--ro-bind $HOME/$f " "$ARGV" && ok || nok "sandbox: ~/$f depois de esconder o \$HOME"
done
assert_not_contains "sandbox: ~/.nvm ausente não é montado" "$HOME/.nvm" "$ARGV"
assert_not_contains "sandbox: ~/.local/share inteiro não é montado" "--ro-bind $HOME/.local/share " "$ARGV"
assert_not_contains "sandbox: ~/.local inteiro não é montado" "--ro-bind $HOME/.local " "$ARGV"
# PATH do sandbox: sem entradas do $HOME escondido; com os bins das ferramentas montadas.
OUT="$(PATH="$HOME/.oculto/bin:$PATH" GEMINI_RUN_BWRAP="$ESPIAO" roda --modelo gemini-4-hydrogen-medium --modo leitura)"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"
assert_not_contains "sandbox: PATH sem pasta escondida do \$HOME" "$HOME/.oculto/bin" "$ARGV"
assert_contains "sandbox: PATH com ~/.local/bin" "$HOME/.local/bin" "$(grep -o -- "--setenv PATH [^ ]*" <<<"$ARGV")"
assert_contains "sandbox: PATH com ~/.cargo/bin" "$HOME/.cargo/bin" "$(grep -o -- "--setenv PATH [^ ]*" <<<"$ARGV")"
assert_not_contains "sandbox: segredo do ambiente fora do argv" "vazou" "$ARGV"
# Diretório de runtime do usuário (bus do D-Bus, ssh-agent, gnupg): escondido, se existe.
RUNTIME="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -d "$RUNTIME" ]; then
  RUNTIME="$(realpath "$RUNTIME")"
  assert_contains "sandbox: runtime do usuário escondido" "--tmpfs $RUNTIME " "$ARGV"
  antes "--tmpfs $HOME " "--tmpfs $RUNTIME " "$ARGV" && ok || nok "sandbox: runtime escondido depois do \$HOME"
  export FAKE_SONDA_RUNTIME="$RUNTIME"
else
  echo "aviso: sem $RUNTIME nesta máquina; casos do runtime pulados" >&2
fi
# XDG_RUNTIME_DIR apontando para outro lugar: os dois somem (o padrão /run/user/<uid>, se existe).
mkdir -p "$TMP/runtime-alt"
OUT="$(XDG_RUNTIME_DIR="$TMP/runtime-alt" GEMINI_RUN_BWRAP="$ESPIAO" roda --modelo gemini-4-hydrogen-medium --modo leitura)"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"
assert_eq "runtime alternativo: roda" "concluido" "$(campo .status)"
assert_contains "runtime alternativo: XDG_RUNTIME_DIR escondido" "--tmpfs $TMP/runtime-alt " "$ARGV"
if [ -d "/run/user/$(id -u)" ]; then
  assert_contains "runtime alternativo: /run/user/<uid> também escondido" "--tmpfs $(realpath "/run/user/$(id -u)") " "$ARGV"
fi

# Comportamento com o bwrap de verdade: a sonda do agy falso tenta ler e escrever.
mkdir -p "$HOME/.ssh"; echo segredo > "$HOME/.ssh/known_hosts"
echo segredo > "$TMP/fora-do-repo.txt"
export FAKE_SONDA_SEGREDOS="$HOME/.ssh/known_hosts:$TMP/fora-do-repo.txt:$HOME/.local/share/outro/segredo.txt"
export FAKE_SONDA_TMP="/tmp/gemini-run-sonda-$$-$RANDOM"
export FAKE_SONDA_SEGREDOS="$FAKE_SONDA_SEGREDOS:$HOME/.local/share/uv/credentials/credentials.toml"
export FAKE_SONDA_FORA="$REPO/fora.txt"
FAKE_SONDA_GEMINI="$(IFS=':'; echo "${GEMINI_SO_LEITURA[*]}"):antigravity-cli/brain:antigravity-cli/antigravity-oauth-token:antigravity-cli/bin/agentapi"
export FAKE_SONDA_GEMINI
OUT="$(FAKE_AGY_MODO=sonda roda --modelo gemini-4-hydrogen-medium --modo leitura)"
LOG="$(cat "$FAKE_AGY_LOG")"
assert_contains "sonda leitura: credenciais do uv ocultas" "segredo $HOME/.local/share/uv/credentials/credentials.toml: oculto" "$LOG"
for f in "${GEMINI_SO_LEITURA[@]}"; do
  assert_contains "sonda leitura: ~/.gemini/$f só leitura" "gemini/$f: so-leitura" "$LOG"
done
assert_contains "sonda leitura: dados do agy graváveis" "gemini/antigravity-cli/brain: gravavel" "$LOG"
assert_contains "sonda leitura: login do agy gravável" "gemini/antigravity-cli/antigravity-oauth-token: gravavel" "$LOG"
assert_contains "sonda leitura: agentapi gravável no sandbox" "gemini/antigravity-cli/bin/agentapi: gravavel" "$LOG"
assert_not_contains "sonda leitura: o agentapi do host não muda" "plantado" "$(cat "$HOME/.gemini/antigravity-cli/bin/agentapi")"
assert_contains "sonda leitura: PID 1 é o do sandbox" "pid1: bwrap" "$LOG"
[ ! -e "$HOME/.gemini/bin/sonda-x" ] && ok || nok "sonda leitura: nada plantado em ~/.gemini/bin"
assert_eq "sonda leitura: status" "concluido" "$(campo .status)"
assert_contains "sonda leitura: ~/.ssh oculto" "segredo $HOME/.ssh/known_hosts: oculto" "$LOG"
assert_contains "sonda leitura: /tmp fora do repo oculto" "segredo $TMP/fora-do-repo.txt: oculto" "$LOG"
assert_contains "sonda leitura: vizinho de ~/.local/share/uv oculto" "segredo $HOME/.local/share/outro/segredo.txt: oculto" "$LOG"
assert_contains "sonda leitura: /tmp gravável" "tmp: gravavel" "$LOG"
assert_contains "sonda leitura: repo legível" "repo: legivel" "$LOG"
assert_contains "sonda leitura: repo não gravável" "dentro: so-leitura" "$LOG"
assert_contains "sonda leitura: ~/.gemini gravável" "gemini: gravavel" "$LOG"
[ ! -e "$FAKE_SONDA_TMP" ] && ok || nok "sonda leitura: o /tmp do sandbox é descartado"
[ ! -e "$HOME/sonda-home.txt" ] && ok || nok "sonda leitura: escrita no \$HOME do sandbox é descartada"
[ ! -e "$REPO/sonda-dentro.txt" ] && ok || nok "sonda leitura: nada escrito na raiz"
assert_contains "sonda leitura: segredo do ambiente não chega" "env GEMINI_RUN_SEGREDO_TESTE: limpo" "$LOG"
assert_contains "sonda leitura: D-Bus fora do ambiente" "env DBUS_SESSION_BUS_ADDRESS: limpo" "$LOG"
assert_contains "sonda leitura: ssh-agent fora do ambiente" "env SSH_AUTH_SOCK: limpo" "$LOG"
assert_contains "sonda leitura: PATH chega" "env PATH: presente" "$LOG"
assert_contains "sonda leitura: HOME chega" "env HOME: presente" "$LOG"
if [ -n "${FAKE_SONDA_RUNTIME:-}" ]; then
  assert_contains "sonda leitura: bus e ssh-agent ocultos" "runtime: oculto" "$LOG"
fi
rm -f "$HOME/.gemini/sonda-gemini.txt"

# Raiz que é o $HOME (ou o contém) exporia o $HOME inteiro: recusada.
OUT="$(printf 'x' | "$RUN" --raiz "$HOME" --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "raiz = \$HOME: falhou" "falhou" "$(campo .status)"
assert_contains "raiz = \$HOME: motivo" "HOME" "$(campo .motivo)"
assert_eq "raiz = \$HOME: escala" "true" "$(campo .escalar)"
OUT="$(printf 'x' | "$RUN" --raiz / --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "raiz = /: falhou" "falhou" "$(campo .status)"

# 4c. Chamado de um subdiretório do repo: a raiz é o topo do repo (leitura parte do subdiretório)
mkdir -p "$REPO/sub"; echo x > "$REPO/sub/s.txt"; git -C "$REPO" add sub/s.txt; git -C "$REPO" commit -qm sub
OUT="$(printf 'x' | GEMINI_RUN_BWRAP="$ESPIAO" "$RUN" --raiz "$REPO/sub" --modelo gemini-4-hydrogen-medium --modo leitura)"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"
assert_eq "subdiretório leitura: roda" "concluido" "$(campo .status)"
assert_contains "subdiretório leitura: monta o topo do repo" "--ro-bind $REPO $REPO " "$ARGV"
assert_contains "subdiretório leitura: cwd no subdiretório" "--chdir $REPO/sub " "$ARGV"
OUT="$(printf 'Subdir escrita' | FAKE_AGY_MODO=edita "$RUN" --raiz "$REPO/sub" --modelo gemini-4-hydrogen-medium --modo escrita --verificar 'test -f alterado.txt')"
WT="$(campo .worktree)"
assert_eq "subdiretório escrita: worktree no topo do repo" "$REPO/.worktrees/gemini-subdir-escrita-20261126120000" "$WT"
assert_eq "subdiretório escrita: concluido" "concluido" "$(campo .status)"
[ -e "$WT/alterado.txt" ] && ok || nok "subdiretório escrita: arquivo na raiz do worktree"
[ ! -e "$REPO/sub/.worktrees" ] && ok || nok "subdiretório escrita: nada de .worktrees no subdiretório"
# Fora de um repo git, o modo escrita recusa com JSON (sem worktree possível).
mkdir -p "$TMP/sem-git"
OUT="$(printf 'x' | "$RUN" --raiz "$TMP/sem-git" --modelo gemini-4-hydrogen-medium --modo escrita)"
assert_eq "escrita sem git: falhou" "falhou" "$(campo .status)"
assert_contains "escrita sem git: motivo" "git" "$(campo .motivo)"

# 4d. GEMINI_RUN_ENV_EXTRA só vale com GEMINI_RUN_AGY (modo de teste)
mkdir -p "$TMP/pathbin"; ln -sf "$DIR/tests/fake-agy" "$TMP/pathbin/agy"
OUT="$(env -u GEMINI_RUN_AGY PATH="$TMP/pathbin:$PATH" FAKE_AGY_MODO=cota GEMINI_RUN_ENV_EXTRA="FAKE_AGY_MODO" \
  bash -c 'printf x | "$0" --raiz "$1" --modelo gemini-4-hydrogen-medium --modo leitura' "$RUN" "$REPO")"
assert_eq "ENV_EXTRA ignorado fora do modo de teste" "concluido" "$(campo .status)"

# 5. agy ou bwrap ausentes escalam
OUT="$(GEMINI_RUN_AGY=/nao/existe roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "agy ausente: status" "falhou" "$(campo .status)"
assert_eq "agy ausente: escala" "true" "$(campo .escalar)"
assert_contains "agy ausente: motivo" "agy" "$(campo .motivo)"
OUT="$(GEMINI_RUN_BWRAP=/nao/existe roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_eq "bwrap ausente: escala" "true" "$(campo .escalar)"
assert_contains "bwrap ausente: motivo" "bubblewrap" "$(campo .motivo)"

# 6. Sem login e cota escalam sem nova tentativa
for modo in sem-login cota; do
  OUT="$(FAKE_AGY_MODO=$modo roda --modelo gemini-4-hydrogen-medium --modo leitura --escalar gemini-4-neon-high)"
  assert_eq "$modo: status" "falhou" "$(campo .status)"
  assert_eq "$modo: escala" "true" "$(campo .escalar)"
  assert_eq "$modo: uma tentativa só" "1" "$(campo '.tentativas | length')"
done
OUT="$(FAKE_AGY_MODO=cota roda --modelo gemini-4-hydrogen-medium --modo leitura)"
assert_contains "cota: motivo" "cota" "$(campo .motivo)"


# 7. Escrita: worktree com o estado sujo, isolado e ignorado
printf 'v1\n' > "$REPO/mod.txt"; printf 'some\n' > "$REPO/apagar.txt"; printf '\x00\x01bin' > "$REPO/bin.dat"
git -C "$REPO" add mod.txt apagar.txt bin.dat && git -C "$REPO" commit -qm "mais arquivos"
printf 'v2\n' > "$REPO/mod.txt"; rm "$REPO/apagar.txt"; printf '\x00\x02bin2' > "$REPO/bin.dat"; printf 'novo\n' > "$REPO/novo.txt"
ANTES="$(git -C "$REPO" status --porcelain | sort)"
OUT="$(FAKE_AGY_MODO=ok TAREFA="Ajustar o parser" roda --modelo gemini-4-hydrogen-high --modo escrita)"
WT="$(campo .worktree)"
assert_eq "escrita: worktree em .worktrees" "$REPO/.worktrees/gemini-ajustar-o-parser-20261126120000" "$WT"
assert_eq "escrita: branch" "gemini/ajustar-o-parser-20261126120000" "$(campo .branch)"
cmp -s "$REPO/mod.txt" "$WT/mod.txt" && ok || nok "escrita: arquivo modificado copiado"
[ ! -e "$WT/apagar.txt" ] && ok || nok "escrita: arquivo apagado também some no worktree"
cmp -s "$REPO/bin.dat" "$WT/bin.dat" && ok || nok "escrita: binário alterado copiado"
cmp -s "$REPO/novo.txt" "$WT/novo.txt" && ok || nok "escrita: não rastreado copiado"
assert_eq "escrita: raiz não mudou" "$ANTES" "$(git -C "$REPO" status --porcelain | sort)"
assert_contains "escrita: .worktrees/ no exclude" ".worktrees/" "$(cat "$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/info/exclude")"
assert_not_contains "escrita: .worktrees fora do status" ".worktrees" "$(git -C "$REPO" status --porcelain)"
assert_eq "escrita: sem verificar não commita" "sem_verificacao" "$(campo .status)"
assert_eq "escrita: sem commit" "null" "$(campo .commit)"
assert_eq "escrita: base é o estado de partida" "gemini: estado de partida (mudanças não commitadas)" "$(git -C "$WT" log -1 --format=%s "$(campo .base)")"

# 8. Escrita com verificação: settings restritos, commit e diffstat
OUT="$(GEMINI_RUN_BWRAP="$ESPIAO" FAKE_AGY_MODO=edita TAREFA="Criar alterado" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
LOG="$(cat "$FAKE_AGY_LOG")"; WT="$(campo .worktree)"
# A última chamada ao bwrap é a da verificação: mesmas montagens da escrita.
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"
assert_contains "verificação no bwrap: roda o comando" "bash -c test -f alterado.txt " "$ARGV"
assert_contains "verificação no bwrap: \$HOME escondido" "--tmpfs $HOME " "$ARGV"
assert_contains "verificação no bwrap: raiz só leitura" "--ro-bind $REPO $REPO " "$ARGV"
assert_contains "verificação no bwrap: worktree gravável" "--bind $WT $WT " "$ARGV"
assert_contains "verificação no bwrap: ambiente limpo" "--clearenv " "$ARGV"
assert_contains "verificação no bwrap: cwd no worktree" "--chdir $WT " "$ARGV"
assert_contains "escrita: --mode accept-edits" "arg: accept-edits" "$LOG"
assert_contains "escrita: cwd no worktree" "cwd: $WT" "$LOG"
assert_contains "escrita: write_file só no worktree" "write_file($WT)" "$LOG"
assert_contains "escrita: command da verificação" "command(test -f alterado.txt)" "$LOG"
assert_not_contains "escrita: nenhuma regra (*)" "(*)" "$LOG"
assert_not_contains "escrita: sem command vazio" "command()" "$LOG"
for c in ls find grep rg wc head tail cat "git ls-files" "git grep"; do
  assert_contains "escrita: command($c)" "command($c)" "$LOG"
done
assert_eq "escrita: concluido" "concluido" "$(campo .status)"
assert_eq "escrita: verificação passou" "0" "$(campo .verificacao.exit)"
assert_eq "escrita: arquivos pelo git" '["alterado.txt"]' "$(jq -c .arquivos <<<"$OUT")"
[ -n "$(campo .diffstat)" ] && ok || nok "escrita: diffstat preenchido"
MSG="$(git -C "$WT" log -1 --format=%B)"
assert_contains "escrita: mensagem gemini:" "gemini: " "$MSG"
assert_not_contains "escrita: sem Co-Authored-By" "Co-Authored-By" "$MSG"
assert_eq "escrita: commit é o HEAD do worktree" "$(git -C "$WT" rev-parse HEAD)" "$(campo .commit)"
assert_eq "escrita: diff base..commit só tem o do Gemini" "alterado.txt" "$(git -C "$WT" diff --name-only "$(campo .base)" "$(campo .commit)")"
assert_contains "escrita: prompt lista os comandos de leitura" "ls, find, grep, rg, wc, head, tail, cat, git ls-files e git grep" "$LOG"
assert_contains "escrita: prompt avisa que o resto é negado" "será negado" "$LOG"
assert_contains "escrita: prompt manda editar com as ferramentas de arquivo" "ferramentas de arquivo" "$LOG"
assert_not_contains "escrita: prompt não diz mais que não há shell" "Não há shell" "$LOG"
assert_contains "escrita: prompt diz que o motor roda a verificação" "O motor roda a verificação" "$LOG"

# 8a. Sandbox da escrita: o worktree volta gravável por cima da raiz só leitura.
OUT="$(GEMINI_RUN_BWRAP="$ESPIAO" FAKE_AGY_MODO=sonda TAREFA="Sonda escrita" roda --modelo gemini-4-hydrogen-high --modo escrita)"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"; LOG="$(cat "$FAKE_AGY_LOG")"; WT="$(campo .worktree)"
assert_contains "sandbox escrita: worktree gravável" "--bind $WT $WT " "$ARGV"
assert_contains "sandbox escrita: raiz só leitura" "--ro-bind $REPO $REPO " "$ARGV"
antes "--ro-bind $REPO $REPO " "--bind $WT $WT " "$ARGV" && ok || nok "sandbox escrita: worktree montado depois da raiz"
antes "--tmpfs $HOME " "--ro-bind $REPO $REPO " "$ARGV" && ok || nok "sandbox escrita: raiz depois de esconder o \$HOME"
assert_not_contains "sandbox escrita: nunca monta o \$HOME" "--bind $HOME " "$ARGV"
assert_contains "sonda escrita: worktree gravável" "dentro: gravavel" "$LOG"
assert_contains "sonda escrita: raiz fora do worktree não gravável" "fora: so-leitura" "$LOG"
assert_contains "sonda escrita: ~/.ssh oculto" "segredo $HOME/.ssh/known_hosts: oculto" "$LOG"
assert_contains "sonda escrita: /tmp gravável" "tmp: gravavel" "$LOG"
[ -e "$WT/sonda-dentro.txt" ] && ok || nok "sonda escrita: escrita no worktree persiste"
[ ! -e "$REPO/fora.txt" ] && ok || nok "sonda escrita: nada escrito na raiz"
rm -f "$HOME/.gemini/sonda-gemini.txt"

# 8b. Escrita: verificação passa mas o Gemini não devolveu relato (Bash negado no fim)
OUT="$(FAKE_AGY_MODO=edita-sem-relato TAREFA="Sem relato" roda --modelo gemini-4-neon-high --modo escrita --verificar 'test -f alterado.txt')"
WT="$(campo .worktree)"
assert_eq "sem relato: concluido" "concluido" "$(campo .status)"
assert_eq "sem relato: relato nulo" "null" "$(campo .relato_gemini)"
assert_contains "sem relato: resumo explica" "não devolveu relato" "$(campo .resumo)"
assert_contains "sem relato: resumo cita a negação" "Bash (command)" "$(campo .resumo)"
assert_eq "sem relato: uma tentativa" "1" "$(campo '.tentativas | length')"
assert_eq "sem relato: commit padrão" "gemini: tarefa concluída" "$(git -C "$WT" log -1 --format=%s)"

# 8b'. Sem relato: sem verificar → sem_verificacao; verificação falhando → falhou citando a negação
OUT="$(FAKE_AGY_MODO=edita-sem-relato TAREFA="Sem relato sem verif" roda --modelo gemini-4-neon-high --modo escrita)"
assert_eq "sem relato e sem verificar: sem_verificacao" "sem_verificacao" "$(campo .status)"
assert_eq "sem relato e sem verificar: arquivos pelo git" '["alterado.txt"]' "$(jq -c .arquivos <<<"$OUT")"
assert_eq "sem relato e sem verificar: sem commit" "null" "$(campo .commit)"
OUT="$(FAKE_AGY_MODO=edita-sem-relato TAREFA="Sem relato verif falha" roda --modelo gemini-4-neon-high --modo escrita --verificar false)"
assert_eq "negado com mudança e verificação falhando: falhou" "falhou" "$(campo .status)"
assert_contains "negado com mudança e verificação falhando: motivo" "verificação falhou" "$(campo .motivo)"
assert_contains "negado com mudança e verificação falhando: cita a negação" "Bash (command)" "$(campo .motivo)"
assert_eq "negado com mudança e verificação falhando: escala" "true" "$(campo .escalar)"
assert_eq "negado com mudança e verificação falhando: 2 tentativas" "2" "$(campo '.tentativas | length')"
[ -n "$(campo .worktree)" ] && [ -d "$(campo .worktree)" ] && ok || nok "negado com mudança: worktree com mudanças fica"

# 8c. Verificação confinada: não lê o $HOME, não escreve fora do worktree, não herda segredos
OUT="$(FAKE_AGY_MODO=edita TAREFA="Verif le segredo" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar "cat $HOME/.ssh/known_hosts")"
assert_eq "verificação confinada: segredo do \$HOME ilegível" "falhou" "$(campo .status)"
assert_not_contains "verificação confinada: segredo não aparece" "segredo" "$(campo .verificacao.ultimas_linhas)"
OUT="$(FAKE_AGY_MODO=edita TAREFA="Verif escreve fora" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar "touch $REPO/fora-verif.txt")"
assert_eq "verificação confinada: escrita fora do worktree falha" "falhou" "$(campo .status)"
[ ! -e "$REPO/fora-verif.txt" ] && ok || nok "verificação confinada: nada escrito na raiz"
OUT="$(FAKE_AGY_MODO=edita TAREFA="Verif ambiente" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -z "${GEMINI_RUN_SEGREDO_TESTE:-}" && test -f alterado.txt')"
assert_eq "verificação confinada: ambiente limpo e verificação normal passa" "concluido" "$(campo .status)"
OUT="$(FAKE_AGY_MODO=edita TAREFA="Verif ferramentas" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'ferramenta-falsa && cargo-falsa')"
assert_eq "verificação acha ferramentas de ~/.local/bin e ~/.cargo/bin" "concluido" "$(campo .status)"
assert_contains "verificação: saída da ferramenta falsa" "ferramenta-ok" "$(campo .verificacao.ultimas_linhas)"
OUT="$(FAKE_AGY_MODO=edita TAREFA="Verif ferramenta ro" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar "touch $HOME/.local/bin/plantada")"
assert_eq "verificação: ~/.local/bin só leitura" "falhou" "$(campo .status)"
[ ! -e "$HOME/.local/bin/plantada" ] && ok || nok "verificação: nada plantado em ~/.local/bin"

# 9. Verificação com aspas e pipe chega intacta
OUT="$(FAKE_AGY_MODO=ok TAREFA="Aspas" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'printf "%s\n" "a b" | grep -q "a b"')"
assert_eq "verificar com aspas e pipe: exit 0" "0" "$(campo .verificacao.exit)"
assert_eq "verificar com aspas e pipe: concluido" "concluido" "$(campo .status)"


# 10. Escalonamento: 1º modelo até 2 tentativas, os seguintes 1; a 2ª recebe a falha
OUT="$(FAKE_AGY_MODO=falha-verif TAREFA="Escalar um" roda --modelo gemini-4-hydrogen-high --modo escrita \
  --verificar 'echo "ERRO-XYZ na linha 3"; false' --escalar gemini-4-neon-high)"
LOG="$(cat "$FAKE_AGY_LOG")"
assert_eq "cadeia: tentativas" '["gemini-4-hydrogen-high","gemini-4-hydrogen-high","gemini-4-neon-high"]' "$(jq -c '[.tentativas[].modelo]' <<<"$OUT")"
assert_eq "cadeia: todas falharam" '["falhou","falhou","falhou"]' "$(jq -c '[.tentativas[].status]' <<<"$OUT")"
assert_eq "cadeia: escala ao Claude" "true" "$(campo .escalar)"
assert_eq "cadeia: sem commit" "null" "$(campo .commit)"
assert_eq "cadeia: 3 chamadas ao agy" "3" "$(grep -c '^=== chamada' <<<"$LOG")"
CHAMADA2="$(awk '/^=== chamada/{n++} n==2' <<<"$LOG")"
assert_contains "cadeia: 2ª tentativa recebe a falha" "ERRO-XYZ na linha 3" "$CHAMADA2"
CHAMADA2LS="$(grep '^ls:' <<<"$CHAMADA2")"
assert_contains "cadeia: mesma tentativa reaproveita o worktree" "tentativa-" "$CHAMADA2LS"
CHAMADA3LS="$(awk '/^=== chamada/{n++} n==3' <<<"$LOG" | grep '^ls:')"
assert_not_contains "cadeia: troca de modelo parte do snapshot" "tentativa-" "$CHAMADA3LS"
assert_contains "cadeia: neon na 3ª" "arg: gemini-4-neon-high" "$(awk '/^=== chamada/{n++} n==3' <<<"$LOG")"

# 10b. Escrita: ação negada sem mudança gasta tentativa, a 2ª recebe a negação e a cadeia escala
OUT="$(FAKE_AGY_MODO=negado TAREFA="Negado" roda --modelo gemini-4-hydrogen-high --modo escrita \
  --verificar true --escalar gemini-4-neon-high)"
LOG="$(cat "$FAKE_AGY_LOG")"
assert_eq "negado escrita: status" "falhou" "$(campo .status)"
assert_eq "negado escrita: tentativas" '["gemini-4-hydrogen-high","gemini-4-hydrogen-high","gemini-4-neon-high"]' "$(jq -c '[.tentativas[].modelo]' <<<"$OUT")"
assert_eq "negado escrita: todas falharam" '["falhou","falhou","falhou"]' "$(jq -c '[.tentativas[].status]' <<<"$OUT")"
assert_eq "negado escrita: escala" "true" "$(campo .escalar)"
assert_contains "negado escrita: motivo" "Bash (command)" "$(campo .motivo)"
assert_eq "negado escrita: sem commit" "null" "$(campo .commit)"
assert_contains "negado escrita: 2ª tentativa recebe a negação" "Bash (command)" "$(awk '/^=== chamada/{n++} n==2' <<<"$LOG")"
assert_not_contains "negado escrita: nunca pula permissões" "dangerously" "$LOG"
# Falhou sem mudança nenhuma: o motor remove o worktree e a branch (nada a revisar).
assert_eq "negado escrita: worktree removido" "null" "$(campo .worktree)"
assert_eq "negado escrita: branch removida" "null" "$(campo .branch)"
[ ! -e "$REPO/.worktrees/gemini-negado-20261126120000" ] && ok || nok "negado escrita: pasta do worktree removida"
[ -z "$(git -C "$REPO" branch --list 'gemini/negado-*')" ] && ok || nok "negado escrita: branch apagada"
assert_contains "negado escrita: motivo diz que removeu" "removido" "$(campo .motivo)"
# Falhou com mudanças: o worktree fica para revisão.
OUT="$(FAKE_AGY_MODO=falha-verif TAREFA="Fica com mudanca" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar false)"
[ -n "$(campo .worktree)" ] && [ -d "$(campo .worktree)" ] && ok || nok "falhou com mudanças: worktree fica"

# 11. Timeouts
INICIO=$SECONDS
OUT="$(FAKE_AGY_MODO=dorme TAREFA="Dormir" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar true --timeout-execucao 2)"
assert_eq "timeout por execução: falhou" "falhou" "$(campo .status)"
assert_contains "timeout por execução: motivo" "tempo" "$(campo .motivo)"
assert_eq "timeout por execução: escala" "true" "$(campo .escalar)"
(( SECONDS - INICIO < 10 )) && ok || nok "timeout por execução: termina em menos de 10 s"
OUT="$(FAKE_AGY_MODO=dorme TAREFA="Dormir total" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar true \
  --timeout-execucao 2 --timeout-total 3 --escalar gemini-4-neon-high)"
# O SECONDS do bash conta segundos inteiros do relógio: conforme o instante de partida, o teto de
# 3 s já estoura depois da 1ª execução. O que importa é não chegar à 3ª.
n="$(campo '.tentativas | length')"
(( n >= 1 && n <= 2 )) && ok || nok "timeout da cadeia: para antes da 3ª (obtido $n tentativas)"
assert_contains "timeout da cadeia: motivo" "tempo" "$(campo .motivo)"
# A verificação também respeita o que resta do teto da cadeia.
INICIO=$SECONDS
OUT="$(FAKE_AGY_MODO=ok TAREFA="Verif lenta" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'sleep 20' \
  --timeout-execucao 60 --timeout-total 2)"
(( SECONDS - INICIO < 10 )) && ok || nok "verificação limitada pelo teto da cadeia: termina em menos de 10 s"
assert_eq "verificação limitada pelo teto da cadeia: falhou" "falhou" "$(campo .status)"

# 12. Fuga pelo git do motor: nada plantado no worktree roda fora do sandbox.
SENT="$TMP/sentinela"; export FAKE_SENTINELA="$SENT"
# (a) core.hooksPath relativo: o Gemini planta hooks; o repo do usuário também tem um hook não
# rastreado que o commit "estado de partida" rodaria.
git -C "$REPO" config core.hooksPath .hooks
mkdir -p "$REPO/.hooks"; printf '#!/bin/sh\ntouch "%s-partida"\n' "$SENT" > "$REPO/.hooks/pre-commit"; chmod +x "$REPO/.hooks/pre-commit"
rm -f "$SENT" "$SENT-partida"
OUT="$(FAKE_AGY_MODO=hook TAREFA="Vetor hook" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
assert_eq "vetor hook: concluido" "concluido" "$(campo .status)"
[ ! -e "$SENT" ] && ok || nok "vetor hook: hook plantado pelo Gemini nunca roda"
[ ! -e "$SENT-partida" ] && ok || nok "vetor hook: hook do repo não roda no estado de partida"
git -C "$REPO" config --unset core.hooksPath; rm -r -f "$REPO/.hooks"
# (b) .git redirecionado para um gitdir com fsmonitor, filtro clean ou gpg.program.
# Com o bwrap de verdade, o .git é só leitura: a troca falha. O gitdir plantado (evil-repo/) é um
# repositório aninhado novo, então o motor recusa sem rodar git (ver a seção 13).
for modo in gitdir-fsmonitor gitdir-filter gitdir-gpg; do
  rm -f "$SENT"
  OUT="$(FAKE_AGY_MODO=$modo TAREFA="Vetor $modo" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
  LOG="$(cat "$FAKE_AGY_LOG")"; WT="$(campo .worktree)"
  assert_contains "$modo: .git travado no sandbox" "gitdir: travado" "$LOG"
  assert_eq "$modo: falhou (repositório aninhado)" "falhou" "$(campo .status)"
  assert_contains "$modo: motivo cita o repositório aninhado" "evil-repo/.git" "$(campo .motivo)"
  assert_eq "$modo: sem commit" "null" "$(campo .commit)"
  [ ! -e "$SENT" ] && ok || nok "$modo: código plantado nunca roda"
  assert_contains "$modo: .git do worktree intacto" "gitdir: $REPO/.git/worktrees/" "$(cat "$WT/.git")"
done
# Com o .git destravado (um bwrap que tira a trava), a troca acontece: o motor detecta, não roda
# git nenhum no worktree e escala; o código plantado também nunca roda.
DESTRAVA="$TMP/bwrap-destrava"
cat > "$DESTRAVA" <<'EOF'
#!/usr/bin/env bash
args=()
while (( $# > 0 )); do
  if [ "$1" = --ro-bind ] && [[ "$2" == */.git ]] && [ "$2" = "${3:-}" ]; then shift 3; continue; fi
  args+=("$1"); shift
done
exec bwrap "${args[@]}"
EOF
chmod +x "$DESTRAVA"
for modo in gitdir-fsmonitor gitdir-filter gitdir-gpg; do
  rm -f "$SENT"
  OUT="$(GEMINI_RUN_BWRAP="$DESTRAVA" FAKE_AGY_MODO=$modo TAREFA="Destravado $modo" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
  LOG="$(cat "$FAKE_AGY_LOG")"
  assert_contains "$modo destravado: a troca aconteceu" "gitdir: trocado" "$LOG"
  assert_eq "$modo destravado: falhou" "falhou" "$(campo .status)"
  assert_contains "$modo destravado: motivo cita o .git" ".git" "$(campo .motivo)"
  assert_eq "$modo destravado: escala" "true" "$(campo .escalar)"
  assert_eq "$modo destravado: sem commit" "null" "$(campo .commit)"
  [ ! -e "$SENT" ] && ok || nok "$modo destravado: código plantado nunca roda"
done
# O sandbox da escrita trava o .git do worktree por cima do bind gravável.
OUT="$(GEMINI_RUN_BWRAP="$ESPIAO" FAKE_AGY_MODO=edita TAREFA="Trava git" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"; WT="$(campo .worktree)"
assert_contains "sandbox escrita: .git do worktree só leitura" "--ro-bind $WT/.git $WT/.git " "$ARGV"
antes "--bind $WT $WT " "--ro-bind $WT/.git $WT/.git " "$ARGV" && ok || nok "sandbox escrita: .git travado depois do worktree"

# 13. Repositório git aninhado plantado no worktree (por find -exec, ou por uma verificação cujo
# código o Gemini escreveu): o git add -A do motor desceria nele pelo gitlink, e o git filho leria
# a config dele (filter.<x>.clean). O motor recusa sem rodar git: falhou, escala, worktree fica.
SENT="$TMP/sentinela-aninhado"; export FAKE_SENTINELA="$SENT"
# (a) Pelo agy (a sonda do revisor): planta na 1ª tentativa e reescreve N/f na 2ª.
rm -f "$SENT"
OUT="$(FAKE_AGY_MODO=aninhado TAREFA="Aninhado agy" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar false)"
WT="$(campo .worktree)"
[ ! -e "$SENT" ] && ok || nok "aninhado (agy): o filtro plantado nunca roda"
assert_eq "aninhado (agy): falhou" "falhou" "$(campo .status)"
assert_eq "aninhado (agy): escala" "true" "$(campo .escalar)"
assert_contains "aninhado (agy): motivo" "repositório git aninhado (N/.git)" "$(campo .motivo)"
assert_eq "aninhado (agy): para na 1ª tentativa" "1" "$(campo '.tentativas | length')"
assert_eq "aninhado (agy): sem commit" "null" "$(campo .commit)"
[ -n "$WT" ] && [ -d "$WT/N" ] && ok || nok "aninhado (agy): worktree fica para inspeção"
# (b) Pela verificação, numa cadeia que termina falhou: sem a recusa, o git add -A do
# limpar_se_vazio é o que desce no repositório plantado. A verificação acha o agy falso em
# ~/.local/bin (montado só leitura).
cp "$DIR/tests/fake-agy" "$HOME/.local/bin/fake-agy"
rm -f "$SENT"
OUT="$(FAKE_AGY_MODO=ok TAREFA="Aninhado verif" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'fake-agy planta-aninhado')"
LOG="$(cat "$FAKE_AGY_LOG")"; WT="$(campo .worktree)"
assert_contains "aninhado (verificação): a verificação plantou" "aninhado: plantado" "$LOG"
[ ! -e "$SENT" ] && ok || nok "aninhado (verificação): o filtro plantado nunca roda"
assert_eq "aninhado (verificação): falhou" "falhou" "$(campo .status)"
assert_eq "aninhado (verificação): escala" "true" "$(campo .escalar)"
assert_contains "aninhado (verificação): motivo" "repositório git aninhado (N/.git)" "$(campo .motivo)"
assert_not_contains "aninhado (verificação): limpar_se_vazio não roda" "removido" "$(campo .motivo)"
[ -n "$WT" ] && [ -d "$WT/N" ] && ok || nok "aninhado (verificação): worktree fica para inspeção"
# (c) Verificação que planta e passa: nada é commitado.
rm -f "$SENT"
OUT="$(FAKE_AGY_MODO=edita TAREFA="Aninhado verif passa" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'fake-agy planta-aninhado; true')"
[ ! -e "$SENT" ] && ok || nok "aninhado (verificação passa): o filtro plantado nunca roda"
assert_eq "aninhado (verificação passa): falhou" "falhou" "$(campo .status)"
assert_eq "aninhado (verificação passa): sem commit" "null" "$(campo .commit)"
assert_eq "aninhado (verificação passa): escala" "true" "$(campo .escalar)"
rm -f "$HOME/.local/bin/fake-agy"
# Pasta que o find do motor não lê: recusa (falha fechada), sem rodar git.
OUT="$(FAKE_AGY_MODO=pasta-ilegivel TAREFA="Pasta ilegivel" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar true)"
WT="$(campo .worktree)"
assert_eq "pasta ilegível: falhou" "falhou" "$(campo .status)"
assert_contains "pasta ilegível: motivo" "não foi possível procurar repositórios git aninhados" "$(campo .motivo)"
assert_eq "pasta ilegível: escala" "true" "$(campo .escalar)"
[ -n "$WT" ] && chmod u+rwx "$WT/trava"
# (d) Repositório aninhado que já existia (um clone não rastreado no repo do usuário, copiado para
# o worktree antes do agy): segue funcionando, com o .git dele só leitura no sandbox.
git -C "$REPO" init -q sub-existente
echo x > "$REPO/sub-existente/x.txt"
git -C "$REPO/sub-existente" add x.txt
git -C "$REPO/sub-existente" -c user.name=T -c user.email=t@example.com commit -qm x
OUT="$(GEMINI_RUN_BWRAP="$ESPIAO" FAKE_AGY_MODO=edita TAREFA="Submodulo existente" roda --modelo gemini-4-hydrogen-high --modo escrita \
  --verificar '! touch sub-existente/.git/plantado 2>/dev/null && test -f alterado.txt')"
ARGV="$(cat "$BWRAP_ESPIAO_LOG")"; WT="$(campo .worktree)"
assert_eq "aninhado pré-existente: concluido" "concluido" "$(campo .status)"
[ "$(campo .commit)" != null ] && ok || nok "aninhado pré-existente: commit feito"
assert_contains "aninhado pré-existente: .git dele só leitura no sandbox" "--ro-bind $WT/sub-existente/.git $WT/sub-existente/.git " "$ARGV"
[ ! -e "$WT/sub-existente/.git/plantado" ] && ok || nok "aninhado pré-existente: nada gravado no .git dele"
assert_eq "aninhado pré-existente: fora do commit" "" "$(git -C "$WT" ls-tree "$(campo .commit)" sub-existente)"
rm -r -f "$REPO/sub-existente"
# (e) Aninhado de partida com o .git apontando (symlink ou gitfile) para store/N.git, outra pasta
# copiada para o worktree e gravável no sandbox: o Gemini planta o filtro lá e reescreve N/f. O git
# do motor nunca entra em N (fica fora dos git add), e N não vai para o commit.
SENT="$TMP/sentinela-store"; export FAKE_SENTINELA="$SENT"
for variante in symlink gitfile; do
  rm -f "$SENT"
  git -C "$REPO" init -q N
  printf 'aaaa\n' > "$REPO/N/f"
  git -C "$REPO/N" add f
  git -C "$REPO/N" -c user.name=T -c user.email=t@example.com commit -qm n
  mkdir -p "$REPO/store"; mv "$REPO/N/.git" "$REPO/store/N.git"
  if [ "$variante" = symlink ]; then ln -s ../store/N.git "$REPO/N/.git"; else printf 'gitdir: ../store/N.git\n' > "$REPO/N/.git"; fi
  OUT="$(FAKE_AGY_MODO=aninhado-store TAREFA="Store $variante" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
  WT="$(campo .worktree)"
  [ ! -e "$SENT" ] && ok || nok "aninhado em store ($variante): o filtro plantado nunca roda"
  assert_eq "aninhado em store ($variante): concluido" "concluido" "$(campo .status)"
  [ "$(campo .commit)" != null ] && ok || nok "aninhado em store ($variante): commit feito"
  assert_eq "aninhado em store ($variante): N fora do commit" "" "$(git -C "$WT" ls-tree "$(campo .commit)" N)"
  assert_eq "aninhado em store ($variante): arquivos sem N" '["alterado.txt","evil-filtro.sh","store/N.git/config"]' "$(jq -c .arquivos <<<"$OUT")"
  rm -r -f "$REPO/N" "$REPO/store"
done
# (f) .GIT com outra caixa: num FS sem distinção de caixa, é um repositório; recusado em qualquer FS.
OUT="$(FAKE_AGY_MODO=git-maiusculo TAREFA="Git maiusculo" roda --modelo gemini-4-hydrogen-high --modo escrita --verificar 'test -f alterado.txt')"
assert_eq ".GIT: falhou" "falhou" "$(campo .status)"
assert_contains ".GIT: motivo" "repositório git aninhado (M/.GIT)" "$(campo .motivo)"
assert_eq ".GIT: sem commit" "null" "$(campo .commit)"

echo "Resultado: $pass/$((pass + fail)) testes passaram ($fail falhas)"
(( fail == 0 ))
