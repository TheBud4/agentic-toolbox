import { describe, expect, test } from 'claude-code/testing'

import { bridgeHeader, geminiCall, parseDelegation, type GeminiCall } from '../hooks/delegation'
import { DEFAULT_CONFIG, cloneConfig, decide, type DecideInput, type RouteDecision } from '../hooks/tiers'

const BASE: DecideInput = {
  subagentType: 'general-purpose',
  description: 'tarefa',
  prompt: 'implemente o parser',
  model: 'sonnet',
  effort: 'high',
  turnTag: null,
  mode: null,
}

function parsedOf(prompt: string) {
  return parseDelegation(prompt)
}

function call(over: Partial<DecideInput>, prompt = 'implemente o parser', turnReview = false, config = DEFAULT_CONFIG) {
  const input = { ...BASE, ...over, prompt }
  return geminiCall(input, decide(input, null, config), parsedOf(prompt), config, turnReview)
}

describe('parseDelegation', () => {
  test('extrai o comando de verificação e tira a linha do prompt', () => {
    const parsed = parseDelegation('Corrija o login.\nverificar: `npm test -- --grep "a b" | tail -5`')
    expect(parsed.verify).toBe('npm test -- --grep "a b" | tail -5')
    expect(parsed.prompt).toBe('Corrija o login.')
    expect(parsed.forceClaude).toBe(false)
    expect(parsed.review).toBe(false)
  })

  test('verificar em prosa não é comando', () => {
    const parsed = parseDelegation('verificar: se o usuário existe')
    expect(parsed.verify).toBe(null)
    expect(parsed.prompt).toBe('verificar: se o usuário existe')
  })

  test('verificar no meio do prompt: só a linha sai', () => {
    const parsed = parseDelegation('A\nverificar: `make test`\nB')
    expect(parsed.verify).toBe('make test')
    expect(parsed.prompt).toBe('A\nB')
  })

  test('# dentro do comando de verificação não vira tag', () => {
    const parsed = parseDelegation('Corrija o login. #revisao\nverificar: `grep -c #revisao docs/x.md && grep #claude y`')
    expect(parsed.verify).toBe('grep -c #revisao docs/x.md && grep #claude y')
    expect(parsed.prompt).toBe('Corrija o login.')
    expect(parsed.review).toBe(true)
    expect(parsed.forceClaude).toBe(false)
    const only = parseDelegation('Corrija o login.\nverificar: `grep -c #revisao docs/x.md; echo #claude ok`')
    expect(only.verify).toBe('grep -c #revisao docs/x.md; echo #claude ok')
    expect(only.review).toBe(false)
    expect(only.forceClaude).toBe(false)
    expect(only.prompt).toBe('Corrija o login.')
  })

  test('#claude e #revisao saem do prompt', () => {
    expect(parseDelegation('#claude implemente X')).toEqual({
      prompt: 'implemente X', forceClaude: true, review: false, verify: null,
    })
    expect(parseDelegation('Revise o plano. #revisao')).toMatchObject({ prompt: 'Revise o plano.', review: true })
    expect(parseDelegation('Revise isso #revisao.')).toMatchObject({ prompt: 'Revise isso.', review: true })
    expect(parseDelegation('#Revisão leia o diff #claude')).toMatchObject({
      prompt: 'leia o diff', review: true, forceClaude: true,
    })
  })

  test('palavra parecida não é tag', () => {
    const parsed = parseDelegation('use #claudex e a#claude')
    expect(parsed.forceClaude).toBe(false)
    expect(parsed.prompt).toBe('use #claudex e a#claude')
  })

  test('prompt sem nada especial passa intacto', () => {
    expect(parseDelegation('  ler o README\n  e resumir')).toEqual({
      prompt: '  ler o README\n  e resumir', forceClaude: false, review: false, verify: null,
    })
  })
})

describe('geminiCall', () => {
  test('tarefa de escrita em medio vai ao Hydrogen high com escalonamento', () => {
    expect(call({})).toEqual({
      model: 'gemini-4-hydrogen-high', mode: 'escrita', verify: null,
      escalation: ['gemini-4-neon-high'], review: false, originalType: 'general-purpose',
    })
  })

  test('verificar vai para a chamada de escrita', () => {
    expect(call({}, 'implemente o parser\nverificar: `npm test`')?.verify).toBe('npm test')
  })

  test('Explore em leve: leitura, sem escalonamento', () => {
    expect(call({ subagentType: 'Explore', model: 'haiku' }, 'achar o token')).toMatchObject({
      model: 'gemini-4-hydrogen-medium', mode: 'leitura', escalation: [], originalType: 'Explore',
    })
  })

  test('verificar é ignorado em leitura', () => {
    expect(call({ subagentType: 'Explore', model: 'haiku' }, 'achar o token\nverificar: `ls`')?.verify).toBe(null)
  })

  test('subagent_type ausente conta como general-purpose', () => {
    expect(call({ subagentType: undefined })).toMatchObject({ originalType: 'general-purpose', mode: 'escrita' })
  })

  test('a cadeia não repete o modelo do próprio nível', () => {
    expect(call({ model: 'opus' }, 'implemente o parser')?.escalation).toEqual([])
  })

  test('agente fora de geminiAgents fica no Claude', () => {
    expect(call({ subagentType: 'web-fetch' })).toBe(null)
  })

  test('#claude força o Claude', () => {
    expect(call({}, '#claude implemente o parser')).toBe(null)
  })

  test('alvo do nível Claude: sem chamada', () => {
    expect(call({ model: 'opus', effort: 'max' })).toBe(null)
  })

  test('fork e fora da tabela: sem chamada', () => {
    const input = { ...BASE, subagentType: 'fork' }
    expect(geminiCall(input, { kind: 'fork' }, parsedOf('x'), DEFAULT_CONFIG, false)).toBe(null)
    const fora: RouteDecision = { kind: 'fora', model: 'fable' }
    expect(geminiCall(BASE, fora, parsedOf('x'), DEFAULT_CONFIG, false)).toBe(null)
  })

  test('revisão: neon xhigh em leitura, pela tag ou pelo turno', () => {
    const expected = {
      model: 'gemini-4-neon-xhigh', mode: 'leitura', verify: null, escalation: [], review: true,
    }
    expect(call({}, 'Revise o plano #revisao')).toMatchObject(expected)
    expect(call({}, 'Revise o plano', true)).toMatchObject(expected)
  })

  test('revisão vale mesmo com nível Claude, mas não com #claude nem fora de geminiAgents', () => {
    expect(call({ model: 'opus', effort: 'max' }, 'Revise o plano #revisao')).toMatchObject({ review: true })
    expect(call({}, '#claude Revise o plano #revisao')).toBe(null)
    expect(call({ subagentType: 'auditor' }, 'Revise o plano #revisao')).toBe(null)
  })

  test('geminiAgents configurável', () => {
    const config = cloneConfig(DEFAULT_CONFIG)
    config.geminiAgents = ['auditor']
    expect(call({ subagentType: 'auditor', model: 'haiku' }, 'ler tudo', false, config)).toMatchObject({
      originalType: 'auditor', mode: 'leitura',
    })
    expect(call({}, 'implemente o parser', false, config)).toBe(null)
  })
})

describe('bridgeHeader', () => {
  const full: GeminiCall = {
    model: 'gemini-4-hydrogen-high', mode: 'escrita', verify: 'npm test | tail -5',
    escalation: ['gemini-4-neon-high', 'gemini-4-neon-xhigh'], review: false, originalType: 'general-purpose',
  }

  test('uma chave por linha dentro de <gemini-run>', () => {
    expect(bridgeHeader(full)).toBe(
      [
        '<gemini-run>',
        'modelo: gemini-4-hydrogen-high',
        'modo: escrita',
        'verificar: npm test | tail -5',
        'escalar: gemini-4-neon-high,gemini-4-neon-xhigh',
        'revisao: nao',
        'tipo: general-purpose',
        '</gemini-run>',
      ].join('\n'),
    )
  })

  test('sem verificação nem cadeia, as linhas somem; revisão aparece', () => {
    const text = bridgeHeader({ ...full, mode: 'leitura', verify: null, escalation: [], review: true })
    expect(text).not.toContain('verificar:')
    expect(text).not.toContain('escalar:')
    expect(text).toContain('revisao: sim')
  })
})
