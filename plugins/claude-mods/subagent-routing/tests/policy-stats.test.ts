import { describe, expect, test } from 'claude-code/testing'

import { POLICY_SECTION_ID, policyText } from '../hooks/policy'
import {
  addToStats,
  coerceStats,
  emptyStats,
  formatStats,
  lastRouteOf,
  modeLabel,
  statusText,
  toastText,
} from '../hooks/stats'
import { DEFAULT_CONFIG, cloneConfig, type RouteDecision } from '../hooks/tiers'

const ROUTED: RouteDecision = {
  kind: 'route', tier: 'pesado', target: { model: 'opus', effort: 'high' },
  source: 'principal', reasons: ['principal', 'limite: "deadlock"'], isLimited: true,
}

describe('policyText', () => {
  test('lista cada nível com o alvo configurado', () => {
    const text = policyText(DEFAULT_CONFIG)
    expect(POLICY_SECTION_ID).toBe('subagent-routing:policy')
    expect(text).toContain('- leve (')
    expect(text).toContain('gemini-4-hydrogen-medium')
    expect(text).toContain('model: "haiku", effort: "high"')
    expect(text).toContain('model: "opus", effort: "max"')
    expect(text).toContain('fork')
  })

  test('política cita verificar e #claude', () => {
    const text = policyText(DEFAULT_CONFIG)
    expect(text).toContain('verificar: `')
    expect(text).toContain('#claude')
    expect(text).toContain('escalar: true')
    expect(text).toContain('#revisao')
    expect(text).toContain('worktree')
    expect(text).toContain('JSON')
  })

  test('política explica o base e como integrar sem o commit de partida', () => {
    const text = policyText(DEFAULT_CONFIG)
    expect(text).toContain('`base`')
    expect(text).toContain('git diff <base> <commit> | git apply')
    expect(text).toContain('git cherry-pick <base>..<commit>')
  })

  test('política manda pôr #claude e #revisao na primeira linha', () => {
    const text = policyText(DEFAULT_CONFIG)
    expect(text).toContain('#claude na primeira linha')
    expect(text).toContain('#revisao na primeira linha')
  })

  test('sem nível Gemini a política não fala de worktree', () => {
    const config = cloneConfig(DEFAULT_CONFIG)
    config.tiers.leve = { model: 'haiku', effort: 'high' }
    config.tiers.medio = { model: 'sonnet', effort: 'high' }
    config.tiers.pesado = { model: 'opus', effort: 'high' }
    const text = policyText(config)
    expect(text).not.toContain('worktree')
    expect(text).not.toContain('#claude')
  })

  test('reflete a config alterada', () => {
    const config = cloneConfig(DEFAULT_CONFIG)
    config.tiers.leve = { model: 'haiku', effort: 'low' }
    expect(policyText(config)).toContain('model: "haiku", effort: "low"')
  })
})

describe('stats', () => {
  test('rota limitada conta nível, fonte e limite, sem mutar a entrada', () => {
    const before = emptyStats()
    const after = addToStats(before, ROUTED)
    expect(after.porNivel.pesado).toBe(1)
    expect(after.porFonte.principal).toBe(1)
    expect(after.porFonte.limite).toBe(1)
    expect(before.porNivel.pesado).toBe(0)
  })

  test('fork e fora da tabela', () => {
    const stats = addToStats(addToStats(emptyStats(), { kind: 'fork' }), { kind: 'fora', model: 'fable' })
    expect(stats.fork).toBe(1)
    expect(stats.foraDaTabela).toBe(1)
  })

  test('coerceStats tolera lixo e campos faltando', () => {
    expect(coerceStats('lixo')).toEqual(emptyStats())
    expect(coerceStats({ porNivel: { leve: 3, medio: -1 }, fork: 'x' }).porNivel).toEqual({
      leve: 3, medio: 0, pesado: 0, maximo: 0,
    })
  })

  test('coerceStats soma a fonte antiga "sonnet" (até 0.1.0) em "principal"', () => {
    const stats = coerceStats({ porFonte: { sonnet: 4, principal: 2, tag: 1 } })
    expect(stats.porFonte.principal).toBe(6)
    expect(stats.porFonte.tag).toBe(1)
    expect(Object.keys(stats.porFonte)).not.toContain('sonnet')
  })

  test('formatStats tem as linhas de nível e fonte', () => {
    const text = formatStats(addToStats(emptyStats(), ROUTED), emptyStats())
    expect(text).toContain('pesado')
    expect(text).toContain('fora da tabela')
    expect(text).toContain('limite')
  })
})

describe('textos', () => {
  test('toast de rota, fork e fora da tabela', () => {
    expect(toastText(ROUTED, 'corrigir deadlock')).toBe('→ opus/high · "corrigir deadlock" · principal, limite: "deadlock"')
    expect(toastText({ kind: 'fork' }, 'x')).toBe('fork · sem roteamento · "x"')
    expect(toastText({ kind: 'fora', model: 'fable' }, 'x')).toBe('fable · fora da tabela · "x"')
  })

  test('toast de alvo Gemini e de #claude', () => {
    const gemini: RouteDecision = {
      kind: 'route', tier: 'medio', target: { provider: 'gemini', model: 'gemini-4-hydrogen-high' },
      source: 'principal', reasons: ['principal'], isLimited: false,
    }
    expect(toastText(gemini, 'tarefa')).toBe('→ gemini-4-hydrogen-high · "tarefa" · principal')
    expect(toastText(ROUTED, 'tarefa', true)).toBe('→ opus/high · "tarefa" · principal, limite: "deadlock" · #claude')
    expect(lastRouteOf(gemini, 'tarefa', 'high')).toEqual({
      model: 'gemini-4-hydrogen-high', effort: '-', tier: 'medio', reason: 'principal', description: 'tarefa',
    })
  })

  test('descrição longa é cortada', () => {
    expect(toastText({ kind: 'fork' }, 'a'.repeat(100))).toBe(`fork · sem roteamento · "${'a'.repeat(39)}…"`)
  })

  test('status', () => {
    const last = lastRouteOf(ROUTED, 'corrigir deadlock', undefined)
    expect(last).toEqual({ model: 'opus', effort: 'high', tier: 'pesado', reason: 'principal, limite: "deadlock"', description: 'corrigir deadlock' })
    expect(statusText(null, null)).toBe('rota: sem delegações')
    expect(statusText('eco', last)).toBe('rota: eco · última opus/high')
    expect(statusText({ force: 'pesado' }, null)).toBe('rota: force pesado · sem delegações')
    expect(modeLabel(null)).toBe('normal')
  })

  test('lastRouteOf de fora da tabela usa o effort pedido', () => {
    expect(lastRouteOf({ kind: 'fora', model: 'fable' }, 'x', 'medium')).toMatchObject({ model: 'fable', effort: 'medium', tier: null })
  })
})
