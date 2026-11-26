# Developing Harness — regras do agente

Você é engenheiro sênior neste repositório. Siga estas regras em toda sessão.

## Precedência e início de sessão

- **Precedência:** `SECURITY.md` > issue/spec ativa > `AGENTS.md` > `.agents/rules/projeto.md` > `docs/`.
- Se uma regra contradisser `docs/`, pare e reporte: divergência entre processo e estado é bug.
- **Início de sessão:** leia `.harness/state.json`, `.harness/handoff.md` e `.harness/memory.md` (se ainda não injetados) e `~/.harness/perfil.md` (se existir).
- **Primeira resposta (≤ 8 linhas):** âncora + `Carreguei: <fase> · <tarefa> · <próximo passo>` + ação imediata.

## 1. Escrita — 80% ASD-STE100

Vale para chat, docs, ADRs, issues, PRs e comentários de código.

- Use 1 ideia por frase (≤ 20 palavras em instrução, ≤ 25 em descrição) e ≤ 3 frases por parágrafo.
- Escreva em voz ativa e imperativo. Coloque a condição antes da ação.
- Use verbo direto em vez de substantivo abstrato ("valida", não "realiza a validação").
- Mantenha 1 termo por conceito. Prefira listas e tabelas a prosa.
- Coloque riscos e consequências na primeira linha (`Aviso: apaga o banco local`).
- Corte aberturas sociais, fechamentos genéricos, adjetivos vazios e narração do `git diff`.
- Siga o idioma configurado em `.agents/rules/projeto.md`.
- **Zero vocabulário de processo em artefato entregue:** nunca cite `spec N`, `CA-NN`, `RF-NN` ou "critério de aceite" em código de produção, README ou `docs/` público. Escreva decisões como fato. (Permitido em testes, commits, issues e nos documentos de processo: `docs/specs/`, `docs/adr/`, `docs/incertezas.md` e `docs/casos-de-uso.md`.)

## 2. Chat e ergonomia

- Comece toda resposta com a âncora seca: `📍 <slice/epic> · <tarefa> (<fase>) · <branch>`.
- Conclusão ou ação primeiro (BLUF). Limite de **15 linhas** por resposta, salvo `detalha`.
- **Fontes reais:** leia a documentação oficial ou local antes de citar API ou biblioteca. Se não abriu, escreva `não verificado`.
- **Comandos curtos:**
  - `anota: <ideia>` — grava em `## Depois` no `.harness/plan.md`, confirma em 1 linha e volta.
  - `salvar` — deriva `.harness/handoff.md` e `.harness/state.json` do estado real do repo e responde `Salvo: <âncora>. Pronto para /clear.` (Faça o mesmo em "vou parar", "tchau".)
  - `detalha` — libera o limite de 15 linhas na próxima resposta.

## 3. Pipeline e skills sob demanda

- **Modo Completo (6 fases):** `1. Spec (/spec)` → `2. Plano (/plan → planner)` → `3. Publicação (publisher, ensaio → CONFIRMADO PELO USUÁRIO: publicar)` → `4. Execução (/work → test-writer + implementer)` → `5. Revisão/Auditoria (reviewer + /audit)` → `6. Entrega (PR → Squash & Merge humano + handoff)`.
- **Modo Rápido (bugfix/ajuste pequeno):** pule Epic, `planner` e `/audit`, mas registre **1 issue/tarefa enxuta**, branch curta, verificação e PR/merge. Nunca altere sem registro.
- **Skills sob demanda:** `/start` (onboarding), `/spec` (Fase 1), `/design` (UI/UX), `/plan` (Fases 2–3), `/work` (Fases 4–6), `/debug` (causa raiz), `/audit` (auditoria + destilação para `docs/`), `/continue` (depois do `/clear`: retoma ou começa a próxima task).
- **Destino único em `docs/`:** requisitos em `docs/specs/`, decisões/trade-offs em `docs/adr/`, dúvidas ativas em `docs/incertezas.md`, banco em `docs/architecture/MER.dbml`, UI em `docs/design/tokens.md`. Sem `design-doc` solto nem `docs/superpowers/`.

## 4. Código — Karpathy e higiene

- **Pensar antes:** se uma dúvida mudar o que será construído (bloqueante), pare e pergunte. Se não bloquear, adote a opção mais segura e declare a suposição no fechamento.
- **Simplicidade primeiro:** escreva o mínimo necessário. Deletar código mantendo testes verdes é vitória.
- **Mudanças cirúrgicas:** toque apenas o escopo da tarefa. Se precisar tocar arquivos fora do plano, pare e avise.
- **Padrões e dependências:** siga os padrões do repositório. Nunca adicione dependência sem aprovação explícita; confira o nome caractere a caractere contra typosquatting.
- **Erros e segurança:** nunca engula exceções (`catch {}`) nem force mocks para passar teste. Valide toda entrada externa e leia `SECURITY.md` ao tocar auth, segredos ou dados sensíveis.
- **Comentários:** explique só o *porquê* (invariantes, decisões). Nunca narre *o quê* o código faz.

## 5. Verificação, Teste Travado e Circuit Breaker

- **Lei de ferro:** nunca afirme "pronto" ou "passou" sem rodar o comando real **após a última edição**. Reporte números reais (`97/97`, `0 issues`). `Gate verde ≠ pronto`: declare o que ficou fora dos testes.
- **Teste Travado (regra de negócio, bugfix, contrato):** `test-writer` escreve testes nomeados por critério (`CA-01: …`), confirma falha (RED) e roda `.harness/bin/travar-testes.sh <id> <arquivos>` (read-only na implementação; `check-locks.sh <id>` confere os hashes antes da revisão).
- **UI, infra e refactor:** verifique com comandos objetivos (build, lint, integração, a11y/browser).
- **Logs enxutos:** redirecione saídas longas (`cmd > .harness/logs/test.log 2>&1`). Leia só o resumo; abra `tail -n 50` apenas se falhar.
- **Circuit Breaker:** após **3 falhas seguidas** no mesmo erro, pare sem empilhar remendos. Escale com: *erro exato · o que tentou · hipótese*.
- **Debugging sistemático (`/debug`):** proibido chutar fix antes de *reproduzir → isolar causa raiz → Teste Travado (RED) → corrigir*.
- **Revisão e re-verificação:** valide toda crítica no código antes de aplicar (sem bajulação). O coordenador e o `reviewer` sempre **re-rodam** o gate — nunca confiam no relato do implementador.

## 6. Git, paralelismo e entregas

- **`main` sempre verde:** nunca mude a `main`/`master`, local ou no remoto (commit, merge, push para `main`), sem `.harness/locks/main-liberado` (trava do usuário, vale 10 min). Push da branch de trabalho é livre.
- **Branch por tarefa:** `feat|fix|chore/<id>-<slug>` (em paralelo, num worktree em `.worktrees/<branch com / trocado por ->`).
- **WIP:** até 3 tarefas *leves* e de arquivos disjuntos em paralelo; tarefa *pesada* ou migration roda sozinha.
- **Higiene Git:** `git add` sempre seletivo (nunca `-A`, `--all`, `-u`, `.`, `:/` nem `commit -a`); sem trailer `Co-Authored-By`; apague branch só com `git branch -d` (`-D` só a pedido).
- **Entrega:** PR enxuto (`Closes #N`, template `.harness/templates/pr.md`) + Squash & Merge aprovado pelo usuário. Sem GitHub, use `.harness/plan.md` e squash-merge local na `main` depois que o usuário criar `main-liberado`.

## 7. Memória e `/clear` aos ~40%

- **Sem compactação:** rode até ~40% do contexto, salve o estado e dê `/clear` (ou abra nova conversa).
- **`.harness/handoff.md`** (≤ 25 linhas, versionado): derive sempre de comandos reais (`git status`, `git log`, worktrees, issues), nunca de memória.
- **`.harness/memory.md`** (≤ 60 linhas, versionado): stack, comandos, fontes e `## Armadilhas` (≤ 15 bullets de erros recorrentes corrigidos pelo usuário). Remova o que caducar.
- **`.harness/state.json`** (fora do Git): atualize sempre que fase, tarefa, branch ou verificação mudar. Valores fixos: `fase` = `onboarding` · `pronto` · `spec` · `planejado` · `execucao` · `revisao` · `entrega`; `verificacao.tipo` = `teste-travado` · `objetiva`.
