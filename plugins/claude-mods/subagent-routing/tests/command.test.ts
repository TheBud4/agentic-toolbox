import { describe, expect, test } from 'claude-code/testing'

import { USAGE, runRouteCommand, type RouteCommandContext } from '../hooks/command'
import { emptyStats } from '../hooks/stats'
import { DEFAULT_CONFIG, cloneConfig } from '../hooks/tiers'

function ctx(): RouteCommandContext {
  return { config: cloneConfig(DEFAULT_CONFIG), mode: null, session: emptyStats(), total: emptyStats() }
}

describe('mostrar', () => {
  test('sem argumentos e show mostram a config', () => {
    for (const args of ['', '  ', 'show']) {
      const out = runRouteCommand(args, ctx())
      expect(out.text).toContain('leve    → gemini gemini-4-hydrogen-medium')
      expect(out.text).toContain('maximo  → claude opus/max')
      expect(out.text).toContain('Agentes no Gemini: general-purpose, Explore, Plan')
      expect(out.text).toContain('Escalonamento: gemini-4-neon-high')
      expect(out.text).toContain('Revisão (#revisao): gemini-4-neon-xhigh')
      expect(out.text).toContain('Modo: normal')
      expect(out.config).toBe(undefined)
      expect('mode' in out).toBe(false)
    }
  })

  test('subcomando desconhecido mostra o uso', () => {
    expect(runRouteCommand('xyz', ctx()).text).toBe(USAGE)
  })
})

describe('set', () => {
  test('altera um nível sem mutar o contexto', () => {
    const c = ctx()
    const out = runRouteCommand('set Leve Haiku/Low', c)
    expect(out.config?.tiers.leve).toEqual({ model: 'haiku', effort: 'low' })
    expect(c.config.tiers.leve).toEqual({ provider: 'gemini', model: 'gemini-4-hydrogen-medium' })
  })

  test('aceita alvo Gemini', () => {
    const out = runRouteCommand('set pesado gemini-4-carbon-high', ctx())
    expect(out.config?.tiers.pesado).toEqual({ provider: 'gemini', model: 'gemini-4-carbon-high' })
    expect(out.text).toContain('gemini-4-carbon-high')
  })

  test('/route set recusa excluídos', () => {
    const flash = runRouteCommand('set medio gemini-3.8-flash-high', ctx())
    expect(flash.text).toContain('descontinuação')
    expect(flash.config).toBe(undefined)
    const argon = runRouteCommand('set leve gemini-4-argon-low', ctx())
    expect(argon.text).toContain('30/11')
    expect(argon.config).toBe(undefined)
  })

  test('valores inválidos recusam com a lista aceita', () => {
    for (const args of ['set turbo haiku/low', 'set leve gpt/low', 'set leve', 'set leve haiku/low extra']) {
      const out = runRouteCommand(args, ctx())
      expect(out.config).toBe(undefined)
      expect(out.text).toContain('Uso: /route set')
      expect(out.text).toContain('fable')
    }
  })
})

describe('listas', () => {
  test('keywords add aceita expressão e recusa repetida', () => {
    expect(runRouteCommand('keywords add memory leak', ctx()).config?.heavyKeywords).toContain('memory leak')
    const again = runRouteCommand('keywords add Deadlock', ctx())
    expect(again.config).toBe(undefined)
    expect(again.text).toContain('já está')
  })

  test('keywords rm remove sem caixa nem acento', () => {
    expect(runRouteCommand('keywords rm SEGURANCA', ctx()).config?.heavyKeywords).not.toContain('segurança')
  })

  test('verbs e readonly', () => {
    expect(runRouteCommand('verbs add consertar', ctx()).config?.writeVerbs).toContain('consertar')
    expect(runRouteCommand('generic add montar', ctx()).config?.genericVerbs).toContain('montar')
    expect(runRouteCommand('readonly add my-reviewer', ctx()).config?.readOnlyAgents).toContain('my-reviewer')
  })

  test('uso errado das listas', () => {
    expect(runRouteCommand('keywords drop x', ctx()).text).toContain('Uso: /route keywords add|rm')
    expect(runRouteCommand('verbs add', ctx()).config).toBe(undefined)
  })
})

describe('gemini e escalar', () => {
  test('gemini add/rm edita geminiAgents', () => {
    expect(runRouteCommand('gemini add auditor', ctx()).config?.geminiAgents).toContain('auditor')
    expect(runRouteCommand('gemini rm explore', ctx()).config?.geminiAgents).not.toContain('Explore')
    expect(runRouteCommand('gemini add Plan', ctx()).text).toContain('já está')
    expect(runRouteCommand('gemini', ctx()).text).toContain('Uso: /route gemini add|rm')
  })

  test('escalar define a cadeia', () => {
    const out = runRouteCommand('escalar gemini-4-neon-medium,gemini-4-neon-high', ctx())
    expect(out.config?.escalation).toEqual(['gemini-4-neon-medium', 'gemini-4-neon-high'])
    expect(runRouteCommand('escalar gemini-4-neon-medium gemini-4-neon-high', ctx()).config?.escalation).toEqual([
      'gemini-4-neon-medium', 'gemini-4-neon-high',
    ])
    expect(runRouteCommand('escalar nenhum', ctx()).config?.escalation).toEqual([])
  })

  test('escalar recusa excluídos e desconhecidos', () => {
    const flash = runRouteCommand('escalar gemini-3.8-flash-high', ctx())
    expect(flash.config).toBe(undefined)
    expect(flash.text).toContain('descontinuação')
    expect(runRouteCommand('escalar gemini-4-neon-high,gemini-4-argon-low', ctx()).text).toContain('30/11')
    const unknown = runRouteCommand('escalar haiku', ctx())
    expect(unknown.config).toBe(undefined)
    expect(unknown.text).toContain('Uso: /route escalar')
    expect(runRouteCommand('escalar', ctx()).text).toContain('Uso: /route escalar')
  })
})

describe('classificador', () => {
  test('on/off', () => {
    expect(runRouteCommand('classifier off', ctx()).config?.classifier.enabled).toBe(false)
    expect(runRouteCommand('classifier on', ctx()).config?.classifier.enabled).toBe(true)
    expect(runRouteCommand('classifier talvez', ctx()).config).toBe(undefined)
  })
})

describe('modos', () => {
  test('force, eco, boost e reset', () => {
    expect(runRouteCommand('force pesado', ctx()).mode).toEqual({ force: 'pesado' })
    expect(runRouteCommand('force max', ctx()).mode).toEqual({ force: 'maximo' })
    expect(runRouteCommand('eco', ctx()).mode).toBe('eco')
    expect(runRouteCommand('boost', ctx()).mode).toBe('boost')
    const reset = runRouteCommand('reset', ctx())
    expect('mode' in reset && reset.mode === null).toBe(true)
  })

  test('force sem nível válido não muda o modo', () => {
    const out = runRouteCommand('force', ctx())
    expect('mode' in out).toBe(false)
    expect(out.text).toContain('Uso: /route force')
  })
})

describe('stats e defaults', () => {
  test('stats mostra a tabela; stats reset pede para zerar', () => {
    expect(runRouteCommand('stats', ctx()).text).toContain('fora da tabela')
    expect(runRouteCommand('stats reset', ctx()).isResettingStats).toBe(true)
  })

  test('defaults restaura a config padrão', () => {
    const c = ctx()
    c.config.tiers.leve = { model: 'sonnet', effort: 'low' }
    c.config.escalation = []
    expect(runRouteCommand('defaults', c).config).toEqual(DEFAULT_CONFIG)
  })
})
