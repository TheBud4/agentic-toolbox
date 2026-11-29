import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { ClaudeTarget } from '../types'

import { CLASSIFIER_SYSTEM, buildClassifierPrompt, parseClassification, type TaskText } from './classify'
import { runRouteCommand } from './command'
import { POLICY_SECTION_ID, policyText } from './policy'
import { addToStats, coerceStats, emptyStats, lastRouteOf, statusText, toastText } from './stats'
import { extractTag } from './tags'
import {
  decide,
  isGeminiTarget,
  mergeConfig,
  needsClassifier,
  type ClassTier,
  type DecideInput,
  type RouteConfig,
  type RouteDecision,
} from './tiers'

const modeAtom = atom({ plugin: 'subagent-routing', key: 'mode' } as const, null)
const turnTagAtom = atom({ plugin: 'subagent-routing', key: 'turnTag' } as const, null)
const lastRouteAtom = atom({ plugin: 'subagent-routing', key: 'lastRoute' } as const, null)
const sessionStatsAtom = atom({ plugin: 'subagent-routing', key: 'sessionStats' } as const, emptyStats())

const PERSON_ORIGINS = new Set(['composer', 'bridge', 'sdk'])

let hasWarnedConfig = false
let totalQueue: Promise<void> = Promise.resolve()

async function loadConfig($: EngineInterface): Promise<RouteConfig> {
  const { config, isRepaired } = mergeConfig(await $.store.get('config'))
  if (isRepaired && !hasWarnedConfig) {
    hasWarnedConfig = true
    $.ui.toast('subagent-routing: configuração com campos inválidos; usando o padrão neles (/route defaults restaura tudo)')
  }
  return config
}

/**
 * Pergunta ao Haiku o nível da tarefa. Qualquer falha devolve `null`.
 * Fica aqui, e não em classify.ts, porque o motor não segue `$` através de um import.
 */
async function classify($: EngineInterface, input: TaskText, config: RouteConfig): Promise<ClassTier | null> {
  try {
    const reply = await $.model.complete({
      model: 'haiku',
      system: CLASSIFIER_SYSTEM,
      prompt: buildClassifierPrompt(input),
      effort: 'low',
      maxTokens: 256,
      timeoutMs: config.classifier.timeoutMs,
    })
    return reply.isAnswered ? parseClassification(reply.text) : null
  } catch {
    return null
  }
}

/**
 * Provisório até o motor Gemini ser ligado aqui: alvo Gemini cai no Claude do mesmo nível
 * (`claudeFallback`), para a decisão e o aviso continuarem coerentes com o que é executado.
 */
function claudeOnly(decision: RouteDecision, config: RouteConfig): { decision: RouteDecision; target: ClaudeTarget | null } {
  if (decision.kind !== 'route') return { decision, target: null }
  const { target } = decision
  if (!isGeminiTarget(target)) return { decision, target }
  const claude: ClaudeTarget = decision.tier === 'maximo' ? { model: 'opus', effort: 'max' } : config.claudeFallback[decision.tier]
  return { decision: { ...decision, target: claude }, target: claude }
}

/** Delegações em paralelo: serializa o read-modify-write das estatísticas acumuladas. */
function bumpTotal($: EngineInterface, decision: RouteDecision): Promise<void> {
  totalQueue = totalQueue
    .then(async () => {
      await $.store.set('stats', addToStats(coerceStats(await $.store.get('stats')), decision))
    })
    .catch(() => undefined)
  return totalQueue
}

async function report($: EngineInterface, decision: RouteDecision, description: string, askedEffort: string | undefined) {
  // Os textos primeiro: se montá-los falhar, nada foi contado.
  const toast = toastText(decision, description)
  const last = lastRouteOf(decision, description, askedEffort)
  await update($, lastRouteAtom, () => last)
  await update($, sessionStatsAtom, stats => addToStats(stats, decision))
  await bumpTotal($, decision)
  $.ui.toast(toast)
  $.ui.status(statusText(await read($, modeAtom), last))
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'route',
      description: 'Roteamento de subagentes: níveis, modos e estatísticas',
      argumentHint: '[show|set|keywords|verbs|generic|readonly|gemini|escalar|classifier|force|eco|boost|reset|stats|defaults]',
      immediate: true,
    })
    return next(e)
  })

  on('prompt.compose', async ($, e, next) => {
    const composed = await next(e)
    if (!e.tools.includes('Agent')) return composed
    const config = await loadConfig($)
    return {
      ...composed,
      sections: [...composed.sections, { id: POLICY_SECTION_ID, text: policyText(config), scope: 'session' as const }],
    }
  })

  on('prompt.submit', async ($, e, next) => {
    if (!PERSON_ORIGINS.has(e.origin.kind) || e.text.trimStart().startsWith('/')) return next(e)
    const { text, tag, count } = extractTag(e.text)
    if (count === 0) return next(e)
    // A tag vale até o fim do turno principal (ver turn.complete); digitada no meio
    // de um turno, entra nele. Prompt sem tag não mexe na tag do turno em curso.
    await update($, turnTagAtom, () => tag)
    if (count > 1) $.ui.toast(`subagent-routing: várias tags; vale #${tag}`)
    return next({ ...e, text })
  }).catch(($, e, next) => next(e))

  on('turn.complete', async ($, e, next) => {
    if (e.agentId === undefined) await update($, turnTagAtom, () => null)
    return next(e)
  })

  on('tool.call', { tool: 'Agent' }, async ($, e, next) => {
    const config = await loadConfig($)
    const input: DecideInput = {
      subagentType: e.subagent_type,
      description: e.description,
      prompt: e.prompt,
      model: e.model,
      effort: e.effort,
      turnTag: await read($, turnTagAtom),
      mode: await read($, modeAtom),
    }
    const classified = needsClassifier(input, config) ? await classify($, input, config) : null
    const { decision, target } = claudeOnly(decide(input, classified, config), config)
    try {
      await report($, decision, e.description, e.effort)
    } catch {
      // o aviso e as estatísticas são cortesia; a rota decidida vale de qualquer jeito
    }
    return next(target === null ? e : { ...e, model: target.model, effort: target.effort })
  }).catch(($, e, next) => {
    if (!next.called) {
      try {
        $.ui.toast('subagent-routing: erro, seguiu sem roteamento')
      } catch {
        // o toast é cortesia; a delegação segue de qualquer jeito
      }
    }
    return next(e)
  })

  on('command.run', { command: 'route' }, async ($, e) => {
    const outcome = runRouteCommand(e.args, {
      config: await loadConfig($),
      mode: await read($, modeAtom),
      session: await read($, sessionStatsAtom),
      total: coerceStats(await $.store.get('stats')),
    })
    if (outcome.config !== undefined) await $.store.set('config', outcome.config)
    if (outcome.mode !== undefined) {
      const mode = outcome.mode
      await update($, modeAtom, () => mode)
      $.ui.status(statusText(mode, await read($, lastRouteAtom)))
    }
    if (outcome.isResettingStats === true) {
      await update($, sessionStatsAtom, () => emptyStats())
      await $.store.set('stats', emptyStats())
    }
    return { text: outcome.text }
  })
}
