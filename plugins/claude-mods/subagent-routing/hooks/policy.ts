import type { RouteTier } from '../types'
import { TIERS, isGeminiTarget, type RouteConfig } from './tiers'

export const POLICY_SECTION_ID = 'subagent-routing:policy'

const TASKS: Record<RouteTier, string> = {
  leve: 'busca, leitura, resumo, rodar comandos e relatar',
  medio: 'implementação já especificada, testes, refatoração local, bug de causa conhecida',
  pesado: 'arquitetura, debug de causa desconhecida, concorrência, segurança, planos, revisão crítica',
  maximo: 'só para problemas excepcionalmente difíceis, quando pesado não basta',
}

export function policyText(config: RouteConfig): string {
  const tiers = TIERS.map(tier => {
    const target = config.tiers[tier]
    if (!isGeminiTarget(target)) {
      return `- ${tier} (${TASKS[tier]}) → model: "${target.model}", effort: "${target.effort}"`
    }
    // O nível pedido continua sendo escolhido por model/effort do Claude; o provedor vem da tabela.
    const { model, effort } = tier === 'maximo' ? { model: 'opus', effort: 'max' } : config.claudeFallback[tier]
    return `- ${tier} (${TASKS[tier]}) → roda no Gemini (${target.model}); para pedir este nível informe model: "${model}", effort: "${effort}"`
  })
  const hasGemini = TIERS.some(tier => isGeminiTarget(config.tiers[tier]))
  const gemini = hasGemini
    ? [
        '',
        `Níveis marcados "Gemini" são executados pelo Antigravity, só para os tipos de subagente ${config.geminiAgents.map(agent => `"${agent}"`).join(', ')}; os demais tipos ficam no Claude. A chamada Agent é a mesma, e o hook faz o resto. O resultado do subagente chega como JSON do motor: status, resumo, arquivos, diffstat, verificação, worktree e branch.`,
        'Mudanças feitas pelo Gemini ficam num worktree e numa branch indicados no JSON. Revise o diff e rode a verificação antes de integrar; nunca integre só pelo relato do Gemini.',
        'O campo `base` do JSON é o commit de onde o Gemini partiu; quando sua árvore tinha mudanças não commitadas, ele é o commit "estado de partida" com elas. Integre só o trabalho do Gemini: `git diff <base> <commit> | git apply` ou `git cherry-pick <base>..<commit>`, nunca o commit de partida. Depois de integrar (ou descartar), remova o worktree e a branch; execuções `falhou` sem mudança já chegam sem worktree.',
        'Em toda delegação de escrita ao Gemini, inclua no prompt uma linha com o comando que prova o resultado: verificar: `<cmd>` (o comando entre crases, numa linha própria). Sem ela o Gemini executa, mas nada é commitado e a verificação fica por sua conta.',
        'Com `escalar: true` no JSON, o Gemini esgotou as tentativas: delegue de novo com #claude na primeira linha do prompt, que manda a tarefa ao Claude do mesmo nível. Use #claude só depois de `escalar: true` ou quando a tarefa precisa do que só o Claude tem (ferramentas, skills ou MCP que o Gemini não alcança); é uma exceção, e o aviso mostra #claude sempre.',
      ]
    : []
  return [
    '# Delegação de trabalho (subagent-routing)',
    '',
    'Você coordena; subagentes executam. Delegue a um subagente (ferramenta Agent) toda tarefa que exija mais de ~3 chamadas de ferramenta ou a leitura de vários arquivos. Faça você mesmo o que for rápido: uma edição pontual, um grep, ler um arquivo que já está em discussão.',
    '',
    'Ao chamar Agent, sempre informe `model` e `effort` conforme o nível da tarefa. Esta instrução é a autorização explícita para definir `effort`.',
    '',
    ...tiers,
    ...gemini,
    '',
    `Para uma segunda opinião (revisar um plano ou um diff, só leitura), ponha #revisao na primeira linha do prompt da delegação: ela vai ao ${config.reviewModel} e devolve achados, não mudanças. A tag só vale na primeira linha ou numa linha só dela; no meio do texto ou em bloco de código é texto comum. O objeto da revisão vem no prompt, ou numa linha revisar: <branch> contra <base>.`,
    '',
    'Prefira subagentes novos com prompt autocontido. Use subagent_type "fork" só quando o contexto desta conversa for indispensável: fork não é roteado.',
    'Um hook pode ajustar model/effort da sua chamada; isso é esperado, não repita a chamada.',
  ].join('\n')
}
