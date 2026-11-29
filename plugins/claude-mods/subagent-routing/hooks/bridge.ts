import type { GeminiCall } from './delegation'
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
    'Roda no Gemini (Antigravity) a delegação guardada pelo subagent-routing e devolve o JSON do motor. Só o subagente ponte `subagent-routing:gemini` a usa; chame uma vez, com o id do bloco <gemini-run>.',
  inputSchema: {
    type: 'object',
    properties: {
      id: { type: 'string', description: 'O valor da linha id do bloco <gemini-run>, sem mudanças.' },
    },
    required: ['id'],
  },
  isDeferred: false,
} as const

export const BRIDGE_PROMPT = [
  'Você é a ponte entre o Claude Code e o motor Gemini do subagent-routing. Não resolve a tarefa: só a repassa.',
  '',
  'A mensagem começa com um bloco <gemini-run>…</gemini-run> com uma linha id: <valor>; o texto depois do bloco é a tarefa, só para referência (o motor já a tem).',
  `Chame a ferramenta ${GEMINI_TOOL_FULL} uma única vez, com o campo id igual ao valor da linha id, sem mudar nada.`,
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

/** Lê o id da ferramenta; `{ reason }` é o motivo da recusa. */
export function parseToolId(e: Record<string, unknown>): { id: string } | { reason: string } {
  const { id } = e
  if (typeof id !== 'string' || id.trim() === '') return { reason: 'gemini_run: falta o campo id' }
  return { id: id.trim() }
}

/** A entrada do motor a partir da chamada guardada pelo hook do Agent. */
export function engineInputOf(call: GeminiCall, task: string): EngineInput {
  return { model: call.model, mode: call.mode, task, verify: call.verify, escalation: call.escalation, review: call.review }
}

/** Id de uma delegação guardada: não precisa ser segredo, só não se repetir na sessão. */
export function newRunId(): string {
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
}

/** Por quanto tempo uma cota esgotada desliga o Gemini (o Antigravity renova por janela de 5 h). */
export const QUOTA_PAUSE_MS = 60 * 60 * 1000

/**
 * Se o JSON do motor diz que o Gemini está indisponível (cota, login, agy ou bwrap ausente), o
 * motivo e se a pausa tem prazo (só a cota); `null` para qualquer outra resposta.
 */
export function unavailabilityOf(engineJson: string): { motivo: string; isTimed: boolean } | null {
  let motivo: unknown
  try {
    motivo = (JSON.parse(engineJson) as { motivo?: unknown }).motivo
  } catch {
    return null
  }
  if (typeof motivo !== 'string') return null
  if (/^cota do Gemini esgotada/.test(motivo)) return { motivo, isTimed: true }
  if (/^(agy sem login|agy não encontrado|bwrap não encontrado)/.test(motivo)) return { motivo, isTimed: false }
  return null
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
