import { describe, expect, test } from 'claude-code/testing'

import {
  DEFAULT_CONFIG,
  GEMINI_MODELS,
  containsTerm,
  excludedReason,
  isGeminiTarget,
  mergeConfig,
  normalize,
  parseTarget,
  parseTier,
} from '../hooks/tiers'

describe('normalize e containsTerm', () => {
  test('remove acento e caixa', () => {
    expect(normalize('Migração ÁGIL')).toBe('migracao agil')
  })

  test('casa palavra inteira, nunca substring', () => {
    expect(containsTerm('corrigir o Deadlock no worker', 'deadlock')).toBe(true)
    expect(containsTerm('listar arquivos do raceway', 'race')).toBe(false)
    expect(containsTerm('há uma race condition aqui', 'race condition')).toBe(true)
    expect(containsTerm('revisar a segurança do login', 'segurança')).toBe(true)
    expect(containsTerm('qualquer coisa', '   ')).toBe(false)
    expect(containsTerm('ler update_user em fix_tests.py', 'update')).toBe(false)
    expect(containsTerm('ler update_user em fix_tests.py', 'fix')).toBe(false)
  })
})

describe('parseTier e parseTarget', () => {
  test('níveis com acento e apelidos', () => {
    expect(parseTier('Médio')).toBe('medio')
    expect(parseTier('max')).toBe('maximo')
    expect(parseTier('máximo')).toBe('maximo')
    expect(parseTier('turbo')).toBe(null)
  })

  test('modelo/effort válidos, sem caixa', () => {
    expect(parseTarget('Haiku/Medium')).toEqual({ model: 'haiku', effort: 'medium' })
  })

  test('modelo/effort inválidos', () => {
    expect(parseTarget('gpt/high')).toBe(null)
    expect(parseTarget('opus/ultra')).toBe(null)
    expect(parseTarget('opus')).toBe(null)
    expect(parseTarget('opus/high/x')).toBe(null)
  })
})

describe('mergeConfig', () => {
  test('nada salvo: padrão, sem aviso', () => {
    expect(mergeConfig(undefined)).toEqual({ config: DEFAULT_CONFIG, isRepaired: false })
  })

  test('campo válido sobrescreve; ausente usa o padrão em silêncio', () => {
    const { config, isRepaired } = mergeConfig({ tiers: { leve: { model: 'haiku', effort: 'low' } } })
    expect(config.tiers.leve).toEqual({ model: 'haiku', effort: 'low' })
    expect(config.tiers.medio).toEqual(DEFAULT_CONFIG.tiers.medio)
    expect(isRepaired).toBe(false)
  })

  test('campo inválido usa o padrão e avisa', () => {
    const { config, isRepaired } = mergeConfig({
      tiers: { leve: { model: 'gpt', effort: 'low' } },
      heavyKeywords: 'deadlock',
      classifier: { timeoutMs: -1 },
    })
    expect(config.tiers.leve).toEqual(DEFAULT_CONFIG.tiers.leve)
    expect(config.heavyKeywords).toEqual(DEFAULT_CONFIG.heavyKeywords)
    expect(config.classifier.timeoutMs).toBe(4000)
    expect(isRepaired).toBe(true)
  })

  test('timeoutMs precisa ser inteiro e caber num timer', () => {
    expect(mergeConfig({ classifier: { timeoutMs: 1500.5 } })).toMatchObject({ isRepaired: true, config: { classifier: { timeoutMs: 4000 } } })
    expect(mergeConfig({ classifier: { timeoutMs: 2147483648 } })).toMatchObject({ isRepaired: true, config: { classifier: { timeoutMs: 4000 } } })
    expect(mergeConfig({ classifier: { timeoutMs: 2500 } })).toMatchObject({ isRepaired: false, config: { classifier: { timeoutMs: 2500 } } })
  })

  test('valor que nem é objeto: padrão e avisa', () => {
    expect(mergeConfig('lixo')).toEqual({ config: DEFAULT_CONFIG, isRepaired: true })
  })

  test('o resultado não compartilha listas com o padrão', () => {
    const { config } = mergeConfig(undefined)
    config.heavyKeywords.push('x')
    expect(DEFAULT_CONFIG.heavyKeywords).not.toContain('x')
  })
})

describe('config padrão', () => {
  test('config padrão segue a tabela', () => {
    expect(DEFAULT_CONFIG.tiers.leve).toEqual({ provider: 'gemini', model: 'gemini-4-hydrogen-medium' })
    expect(DEFAULT_CONFIG.tiers.medio).toEqual({ provider: 'gemini', model: 'gemini-4-hydrogen-high' })
    expect(DEFAULT_CONFIG.tiers.pesado).toEqual({ provider: 'gemini', model: 'gemini-4-neon-high' })
    expect(DEFAULT_CONFIG.tiers.maximo).toEqual({ model: 'opus', effort: 'max' })
  })

  test('campos novos', () => {
    expect(DEFAULT_CONFIG.claudeFallback).toEqual({
      leve: { model: 'haiku', effort: 'high' },
      medio: { model: 'sonnet', effort: 'high' },
      pesado: { model: 'opus', effort: 'high' },
    })
    expect(DEFAULT_CONFIG.geminiAgents).toEqual(['general-purpose', 'Explore', 'Plan'])
    expect(DEFAULT_CONFIG.escalation).toEqual(['gemini-4-neon-high'])
    expect(DEFAULT_CONFIG.reviewModel).toBe('gemini-4-neon-xhigh')
    expect(DEFAULT_CONFIG.timeouts).toEqual({ perRunMs: 1200000, chainMs: 3600000 })
  })
})

describe('modelos Gemini', () => {
  test('lista permitida', () => {
    expect(GEMINI_MODELS).toHaveLength(11)
    expect(GEMINI_MODELS).toContain('gemini-4-carbon-high')
    expect(GEMINI_MODELS).not.toContain('gemini-4-carbon-xhigh')
  })

  test('excludedReason recusa Flash, Argon e GPT-OSS', () => {
    expect(excludedReason('gemini-3.8-flash-high')).toContain('descontinuação')
    expect(excludedReason('Gemini-4-FLASH-low')).toContain('descontinuação')
    expect(excludedReason('gemini-4-argon-low')).toContain('30/11')
    expect(excludedReason('gpt-oss-120b')).toContain('30/11')
    expect(excludedReason('gemini-4-neon-high')).toBe(null)
    expect(excludedReason('haiku')).toBe(null)
  })

  test('parseTarget aceita id Gemini e isGeminiTarget distingue', () => {
    const gemini = parseTarget('Gemini-4-Neon-High')
    expect(gemini).toEqual({ provider: 'gemini', model: 'gemini-4-neon-high' })
    expect(gemini !== null && isGeminiTarget(gemini)).toBe(true)
    expect(isGeminiTarget({ model: 'haiku', effort: 'low' })).toBe(false)
    expect(parseTarget('gemini-4-argon-low')).toBe(null)
    expect(parseTarget('gemini-4-neon-medium/high')).toBe(null)
  })
})

describe('mergeConfig com Gemini', () => {
  test('config antiga continua valendo', () => {
    const { config, isRepaired } = mergeConfig({ tiers: { leve: { model: 'haiku', effort: 'low' } } })
    expect(config.tiers.leve).toEqual({ model: 'haiku', effort: 'low' })
    expect(isGeminiTarget(config.tiers.leve)).toBe(false)
    expect(isRepaired).toBe(false)
  })

  test('alvo com provider claude ou gemini', () => {
    const { config, isRepaired } = mergeConfig({
      tiers: {
        leve: { provider: 'claude', model: 'haiku', effort: 'low' },
        medio: { provider: 'gemini', model: 'gemini-4-carbon-high' },
      },
    })
    expect(config.tiers.leve).toEqual({ model: 'haiku', effort: 'low' })
    expect(config.tiers.medio).toEqual({ provider: 'gemini', model: 'gemini-4-carbon-high' })
    expect(isRepaired).toBe(false)
  })

  test('alvo Gemini excluído ou desconhecido: padrão e avisa', () => {
    for (const model of ['gemini-3.8-flash-high', 'gemini-4-argon-low', 'gemini-9']) {
      const { config, isRepaired } = mergeConfig({ tiers: { leve: { provider: 'gemini', model } } })
      expect(config.tiers.leve).toEqual(DEFAULT_CONFIG.tiers.leve)
      expect(isRepaired).toBe(true)
    }
  })

  test('campos novos válidos sobrescrevem', () => {
    const { config, isRepaired } = mergeConfig({
      claudeFallback: { leve: { model: 'haiku', effort: 'low' } },
      geminiAgents: ['general-purpose'],
      escalation: ['gemini-4-neon-medium', 'gemini-4-neon-high'],
      reviewModel: 'gemini-4-carbon-high',
      timeouts: { perRunMs: 600000 },
    })
    expect(config.claudeFallback.leve).toEqual({ model: 'haiku', effort: 'low' })
    expect(config.claudeFallback.medio).toEqual(DEFAULT_CONFIG.claudeFallback.medio)
    expect(config.geminiAgents).toEqual(['general-purpose'])
    expect(config.escalation).toEqual(['gemini-4-neon-medium', 'gemini-4-neon-high'])
    expect(config.reviewModel).toBe('gemini-4-carbon-high')
    expect(config.timeouts).toEqual({ perRunMs: 600000, chainMs: 3600000 })
    expect(isRepaired).toBe(false)
  })

  test('campos novos inválidos: padrão e avisa', () => {
    const { config, isRepaired } = mergeConfig({
      claudeFallback: { medio: { model: 'gemini-4-neon-high', effort: 'low' } },
      geminiAgents: 'general-purpose',
      escalation: ['gemini-4-neon-high', 'gemini-3.8-flash-high'],
      reviewModel: 'gemini-4-argon-low',
      timeouts: { perRunMs: -5, chainMs: 1.5 },
    })
    expect(config.claudeFallback).toEqual(DEFAULT_CONFIG.claudeFallback)
    expect(config.geminiAgents).toEqual(DEFAULT_CONFIG.geminiAgents)
    expect(config.escalation).toEqual(DEFAULT_CONFIG.escalation)
    expect(config.reviewModel).toBe(DEFAULT_CONFIG.reviewModel)
    expect(config.timeouts).toEqual(DEFAULT_CONFIG.timeouts)
    expect(isRepaired).toBe(true)
  })
})
