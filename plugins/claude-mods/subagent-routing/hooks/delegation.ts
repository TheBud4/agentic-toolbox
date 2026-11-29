import type { GeminiModel } from '../types'
import { editsFiles, isGeminiTarget, normalize, type DecideInput, type RouteConfig, type RouteDecision } from './tiers'

export type Delegation = { prompt: string; forceClaude: boolean; review: boolean; verify: string | null }

export type GeminiCall = {
  model: GeminiModel
  mode: 'escrita' | 'leitura'
  verify: string | null
  escalation: GeminiModel[]
  review: boolean
  originalType: string
}

const WORDS = 'claude|revisao|revisão'
// Mesmo desenho de tags.ts: tag colada em pontuação leva junto os espaços de antes, as outras os de depois.
const TAG = new RegExp(`[ \\t]+#(${WORDS})(?=[.,;:!?])|(?<=^|\\s)#(${WORDS})(?=[\\s.,;:!?]|$)[ \\t]*`, 'gi')
// Só vale a linha inteira `verificar: `<cmd>``; "verificar: se o usuário existe" é prosa.
const VERIFY = /^[ \t]*verificar:[ \t]*`([^`\n]+)`[ \t]*$/i

/** Lê e remove do prompt de uma delegação `#claude`, `#revisao` e a linha de verificação. */
export function parseDelegation(prompt: string): Delegation {
  // A linha de verificação sai primeiro: um `#revisao` dentro do comando não pode virar tag.
  let verify: string | null = null
  const lines = prompt.split('\n')
  const index = lines.findIndex(line => VERIFY.test(line))
  if (index !== -1) {
    verify = (VERIFY.exec(lines[index] ?? '')?.[1] ?? '').trim() || null
    if (verify !== null) lines.splice(index, 1)
  }
  const rest = verify === null ? prompt : lines.join('\n')

  let forceClaude = false
  let review = false
  const untagged = rest.replace(TAG, (_match: string, beforePunct: string | undefined, word: string | undefined) => {
    if (normalize(beforePunct ?? word ?? '') === 'claude') forceClaude = true
    else review = true
    return ''
  })

  const found = forceClaude || review || verify !== null
  const cleaned = found ? untagged.trimEnd() : prompt
  // Prompt que ficaria vazio é mantido, como nas tags de nível.
  return { prompt: cleaned === '' ? prompt : cleaned, forceClaude, review, verify }
}

/** Como o Gemini executaria esta delegação; null: segue no Claude. */
export function geminiCall(
  input: DecideInput,
  decision: RouteDecision,
  parsed: Delegation,
  config: RouteConfig,
  turnReview: boolean,
): GeminiCall | null {
  if (decision.kind !== 'route' || parsed.forceClaude) return null
  const originalType = input.subagentType ?? 'general-purpose'
  if (!config.geminiAgents.some(agent => normalize(agent) === normalize(originalType))) return null

  if (parsed.review || turnReview) {
    return { model: config.reviewModel, mode: 'leitura', verify: null, escalation: [], review: true, originalType }
  }

  const { target } = decision
  if (!isGeminiTarget(target)) return null
  const isWriting = editsFiles(input.subagentType, `${input.description}\n${parsed.prompt}`, config)
  return {
    model: target.model,
    mode: isWriting ? 'escrita' : 'leitura',
    verify: isWriting ? parsed.verify : null,
    escalation: isWriting ? config.escalation.filter(model => model !== target.model) : [],
    review: false,
    originalType,
  }
}

/** Cabeçalho que a ponte repassa ao motor, uma chave por linha. */
export function bridgeHeader(call: GeminiCall): string {
  return [
    '<gemini-run>',
    `modelo: ${call.model}`,
    `modo: ${call.mode}`,
    ...(call.verify === null ? [] : [`verificar: ${call.verify}`]),
    ...(call.escalation.length === 0 ? [] : [`escalar: ${call.escalation.join(',')}`]),
    `revisao: ${call.review ? 'sim' : 'nao'}`,
    `tipo: ${call.originalType}`,
    '</gemini-run>',
  ].join('\n')
}
