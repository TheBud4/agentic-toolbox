import type { RouteConfig } from './tiers'

export const GEMINI_TOOL_NAME = 'gemini_run'
export const GEMINI_TOOL_FULL = 'mcp__subagent-routing__gemini_run'
export const BRIDGE_AGENT_NAME = 'gemini'
/** Tipo do subagente ponte; chamadas com este prefixo (ou qualquer `subagent-routing:`) não são re-roteadas. */
export const BRIDGE_AGENT_TYPE = `subagent-routing:${BRIDGE_AGENT_NAME}`
export const OWN_AGENT_PREFIX = 'subagent-routing:'

export const GEMINI_TOOL_SPEC = {
  name: GEMINI_TOOL_NAME,
  description:
    'Roda uma tarefa no Gemini (Antigravity) pelo motor do subagent-routing e devolve o JSON dele. Só o subagente ponte `subagent-routing:gemini` a usa; chame uma vez, com os campos do bloco <gemini-run>.',
  inputSchema: {
    type: 'object',
    properties: {
      modelo: { type: 'string', description: 'Id do modelo Gemini (campo modelo do bloco).' },
      modo: { type: 'string', enum: ['escrita', 'leitura'], description: 'Campo modo do bloco.' },
      tarefa: { type: 'string', description: 'O texto abaixo do bloco, sem mudanças.' },
      verificar: { type: 'string', description: 'Campo verificar do bloco; omita se não houver.' },
      escalar: { type: 'array', items: { type: 'string' }, description: 'Campo escalar do bloco, separado por vírgulas; omita se não houver.' },
      revisao: { type: 'boolean', description: 'true quando o campo revisao do bloco é "sim".' },
    },
    required: ['modelo', 'modo', 'tarefa'],
  },
  isDeferred: false,
} as const

export const BRIDGE_PROMPT = [
  'Você é a ponte entre o Claude Code e o motor Gemini do subagent-routing. Não resolve a tarefa: só a repassa.',
  '',
  'A mensagem começa com um bloco <gemini-run>…</gemini-run>, uma chave por linha (modelo, modo, verificar, escalar, revisao, tipo), e depois dele vem o texto da tarefa.',
  `Chame a ferramenta ${GEMINI_TOOL_FULL} uma única vez, mapeando o bloco para os campos:`,
  '- modelo, modo e verificar: o valor da linha, sem mudar nada (verificar só existe se a linha existir; é um comando de shell, copie-o inteiro, com aspas, pipes e --).',
  '- escalar: um array com os ids da linha, separados nas vírgulas; omita o campo se a linha não existir.',
  '- revisao: true quando a linha diz "sim"; false quando diz "nao".',
  '- tarefa: todo o texto abaixo do bloco, exatamente como veio.',
  '',
  'Depois responda com uma linha de resumo (status e, se houver, a branch) e, em seguida, o JSON recebido da ferramenta, inteiro e sem mudanças. Não chame outra ferramenta, não refaça a chamada, não comente além disso.',
].join('\n')

export type EngineInput = {
  model: string
  mode: 'escrita' | 'leitura'
  task: string
  verify: string | null
  escalation: string[]
  review: boolean
}

/** Resposta de erro que o Claude lê como um escalonamento do motor, nunca um erro solto. */
export function failureJson(reason: string): string {
  return JSON.stringify({ status: 'falhou', motivo: reason, escalar: true })
}

/** Lê os campos da ferramenta; string é o motivo da recusa. */
export function parseToolInput(e: Record<string, unknown>): EngineInput | string {
  const { modelo, modo, tarefa, verificar, escalar, revisao } = e
  if (typeof modelo !== 'string' || modelo.trim() === '') return 'gemini_run: falta o campo modelo'
  if (modo !== 'escrita' && modo !== 'leitura') return 'gemini_run: modo deve ser "escrita" ou "leitura"'
  if (typeof tarefa !== 'string' || tarefa.trim() === '') return 'gemini_run: falta o campo tarefa'
  const escalation = Array.isArray(escalar) ? escalar.filter((id): id is string => typeof id === 'string' && id !== '') : []
  return {
    model: modelo.trim(),
    mode: modo,
    task: tarefa,
    verify: typeof verificar === 'string' && verificar.trim() !== '' ? verificar : null,
    escalation,
    review: revisao === true || revisao === 'sim',
  }
}

/** Argv do motor. Cada valor é um elemento próprio (sem shell): o `verificar` chega intacto. */
export function engineArgv(root: string, input: EngineInput, config: RouteConfig): string[] {
  return [
    `${root}/bin/gemini-run`,
    '--modelo', input.model,
    '--modo', input.mode,
    ...(input.verify === null ? [] : ['--verificar', input.verify]),
    ...(input.escalation.length === 0 ? [] : ['--escalar', input.escalation.join(',')]),
    ...(input.review ? ['--revisao'] : []),
    '--timeout-execucao', String(Math.ceil(config.timeouts.perRunMs / 1000)),
    '--timeout-total', String(Math.ceil(config.timeouts.chainMs / 1000)),
  ]
}

/** Só um objeto JSON vale como resposta do motor. */
export function isJsonObject(text: string): boolean {
  try {
    const value: unknown = JSON.parse(text)
    return typeof value === 'object' && value !== null && !Array.isArray(value)
  } catch {
    return false
  }
}

export function clipText(text: string, max = 300): string {
  const trimmed = text.trim()
  return trimmed.length > max ? `${trimmed.slice(0, max - 1)}…` : trimmed
}
