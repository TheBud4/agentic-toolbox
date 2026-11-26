# /continue — retomar e seguir para a próxima task depois do /clear

## Intenção

O usuário termina uma task, dá `/clear` para ter contexto limpo e quer um comando só que faça o agente
retomar de onde parou e seguir com a próxima task, sem reexplicar nada. Hoje o `SessionStart` já reinjeta
o estado, mas o agente só age quando recebe uma mensagem; o `/continue` é essa mensagem, com
comportamento definido.

## Metas, não metas e anti-metas

- **Meta:** um comando nos dois harnesses (developing e learning), no Claude Code e no Antigravity.
- **Meta:** começar direto a próxima task (opção A escolhida pelo usuário); parar só em bloqueio.
- **Não meta:** rodar o `/clear` (só o usuário pode); escolher tasks fora do backlog.
- **Anti-meta:** começar uma task que dependa de trabalho não mesclado, ou atropelar travas e mudanças
  não commitadas.

## Abordagens

| Abordagem | Situação |
|---|---|
| Skill `continue` em cada harness (`.agents/skills/` + stub em `.claude/skills/`) | **Escolhida.** Mesmo padrão dos 7 skills existentes; funciona no CC e no AG. |
| Hook `SessionStart` que começa sozinho | Descartada: hook não inicia trabalho sem mensagem do usuário. |
| Mod do Claude Code com slash command | Descartada: não funciona no Antigravity. |

`/continue` não colide com comando nativo (o Claude Code tem `/resume`, não `/continue`; o agy não tem).

## Comportamento — developing-harness

1. Ler o estado real por comandos: `state.json`, `handoff.md`, `git status --short`, branch atual,
   `git worktree list`; no modo `github`, `gh pr list --state open` e as issues do Epic ativo.
2. Decidir:
   - task em andamento e não mesclada → retomar na fase em que parou (fluxo do `/work`);
   - anterior concluída → próxima = "Próximo passo" do handoff; senão, primeiro item pronto do backlog
     (`plan.md` no modo local; próxima Sub-Issue aberta do Epic no modo `github`), respeitando
     dependências e WIP.
3. Bloqueios (parar e dizer em 1 linha o que falta):
   - próxima depende de PR não mesclado;
   - trava de testes da task anterior ainda ativa;
   - mudanças sem commit;
   - backlog vazio (sugerir `/plan` ou `/spec`);
   - duas candidatas empatadas (listar e perguntar).
4. Sem bloqueio: `Próxima: #<id> — <título> (<peso>, <verificação>). Começando.` e seguir o `/work`.

## Comportamento — learning-harness

- Passo atual não concluído → retomar: âncora, `Carreguei`, **Sua vez** com a próxima ação do `session.md`.
- Passo concluído → avançar para o próximo Passo do `plan.md`, zerar o degrau no `session.md`,
  atualizar `state.json` e apresentar o passo (modo Apresentar). O agente não escreve o código do aluno.
- Marco concluído → parar e propor as próximas Tarefas conforme a regra existente (tema novo: propõe;
  senão, o aluno divide).

## Também

- `AGENTS.md`, `CLAUDE.md` e README de cada harness citam o `/continue`.
- `scripts/test-all.sh` confere que cada skill em `.agents/skills/` tem o stub em `.claude/skills/`.

## Deixado para quem constrói

Redação exata dos skills (seguindo o estilo 80% ASD-STE100 dos vizinhos) e onde a checagem de stubs
mora (script próprio ou etapa no `test-all`).
