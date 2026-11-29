import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { ClaudeTarget } from '../types'

import {
  BRIDGE_AGENT_NAME,
  BRIDGE_AGENT_TYPE,
  BRIDGE_PROMPT,
  GEMINI_TOOL_FULL,
  GEMINI_TOOL_SPEC,
  OWN_AGENT_PREFIX,
  clipText,
  engineArgv,
  failureJson,
  isJsonObject,
  parseToolInput,
} from './bridge'
import { CLASSIFIER_SYSTEM, buildClassifierPrompt, parseClassification, type TaskText } from './classify'
import { runRouteCommand } from './command'
import { bridgeHeader, geminiCall, parseDelegation } from './delegation'
import { POLICY_SECTION_ID, policyText } from './policy'
import { addToStats, coerceStats, emptyStats, lastRouteOf, statusText, toastText } from './stats'
import { extractReview, extractTag } from './tags'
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
const turnReviewAtom = atom({ plugin: 'subagent-routing', key: 'turnReview' } as const, false)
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

/** Alvo Claude de um nível (`#claude`, tipo fora de `geminiAgents`): `claudeFallback`; `maximo` já é Claude. */
function claudeTargetOf(decision: Extract<RouteDecision, { kind: 'route' }>, config: RouteConfig): ClaudeTarget {
  const { target } = decision
  if (!isGeminiTarget(target)) return target
  return decision.tier === 'maximo' ? { model: 'opus', effort: 'max' } : config.claudeFallback[decision.tier]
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

async function report(
  $: EngineInterface,
  decision: RouteDecision,
  description: string,
  askedEffort: string | undefined,
  isClaudeForced: boolean,
) {
  // Os textos primeiro: se montá-los falhar, nada foi contado.
  const toast = toastText(decision, description, isClaudeForced)
  const last = lastRouteOf(decision, description, askedEffort)
  await update($, lastRouteAtom, () => last)
  await update($, sessionStatsAtom, stats => addToStats(stats, decision))
  await bumpTotal($, decision)
  $.ui.toast(toast)
  $.ui.status(statusText(await read($, modeAtom), last))
}

/**
 * Roda o motor `bin/gemini-run` e devolve o JSON dele como texto. Qualquer falha (entrada inválida,
 * motor ausente, saída que não é JSON) vira um JSON com `escalar: true`: o Claude lê o motivo e
 * decide, em vez de receber um erro solto. Fica aqui porque o motor não segue `$` através de um import.
 */
async function runGemini($: EngineInterface, raw: Record<string, unknown>): Promise<string> {
  const input = parseToolInput(raw)
  if (typeof input === 'string') return failureJson(input)
  try {
    const config = await loadConfig($)
    const run = $.process.spawn({ argv: engineArgv($.plugin.root, input, config), input: input.task })
    let stdout = ''
    let stderr = ''
    for await (const chunk of run) {
      if (chunk.stream === 'stdout') stdout += chunk.text
      else stderr += chunk.text
    }
    const { code, signal } = await run.result
    if (code !== 0) {
      const how = code === null ? `encerrado por ${signal ?? 'sinal'}` : `saiu com código ${code}`
      return failureJson(`motor gemini-run ${how}${stderr.trim() === '' ? '' : `: ${clipText(stderr)}`}`)
    }
    if (!isJsonObject(stdout.trim())) return failureJson(`motor gemini-run não devolveu JSON: ${clipText(stdout)}`)
    return stdout.trim()
  } catch (error) {
    return failureJson(`não foi possível rodar o motor gemini-run: ${error instanceof Error ? error.message : String(error)}`)
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'route',
      description: 'Roteamento de subagentes: níveis, modos e estatísticas',
      argumentHint: '[show|set|keywords|verbs|generic|readonly|gemini|escalar|classifier|force|eco|boost|reset|stats|defaults]',
      immediate: true,
    })
    try {
      await $.tool.register(GEMINI_TOOL_SPEC)
      await $.agent.register({
        name: BRIDGE_AGENT_NAME,
        description: 'Ponte do roteamento Gemini: repassa a tarefa ao motor gemini-run. Não chame diretamente.',
        prompt: BRIDGE_PROMPT,
        tools: [GEMINI_TOOL_FULL],
        model: 'haiku',
        effort: 'low',
        maxTurns: 3,
      })
    } catch {
      $.ui.toast('subagent-routing: não registrou a ponte do Gemini; níveis Gemini não funcionam nesta sessão')
    }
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
    const tagged = extractTag(e.text)
    const reviewed = extractReview(tagged.text)
    if (tagged.count === 0 && !reviewed.isReview) return next(e)
    // As tags valem até o fim do turno principal (ver turn.complete); digitadas no meio
    // de um turno, entram nele. Prompt sem tag não mexe nas tags do turno em curso.
    if (tagged.count > 0) {
      await update($, turnTagAtom, () => tagged.tag)
      if (tagged.count > 1) $.ui.toast(`subagent-routing: várias tags; vale #${tagged.tag}`)
    }
    if (reviewed.isReview) await update($, turnReviewAtom, () => true)
    return next({ ...e, text: reviewed.text })
  }).catch(($, e, next) => next(e))

  on('turn.complete', async ($, e, next) => {
    if (e.agentId === undefined) {
      await update($, turnTagAtom, () => null)
      await update($, turnReviewAtom, () => false)
    }
    return next(e)
  })

  on('tool.call', { tool: 'Agent' }, async ($, e, next) => {
    // A ponte e os demais agentes do próprio mod passam como vieram (não são re-roteados).
    if (typeof e.subagent_type === 'string' && e.subagent_type.startsWith(OWN_AGENT_PREFIX)) return next(e)
    const config = await loadConfig($)
    // A decisão lê o prompt já sem as tags e sem a linha `verificar:`: palavra pesada dentro
    // do comando de verificação não pode subir o nível.
    const parsed = parseDelegation(e.prompt)
    const input: DecideInput = {
      subagentType: e.subagent_type,
      description: e.description,
      prompt: parsed.prompt,
      model: e.model,
      effort: e.effort,
      turnTag: await read($, turnTagAtom),
      mode: await read($, modeAtom),
    }
    const classified = needsClassifier(input, config) ? await classify($, input, config) : null
    const decided = decide(input, classified, config)
    const call = geminiCall(input, decided, parsed, config, await read($, turnReviewAtom))

    let decision = decided
    let rewrite: Record<string, unknown> = {}
    if (decided.kind === 'route') {
      if (call !== null) {
        // O aviso mostra o modelo que de fato roda (na revisão, não o do nível).
        decision = {
          ...decided,
          target: { provider: 'gemini', model: call.model },
          reasons: call.review ? [...decided.reasons, 'revisão'] : decided.reasons,
        }
        rewrite = {
          subagent_type: BRIDGE_AGENT_TYPE,
          model: 'haiku',
          effort: 'low',
          prompt: `${bridgeHeader(call)}\n\n${parsed.prompt}`,
        }
      } else {
        // Sem Gemini (#claude, nível máximo, tipo fora de geminiAgents): o Claude do nível.
        const target = claudeTargetOf(decided, config)
        decision = { ...decided, target }
        rewrite = { model: target.model, effort: target.effort }
        // O comando de verificação continua útil ao subagente Claude; só as tags saem.
        const verifyLine = parsed.verify === null ? '' : `\nverificar: \`${parsed.verify}\``
        if (parsed.prompt !== e.prompt || verifyLine !== '') rewrite.prompt = `${parsed.prompt}${verifyLine}`
      }
    }
    try {
      await report($, decision, e.description, e.effort, parsed.forceClaude)
    } catch {
      // o aviso e as estatísticas são cortesia; a rota decidida vale de qualquer jeito
    }
    return next({ ...e, ...rewrite } as typeof e)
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

  // O nome registrado não está na união tipada de `tool`; o literal vale em tempo de execução.
  on('tool.call', { tool: 'mcp__subagent-routing__gemini_run' as 'Agent' }, async ($, e) => ({
    result: await runGemini($, e as unknown as Record<string, unknown>),
  })).catch(() => ({ result: failureJson('erro interno do subagent-routing ao chamar o motor') }))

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
