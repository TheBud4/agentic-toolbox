# CLAUDE.md

Orientação para o Claude Code neste repositório.

## O que é

Caixa de ferramentas pessoal para trabalhar com IA: harnesses (templates copiados para outros projetos) e plugins. Tudo em português (pt-BR): docs, comentários, mensagens de commit e textos que o usuário vê.

```text
catalog.json        índice dos itens (lido pelo CLI ray para instalar)
harnesses/          developing-harness, learning-harness e _shared/ (scripts comuns)
plugins/            claude-mods (marketplace de mods do Claude Code; tem o próprio CLAUDE.md)
scripts/            test-all.sh e sync-shared.sh
.github/workflows/  ci.yml (espelha scripts/test-all.sh)
```

## Comandos

```bash
scripts/test-all.sh            # tudo: sincronia, sintaxe, shellcheck, suítes bash, plugins, tsc
scripts/test-all.sh --harness  # só a parte de shell (o que o CI exige)
scripts/sync-shared.sh         # copia harnesses/_shared/bin/ para os dois templates
```

Rode `scripts/test-all.sh` antes de dar uma mudança por pronta e cite o resumo que ele imprime. Sem `shellcheck` instalado: `uvx --from shellcheck-py shellcheck`.

## Regras do repositório

- **Item novo:** pasta `<categoria>/<nome-em-kebab-case>/` com `README.md` em pt-BR, e registro no `catalog.json` e na tabela do `README.md` da raiz.
- **Scripts comuns aos harnesses** (`check-context.sh`, `carregar.sh`, `guard-orcamento.sh`): edite só em `harnesses/_shared/bin/` e rode `scripts/sync-shared.sh`. As cópias em `template/.harness/bin/` existem porque a instalação copia o template para o projeto (um symlink quebraria lá); o `test-all` falha se divergirem. Cada script descobre o harness pelos arquivos de `.harness/` (`handoff.md` no developing, `session.md` no learning).
- **Template é produto:** o que está em `harnesses/*/template/` vai para projetos de outras pessoas. Não ponha ali nada da stack ou dos projetos pessoais do usuário.
- **Hooks dos harnesses:** todo script de hook aceita `--antigravity` (entrada e saída JSON do Antigravity) além do formato do Claude Code. Mudou comportamento, acrescente o caso em `harnesses/*/tests/`; os testes rodam com `HOME` isolado.
- **Guards do developing-harness:** a lógica de ler comandos de shell fica em `template/.harness/bin/lib-shell.sh`. Cada bypass ou falso positivo encontrado vira um caso em `tests/hooks.test.sh` antes da correção.
- **Mods:** leia `plugins/claude-mods/CLAUDE.md` e carregue o skill `plugin-authoring` antes de mexer em qualquer mod.
- **Commits:** Conventional Commits em pt-BR com escopo (`fix(developing-harness): …`), `git add` seletivo e sem trailer `Co-Authored-By`.
