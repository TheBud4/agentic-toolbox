import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, SessionMeasureInput, SessionUsage } from 'claude-code'

import type { Git, Limit, Meter } from '../types'

const meter = atom({ plugin: 'usage-band', key: 'meter' } as const, null)
const now = atom({ plugin: 'usage-band', key: 'now' } as const, 0)
const git = atom({ plugin: 'usage-band', key: 'git' } as const, null)
const model = atom({ plugin: 'usage-band', key: 'model' } as const, null)

const HOUR = 3_600_000
const WINDOW_MS: Record<string, number> = { five_hour: 5 * HOUR, seven_day: 7 * 24 * HOUR }
const LABEL: Record<string, string> = { five_hour: '5h', seven_day: 'sem', spend_limit: 'gasto' }
const WINDOW_NAME: Record<string, string> = { five_hour: '5h', seven_day: 'semana', spend_limit: 'gasto' }

/** Contexto: a partir de 40% passou do pico de inteligência (salvar + /clear); 55% é crítico. */
export const CTX_WARN_AT = 40
export const CTX_CRITICAL_AT = 55
/** Janelas de uso (5h, semana): a partir de 70% pedem atenção; 85% é crítico. */
export const LIMIT_WARN_AT = 70
export const LIMIT_CRITICAL_AT = 85

export const fmtDuration = (ms: number): string => {
  const s = Math.max(0, Math.round(ms / 1000))
  if (s < 60) return `${s}s`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m}m${String(s % 60).padStart(2, '0')}s`
  const h = Math.floor(m / 60)
  if (h < 24) return `${h}h${String(m % 60).padStart(2, '0')}`
  return `${Math.floor(h / 24)}d${h % 24}h`
}

/** `claude-opus-5-5` → `Opus 5.5`, `claude-haiku-4-5-20251001` → `Haiku 4.5`, `opus` → `Opus`, `opus[1m]` → `Opus 1M`. */
export const prettyModel = (id: string): string => {
  const m = /claude-([a-z]+)-(\d{1,2})(?:-(\d{1,2}))?(?!\d)/.exec(id)
  if (!m || !m[1]) {
    const alias = /^([a-z]+)(\[1m\])?$/.exec(id)
    if (!alias || !alias[1]) return id
    return `${alias[1].charAt(0).toUpperCase()}${alias[1].slice(1)}${alias[2] ? ' 1M' : ''}`
  }
  const name = m[1].charAt(0).toUpperCase() + m[1].slice(1)
  return `${name} ${m[2]}${m[3] ? `.${m[3]}` : ''}${id.includes('[1m]') ? ' 1M' : ''}`
}

/**
 * Nome do modelo com " 1M" quando a janela do motor é de 1M. O ID que cada turno informa
 * (`claude-opus-5-5`) não traz o sufixo `[1m]` dos settings: a janela do medidor é a fonte.
 */
export const modelLabel = (id: string, contextWindow: number | null): string => {
  const name = prettyModel(id)
  return contextWindow !== null && contextWindow >= 1_000_000 && !name.endsWith(' 1M') ? `${name} 1M` : name
}

/** Lê a saída de `git status --porcelain=v1 --branch`. */
export const parseGitStatus = (out: string): Git | null => {
  const lines = out.split('\n').filter(Boolean)
  const head = lines[0]
  if (!head?.startsWith('## ')) return null
  const info = head.slice(3)
  const branch = info.startsWith('No commits yet on ')
    ? info.slice('No commits yet on '.length)
    : info.startsWith('HEAD (no branch)')
      ? 'HEAD solto'
      : (info.split('...')[0] ?? info).split(' ')[0] ?? info
  const ahead = Number(/ahead (\d+)/.exec(info)?.[1] ?? 0)
  const behind = Number(/behind (\d+)/.exec(info)?.[1] ?? 0)
  let staged = 0
  let modified = 0
  let untracked = 0
  for (const line of lines.slice(1)) {
    if (line.startsWith('??')) {
      untracked++
      continue
    }
    if (line[0] !== ' ') staged++
    if (line[1] !== ' ') modified++
  }
  return { branch, ahead, behind, staged, modified, untracked }
}

const levelColor = (pct: number, warnAt: number, criticalAt: number): string =>
  pct >= criticalAt ? 'red' : pct >= warnAt ? 'yellow' : 'green'
const ctxColor = (pct: number): string => levelColor(pct, CTX_WARN_AT, CTX_CRITICAL_AT)
const limitColor = (pct: number): string => levelColor(pct, LIMIT_WARN_AT, LIMIT_CRITICAL_AT)

const toMeter = (u: SessionUsage | SessionMeasureInput): Meter => ({
  limits: u.rateLimits.map(l => ({ kind: l.kind, percentUsed: l.percentUsed, resetsAt: l.resetsAt })),
  contextPercent: u.context.percent ?? null,
  contextTokens: u.context.tokens ?? null,
  contextWindow: u.context.window,
})

/**
 * Previsão de esgotamento: no ritmo médio da janela até agora, em quantos ms
 * ela chega a 100%. Null quando dura até o reset ou ainda é cedo para dizer.
 */
export const forecastOf = (limit: Limit, at: number): number | null => {
  const span = WINDOW_MS[limit.kind]
  if (!span || !limit.resetsAt || limit.percentUsed <= 0) return null
  const resetIn = Date.parse(limit.resetsAt) - at
  const elapsed = span - resetIn
  if (elapsed <= span * 0.05) return null
  const left = (100 - limit.percentUsed) * (elapsed / limit.percentUsed)
  return left < resetIn ? Math.max(0, left) : null
}

export type Warning = { id: string; text: string }

/** Os avisos: o contexto passou de 40% (pico), ou uma janela de uso passou de 70%. */
export const warningsOf = (m: Meter | null, at: number): Warning[] => {
  if (!m) return []
  const out: Warning[] = []
  if (m.contextPercent !== null && m.contextPercent >= CTX_WARN_AT) {
    out.push({
      id: 'context',
      text: `contexto ${m.contextPercent}%: passou do pico, considere salvar + /clear`,
    })
  }
  for (const l of m.limits) {
    if (l.percentUsed < LIMIT_WARN_AT) continue
    const forecast = forecastOf(l, at)
    const tail =
      forecast !== null
        ? `acaba em ~${fmtDuration(forecast)}`
        : l.resetsAt
          ? `zera em ${fmtDuration(Date.parse(l.resetsAt) - at)}`
          : ''
    const name = WINDOW_NAME[l.kind] ?? l.kind
    out.push({ id: l.kind, text: `${name} ${Math.round(l.percentUsed)}%${tail ? `: ${tail}` : ''}` })
  }
  return out
}

// Estado do módulo: some num reload, o que só reinicia temporizadores e avisos.
const ticker = { lastTick: 0, lastGit: 0 }
const warned = new Set<string>()

async function refreshGit($: EngineInterface): Promise<void> {
  const t = await $.clock.now()
  if (t - ticker.lastGit < 1000) return
  ticker.lastGit = t
  try {
    const r = await $.process.run(['git', 'status', '--porcelain=v1', '--branch'], { timeoutMs: 3000 })
    const status = r.exitCode === 0 ? parseGitStatus(r.stdout) : null
    await update($, git, () => status)
  } catch {
    await update($, git, () => null)
  }
}

async function tick($: EngineInterface): Promise<void> {
  const t = await $.clock.now()
  // A cada 30 s basta: o relógio só alimenta "↻2h00" e a previsão das janelas.
  if (t - ticker.lastTick >= 30_000) {
    ticker.lastTick = t
    await update($, now, () => t)
  }
  if (t - ticker.lastGit >= 15_000) await refreshGit($)
}

async function toastWarnings($: EngineInterface, m: Meter): Promise<void> {
  const list = warningsOf(m, await $.clock.now())
  const ids = new Set(list.map(w => w.id))
  for (const id of [...warned]) if (!ids.has(id)) warned.delete(id)
  for (const w of list) {
    if (warned.has(w.id)) continue
    warned.add(w.id)
    $.ui.toast(`⚠ ${w.text}`, { timeoutMs: 8000 })
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    const t = await $.clock.now()
    await update($, now, () => t)
    const settings: Record<string, unknown> = await $.settings.read()
    const id = settings.model
    if (typeof id === 'string') {
      const effort = typeof settings.effortLevel === 'string' ? settings.effortLevel : null
      await update($, model, m => m ?? { id, effort })
    }
    const usage = await $.session.usage()
    await update($, meter, () => toMeter(usage))
    await refreshGit($)
    $.clock.every(1000, () => void tick($))
    return result
  })

  on('session.measure', async ($, e, next) => {
    const m = toMeter(e)
    await update($, meter, () => m)
    await toastWarnings($, m)
    return next(e)
  })

  // Só para saber o modelo e o effort do loop principal.
  on('turn.step', async function* ($, e, next) {
    if (!e.agentId) {
      const info = { id: e.model, effort: e.effort === undefined ? null : String(e.effort) }
      await update($, model, () => info)
    }
    return yield* next(e)
  })

  // Ferramentas que mexem em arquivos mudam o git.
  on('tool.call', async ($, e, next) => {
    const result = await next(e)
    if (!e.agentId && (e.tool === 'Bash' || e.tool === 'Edit' || e.tool === 'Write')) await refreshGit($)
    return result
  })

  on('turn.complete', async ($, e, next) => {
    if (!e.agentId) await refreshGit($)
    return next(e)
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)

    const m = await read($, meter)
    const g = await read($, git)
    const mi = await read($, model)
    // Ler `now` inscreve o desenho no relógio de 30 s; a hora em si vem do $.clock.
    await read($, now)
    const t = await $.clock.now()
    const limits = m?.limits ?? []
    const hasMeters = (m !== null && m.contextPercent !== null) || limits.length > 0
    if (!hasMeters && g === null && mi === null) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const barWidth = e.props.bodyColumns >= 110 ? 10 : 6

    const meterBar = (pct: number, color: string) => {
      const filled = Math.min(barWidth, Math.max(0, Math.round((pct / 100) * barWidth)))
      return (
        <Box>
          <Text color={color}>{'━'.repeat(filled)}</Text>
          <Text dimColor>{'─'.repeat(barWidth - filled)}</Text>
        </Box>
      )
    }

    // Os avisos não entram na faixa: vão como toast (session.measure) e a cor do medidor já sinaliza.
    const gitSeg = g && (
      <Box key="git" columnGap={1}>
        <Text color="magenta">⎇ {g.branch}</Text>
        {g.ahead > 0 ? <Text color="cyan">↑{g.ahead}</Text> : null}
        {g.behind > 0 ? <Text color="cyan">↓{g.behind}</Text> : null}
        {g.staged > 0 ? <Text color="green">+{g.staged}</Text> : null}
        {g.modified > 0 ? <Text color="yellow">~{g.modified}</Text> : null}
        {g.untracked > 0 ? <Text dimColor>?{g.untracked}</Text> : null}
        {g.staged + g.modified + g.untracked === 0 ? <Text dimColor>limpo</Text> : null}
      </Box>
    )

    const modelSeg = mi && (
      <Box key="model" columnGap={1}>
        <Text color="cyan">◆ {modelLabel(mi.id, m?.contextWindow ?? null)}</Text>
        {mi.effort ? <Text dimColor>{mi.effort}</Text> : null}
      </Box>
    )

    // Medidores: contexto e janelas de uso mostram o consumido (barra cheia e número alto = perigo),
    // a mesma leitura dos avisos e do /context.
    const ctxSeg = m && m.contextPercent !== null && (
      <Box key="ctx" columnGap={1}>
        <Text dimColor>ctx</Text>
        {meterBar(m.contextPercent, ctxColor(m.contextPercent))}
        <Text color={ctxColor(m.contextPercent)} bold>
          {m.contextPercent}%
        </Text>
      </Box>
    )

    const limitSegs = limits.map(l => {
      const used = Math.min(100, Math.max(0, l.percentUsed))
      const color = limitColor(l.percentUsed)
      const forecast = forecastOf(l, t)
      return (
        <Box key={l.kind} columnGap={1}>
          <Text dimColor>{LABEL[l.kind] ?? l.kind}</Text>
          {meterBar(used, color)}
          <Text color={color} bold>
            {Math.round(used)}%
          </Text>
          {/* O ↻ é desenhado mais largo que a célula em várias fontes: o espaço depois dele evita que cubra o dígito. */}
          {l.resetsAt ? <Text dimColor>↻ {fmtDuration(Date.parse(l.resetsAt) - t)}</Text> : null}
          {forecast !== null ? <Text color="yellow">acaba ~{fmtDuration(forecast)}</Text> : null}
        </Box>
      )
    })

    // Uma linha só: medidores à esquerda, git e modelo encostados à direita.
    return (
      <Box key="band" justifyContent="space-between" columnGap={3} flexWrap="wrap" paddingLeft={1} paddingRight={1}>
        <Box key="meters" columnGap={3} flexWrap="wrap">
          {ctxSeg || null}
          {limitSegs}
        </Box>
        <Box key="right" columnGap={3}>
          {gitSeg || null}
          {modelSeg || null}
        </Box>
      </Box>
    )
  })
}
