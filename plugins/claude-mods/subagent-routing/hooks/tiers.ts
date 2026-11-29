import type {
  ClaudeTarget,
  GeminiModel,
  GeminiTarget,
  RouteEffort,
  RouteMode,
  RouteModel,
  RouteSource,
  RouteTarget,
  RouteTier,
} from '../types'

export type ClassTier = Exclude<RouteTier, 'maximo'>

export type RouteConfig = {
  tiers: Record<RouteTier, RouteTarget>
  /** Alvo Claude de cada nível quando a tarefa é forçada ao Claude (`#claude`). */
  claudeFallback: Record<ClassTier, ClaudeTarget>
  /** Tipos de subagente que podem ir ao Gemini (`subagent_type` ausente é general-purpose). */
  geminiAgents: string[]
  /** Modelos Gemini tentados, em ordem, depois do modelo do nível. */
  escalation: GeminiModel[]
  reviewModel: GeminiModel
  timeouts: { perRunMs: number; chainMs: number }
  heavyKeywords: string[]
  /** Contam em qualquer posição do texto. */
  writeVerbs: string[]
  /** Genéricos ("add", "update"): só contam em posição de comando (início de linha, depois de pontuação ou de item de lista). */
  genericVerbs: string[]
  readOnlyAgents: string[]
  classifier: { enabled: boolean; timeoutMs: number; fallback: ClassTier }
}

export const TIERS: readonly RouteTier[] = ['leve', 'medio', 'pesado', 'maximo']
export const MODELS: readonly RouteModel[] = ['haiku', 'sonnet', 'opus', 'fable']
export const EFFORTS: readonly RouteEffort[] = ['low', 'medium', 'high', 'xhigh', 'max']

export const GEMINI_MODELS: readonly GeminiModel[] = [
  'gemini-4-hydrogen-low', 'gemini-4-hydrogen-medium', 'gemini-4-hydrogen-high', 'gemini-4-hydrogen-xhigh',
  'gemini-4-neon-low', 'gemini-4-neon-medium', 'gemini-4-neon-high', 'gemini-4-neon-xhigh',
  'gemini-4-carbon-low', 'gemini-4-carbon-medium', 'gemini-4-carbon-high',
]

export const DEFAULT_CONFIG: RouteConfig = {
  tiers: {
    leve: { provider: 'gemini', model: 'gemini-4-hydrogen-medium' },
    medio: { provider: 'gemini', model: 'gemini-4-hydrogen-high' },
    pesado: { provider: 'gemini', model: 'gemini-4-neon-high' },
    maximo: { model: 'opus', effort: 'max' },
  },
  claudeFallback: {
    leve: { model: 'haiku', effort: 'high' },
    medio: { model: 'sonnet', effort: 'high' },
    pesado: { model: 'opus', effort: 'high' },
  },
  geminiAgents: ['general-purpose', 'Explore', 'Plan'],
  escalation: ['gemini-4-neon-high'],
  reviewModel: 'gemini-4-neon-xhigh',
  timeouts: { perRunMs: 1200000, chainMs: 3600000 },
  heavyKeywords: [
    'debug', 'debugar', 'depurar', 'arquitetura', 'architecture', 'race',
    'race condition', 'condição de corrida', 'concorrência', 'concurrency',
    'segurança', 'security', 'vulnerabilidade', 'vulnerability', 'deadlock',
    'migração', 'migration', 'causa raiz', 'root cause',
  ],
  writeVerbs: [
    'implementar', 'implemente', 'implementa', 'editar', 'edite', 'edita',
    'corrigir', 'corrija', 'corrige', 'refatorar', 'refatore', 'refatora',
    'alterar', 'altere', 'altera', 'remover', 'remova', 'renomear', 'renomeie',
    'implement', 'edit', 'refactor', 'modify', 'delete', 'rename',
  ],
  genericVerbs: [
    'criar', 'crie', 'cria', 'escrever', 'escreva', 'escreve', 'adicionar',
    'adicione', 'adiciona', 'fix', 'write', 'create', 'update', 'add', 'remove',
  ],
  readOnlyAgents: [
    'Explore', 'Plan', 'auditor', 'claude-code-guide',
    'feature-dev:code-explorer', 'feature-dev:code-reviewer',
    'feature-dev:code-architect', 'hookify:conversation-analyzer',
  ],
  classifier: { enabled: true, timeoutMs: 4000, fallback: 'medio' },
}

/** O maior atraso que um timer aceita; `$.model.complete` recusa `timeoutMs` acima disso. */
const MAX_TIMER_MS = 2147483647

export function normalize(text: string): string {
  return text.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
}

function escapeRegExp(text: string): string {
  return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

/** `term` aparece em `text` como palavra (ou expressão) inteira, sem acento nem caixa; `_` une palavras (update_user). */
export function containsTerm(text: string, term: string): boolean {
  const wanted = normalize(term).trim()
  if (wanted === '') return false
  return new RegExp(`(^|[^a-z0-9_])${escapeRegExp(wanted)}([^a-z0-9_]|$)`).test(normalize(text))
}

/** `term` aparece em posição de comando: início do texto ou de linha, depois de . ; : ! ? ou de um item de lista (-, *, 1., 2)). */
export function startsClause(text: string, term: string): boolean {
  const wanted = normalize(term).trim()
  if (wanted === '') return false
  return new RegExp(`(^|[\\n.;:!?])[ \\t]*(?:(?:[-*•]|\\d+[.)])[ \\t]+)?${escapeRegExp(wanted)}([^a-z0-9_]|$)`).test(
    normalize(text),
  )
}

export function parseTier(word: string): RouteTier | null {
  const w = normalize(word).trim()
  if (w === 'max') return 'maximo'
  return (TIERS as readonly string[]).includes(w) ? (w as RouteTier) : null
}

/** Por que um modelo nunca é alvo (null: pode ser). Vale para qualquer id, mesmo desconhecido. */
export function excludedReason(model: string): string | null {
  const id = normalize(model).trim()
  if (id.includes('flash')) return 'família em descontinuação'
  if (id.startsWith('gemini-4-argon') || id.startsWith('gpt-oss')) return 'sai do Antigravity em 30/11/2026'
  return null
}

export function isGeminiModel(value: unknown): value is GeminiModel {
  return typeof value === 'string' && (GEMINI_MODELS as readonly string[]).includes(value)
}

export function isGeminiTarget(target: RouteTarget): target is GeminiTarget {
  return target.provider === 'gemini'
}

/** `haiku/high` (Claude) ou `gemini-4-neon-high` (Gemini). */
export function targetLabel(target: RouteTarget): string {
  return isGeminiTarget(target) ? target.model : `${target.model}/${target.effort}`
}

export function parseTarget(spec: string): RouteTarget | null {
  const id = normalize(spec).trim()
  if (isGeminiModel(id)) return { provider: 'gemini', model: id }
  const [model, effort, ...rest] = id.split('/')
  if (model === undefined || effort === undefined || rest.length > 0) return null
  if (!(MODELS as readonly string[]).includes(model)) return null
  if (!(EFFORTS as readonly string[]).includes(effort)) return null
  return { model: model as RouteModel, effort: effort as RouteEffort }
}

export function cloneConfig(config: RouteConfig): RouteConfig {
  return JSON.parse(JSON.stringify(config)) as RouteConfig
}

function isClaudeTarget(value: unknown): value is ClaudeTarget {
  if (typeof value !== 'object' || value === null) return false
  const { provider, model, effort } = value as Record<string, unknown>
  return (
    (provider === undefined || provider === 'claude') &&
    typeof model === 'string' && (MODELS as readonly string[]).includes(model) &&
    typeof effort === 'string' && (EFFORTS as readonly string[]).includes(effort)
  )
}

function isGeminiTargetValue(value: unknown): value is GeminiTarget {
  if (typeof value !== 'object' || value === null) return false
  const { provider, model } = value as Record<string, unknown>
  return provider === 'gemini' && isGeminiModel(model) && excludedReason(model) === null
}

/** Alvo válido (Claude, com ou sem `provider`, ou Gemini permitido), normalizado; senão null. */
function readTarget(value: unknown): RouteTarget | null {
  if (isClaudeTarget(value)) return { model: value.model, effort: value.effort }
  if (isGeminiTargetValue(value)) return { provider: 'gemini', model: value.model }
  return null
}

function isAllowedGemini(value: unknown): value is GeminiModel {
  return isGeminiModel(value) && excludedReason(value) === null
}

function isDuration(value: unknown): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value > 0 && value <= MAX_TIMER_MS
}

function isStringList(value: unknown): value is string[] {
  return Array.isArray(value) && value.every(item => typeof item === 'string')
}

/** Mescla a config salva sobre o padrão. Ausente: padrão em silêncio. Inválido: padrão e `isRepaired`. */
export function mergeConfig(raw: unknown): { config: RouteConfig; isRepaired: boolean } {
  const config = cloneConfig(DEFAULT_CONFIG)
  if (raw === undefined || raw === null) return { config, isRepaired: false }
  if (typeof raw !== 'object' || Array.isArray(raw)) return { config, isRepaired: true }

  const saved = raw as Record<string, unknown>
  let isRepaired = false

  if (typeof saved.tiers === 'object' && saved.tiers !== null) {
    const tiers = saved.tiers as Record<string, unknown>
    for (const tier of TIERS) {
      const value = tiers[tier]
      if (value === undefined) continue
      const target = readTarget(value)
      if (target !== null) config.tiers[tier] = target
      else isRepaired = true
    }
  } else if (saved.tiers !== undefined) {
    isRepaired = true
  }

  if (typeof saved.claudeFallback === 'object' && saved.claudeFallback !== null) {
    const fallback = saved.claudeFallback as Record<string, unknown>
    for (const tier of ['leve', 'medio', 'pesado'] as const) {
      const value = fallback[tier]
      if (value === undefined) continue
      if (isClaudeTarget(value)) config.claudeFallback[tier] = { model: value.model, effort: value.effort }
      else isRepaired = true
    }
  } else if (saved.claudeFallback !== undefined) {
    isRepaired = true
  }

  if (saved.geminiAgents !== undefined) {
    if (isStringList(saved.geminiAgents)) config.geminiAgents = [...saved.geminiAgents]
    else isRepaired = true
  }

  if (saved.escalation !== undefined) {
    if (Array.isArray(saved.escalation) && saved.escalation.every(isAllowedGemini)) {
      config.escalation = [...(saved.escalation as GeminiModel[])]
    } else {
      isRepaired = true
    }
  }

  if (saved.reviewModel !== undefined) {
    if (isAllowedGemini(saved.reviewModel)) config.reviewModel = saved.reviewModel
    else isRepaired = true
  }

  if (typeof saved.timeouts === 'object' && saved.timeouts !== null) {
    const { perRunMs, chainMs } = saved.timeouts as Record<string, unknown>
    if (isDuration(perRunMs)) config.timeouts.perRunMs = perRunMs
    else if (perRunMs !== undefined) isRepaired = true
    if (isDuration(chainMs)) config.timeouts.chainMs = chainMs
    else if (chainMs !== undefined) isRepaired = true
  } else if (saved.timeouts !== undefined) {
    isRepaired = true
  }

  for (const key of ['heavyKeywords', 'writeVerbs', 'genericVerbs', 'readOnlyAgents'] as const) {
    const value = saved[key]
    if (value === undefined) continue
    if (isStringList(value)) config[key] = [...value]
    else isRepaired = true
  }

  if (typeof saved.classifier === 'object' && saved.classifier !== null) {
    const { enabled, timeoutMs, fallback } = saved.classifier as Record<string, unknown>
    if (typeof enabled === 'boolean') config.classifier.enabled = enabled
    else if (enabled !== undefined) isRepaired = true
    if (typeof timeoutMs === 'number' && Number.isInteger(timeoutMs) && timeoutMs > 0 && timeoutMs <= MAX_TIMER_MS) {
      config.classifier.timeoutMs = timeoutMs
    }
    else if (timeoutMs !== undefined) isRepaired = true
    if (fallback === 'leve' || fallback === 'medio' || fallback === 'pesado') config.classifier.fallback = fallback
    else if (fallback !== undefined) isRepaired = true
  } else if (saved.classifier !== undefined) {
    isRepaired = true
  }

  return { config, isRepaired }
}

export type DecideInput = {
  subagentType: string | undefined
  description: string
  prompt: string
  model: string | undefined
  effort: string | undefined
  turnTag: RouteTier | null
  mode: RouteMode
}

export type RouteDecision =
  | { kind: 'fork' }
  | { kind: 'fora'; model: string }
  | {
      kind: 'route'
      tier: RouteTier
      target: RouteTarget
      source: RouteSource
      reasons: string[]
      isLimited: boolean
    }

const RANK: Record<RouteTier, number> = { leve: 0, medio: 1, pesado: 2, maximo: 3 }
const HIGHEST_FIRST: readonly RouteTier[] = ['maximo', 'pesado', 'medio', 'leve']

export function isForced(mode: RouteMode): mode is { force: RouteTier } {
  return typeof mode === 'object' && mode !== null
}

/** Nível que o modelo principal pediu: alvo exato configurado, depois família do modelo; só effort max/xhigh, sem model, é maximo. */
export function tierFromChoice(
  model: string | undefined,
  effort: string | undefined,
  config: RouteConfig,
): RouteTier | 'fora' | null {
  const e = effort === undefined ? undefined : normalize(effort).trim()
  if (model === undefined || model.trim() === '') return e === 'max' || e === 'xhigh' ? 'maximo' : null
  const m = normalize(model).trim()

  const exact = HIGHEST_FIRST.find(tier => {
    const target = config.tiers[tier]
    return !isGeminiTarget(target) && target.model === m && target.effort === e
  })
  if (exact !== undefined) return exact
  if (m.includes('haiku')) return 'leve'
  if (m.includes('sonnet')) return 'medio'
  if (m.includes('opus')) return e === 'max' || e === 'xhigh' ? 'maximo' : 'pesado'
  return HIGHEST_FIRST.find(tier => config.tiers[tier].model === m) ?? 'fora'
}

export function shiftTier(tier: RouteTier, mode: 'eco' | 'boost'): RouteTier {
  if (mode === 'eco') {
    if (tier === 'maximo') return 'pesado'
    if (tier === 'pesado') return 'medio'
    return 'leve'
  }
  if (tier === 'leve') return 'medio'
  if (tier === 'medio') return 'pesado'
  return tier
}

export function isReadOnlyAgent(subagentType: string | undefined, config: RouteConfig): boolean {
  const type = normalize(subagentType ?? 'general-purpose')
  return config.readOnlyAgents.some(agent => normalize(agent) === type)
}

export function editsFiles(subagentType: string | undefined, text: string, config: RouteConfig): boolean {
  if (isReadOnlyAgent(subagentType, config)) return false
  return (
    config.writeVerbs.some(verb => containsTerm(text, verb)) ||
    config.genericVerbs.some(verb => startsClause(text, verb))
  )
}

export function findHeavyKeyword(text: string, config: RouteConfig): string | null {
  return config.heavyKeywords.find(word => containsTerm(text, word)) ?? null
}

export function needsClassifier(input: DecideInput, config: RouteConfig): boolean {
  return (
    config.classifier.enabled &&
    input.subagentType !== 'fork' &&
    input.turnTag === null &&
    !isForced(input.mode) &&
    tierFromChoice(input.model, input.effort, config) === null &&
    // Palavra pesada em agente que não é somente leitura já garante pesado, o máximo que o
    // classificador devolve (eco/boost não mudam isso): perguntar ao Haiku só atrasaria.
    !(
      !isReadOnlyAgent(input.subagentType, config) &&
      findHeavyKeyword(`${input.description}\n${input.prompt}`, config) !== null
    )
  )
}

export function decide(input: DecideInput, classified: ClassTier | null, config: RouteConfig): RouteDecision {
  if (input.subagentType === 'fork') return { kind: 'fork' }

  const route = (tier: RouteTier, source: RouteSource, reasons: string[], isLimited = false): RouteDecision => ({
    kind: 'route', tier, target: { ...config.tiers[tier] }, source, reasons, isLimited,
  })

  if (input.turnTag !== null) return route(input.turnTag, 'tag', [`tag #${input.turnTag}`])
  if (isForced(input.mode)) return route(input.mode.force, 'force', [`force ${input.mode.force}`])

  const choice = tierFromChoice(input.model, input.effort, config)
  if (choice === 'fora') return { kind: 'fora', model: input.model ?? '' }

  let tier: RouteTier
  let source: RouteSource
  const reasons: string[] = []
  if (choice !== null) {
    tier = choice
    source = 'principal'
    reasons.push('principal')
  } else if (classified !== null) {
    tier = classified
    source = 'classificador'
    reasons.push('classificador')
  } else {
    tier = config.classifier.fallback
    source = 'reserva'
    reasons.push(config.classifier.enabled ? 'classificador falhou' : 'classificador desligado')
  }

  if (input.mode === 'eco' || input.mode === 'boost') {
    const shifted = shiftTier(tier, input.mode)
    if (shifted !== tier) {
      tier = shifted
      reasons.push(input.mode)
    }
  }

  const text = `${input.description}\n${input.prompt}`
  let isLimited = false
  if (RANK[tier] < RANK.medio && editsFiles(input.subagentType, text, config)) {
    tier = 'medio'
    reasons.push('limite: edita arquivos')
    isLimited = true
  }
  // Agente somente leitura só lê: palavra pesada no texto sobe a medio, não a Opus.
  const keywordFloor: RouteTier = isReadOnlyAgent(input.subagentType, config) ? 'medio' : 'pesado'
  const keyword = RANK[tier] < RANK[keywordFloor] ? findHeavyKeyword(text, config) : null
  if (keyword !== null) {
    tier = keywordFloor
    reasons.push(`limite: "${keyword}"`)
    isLimited = true
  }

  return route(tier, source, reasons, isLimited)
}
