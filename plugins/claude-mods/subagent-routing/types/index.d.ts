export type RouteTier = 'leve' | 'medio' | 'pesado' | 'maximo'
export type RouteModel = 'haiku' | 'sonnet' | 'opus' | 'fable'
export type RouteEffort = 'low' | 'medium' | 'high' | 'xhigh' | 'max'
export type GeminiModel =
  | 'gemini-4-hydrogen-low' | 'gemini-4-hydrogen-medium' | 'gemini-4-hydrogen-high' | 'gemini-4-hydrogen-xhigh'
  | 'gemini-4-neon-low' | 'gemini-4-neon-medium' | 'gemini-4-neon-high' | 'gemini-4-neon-xhigh'
  | 'gemini-4-carbon-low' | 'gemini-4-carbon-medium' | 'gemini-4-carbon-high'
/** Sem `provider` é Claude: configs salvas antes do Gemini continuam válidas. */
export type ClaudeTarget = { provider?: 'claude'; model: RouteModel; effort: RouteEffort }
export type GeminiTarget = { provider: 'gemini'; model: GeminiModel }
export type RouteTarget = ClaudeTarget | GeminiTarget
export type RouteMode = null | 'eco' | 'boost' | { force: RouteTier }
export type RouteSource = 'tag' | 'force' | 'principal' | 'classificador' | 'reserva'
export type RouteStats = {
  porNivel: Record<RouteTier, number>
  porFonte: Record<RouteSource | 'limite', number>
  fork: number
  foraDaTabela: number
}
export type LastRoute = {
  model: string
  effort: string
  tier: RouteTier | null
  reason: string
  description: string
}

/**
 * Gemini desligado nesta sessão: as delegações que iriam a ele vão ao Claude do nível.
 * `until` em ms desde a época (cota), ou `null` até o fim da sessão; `source` diz quem ligou
 * (`inicio`: o `session.start`, que religa o Gemini num reload se o problema sumiu; `motor`: o JSON do motor).
 */
export type GeminiDisabled = {
  until: number | null
  motivo: string
  source: 'inicio' | 'motor'
  isWarned: boolean
}

declare module 'claude-code' {
  interface PluginState {
    'subagent-routing': {
      mode: RouteMode
      turnTag: RouteTier | null
      turnReview: boolean
      lastRoute: LastRoute | null
      sessionStats: RouteStats
      geminiDisabled: GeminiDisabled | null
    }
  }
}
