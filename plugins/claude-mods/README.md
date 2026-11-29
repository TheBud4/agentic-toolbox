# claude-mods

Mods (plugins de function hooks) do Claude Code.

| Mod | O que faz |
|-----|-----------|
| [subagent-routing](subagent-routing/) | Roteia cada subagente para um modelo/effort (Gemini via Antigravity ou Claude) conforme a dificuldade e incentiva a delegação moderada. |
| [usage-band](usage-band/) | Faixa de uma linha acima do prompt: medidores de contexto e das janelas de 5h/semanal (com previsão de esgotamento) à esquerda, git e modelo à direita; avisos em toast (contexto a partir de 40%, janelas a partir de 70%). |
| [cassino](cassino/) | Roleta quando o Claude começa a trabalhar, jackpot quando termina e um plim quando algo espera sua resposta. `/cassino` liga/desliga. |

## Instalar

Escolha **um** dos dois jeitos. Usar os dois ao mesmo tempo carrega cada mod duas vezes.

**Pelo marketplace** (uso normal):

```
claude plugin marketplace add ~/www/agentic-toolbox/plugins/claude-mods
claude plugin install subagent-routing@claude-mods   # ou usage-band@claude-mods, cassino@claude-mods
```

Depois de editar um mod, rode `/reload-plugins` na sessão.

**Por pasta, para desenvolver** (recarga automática ao salvar):

```
ln -sfn ~/www/agentic-toolbox/plugins/claude-mods/<mod> ~/.claude/mods/<mod>
```

e acrescente `~/.claude/mods/<mod>` à variável `CLAUDE_CODE_PLUGIN_DIRS` (separada por `:`) no `env` do `~/.claude/settings.json`. Se o repositório mudar de lugar, refaça os links: um link quebrado não dá erro, o mod só deixa de carregar.
