import type { On } from 'claude-code'
import { describe, expect, mock, test } from 'claude-code/testing'

/** Níveis todos no Claude: os testes de roteamento por modelo/effort não dependem do Gemini. */
const CLAUDE_STORE = {
  config: {
    tiers: {
      leve: { model: 'haiku', effort: 'high' },
      medio: { model: 'sonnet', effort: 'high' },
      pesado: { model: 'opus', effort: 'high' },
      maximo: { model: 'opus', effort: 'max' },
    },
  },
}

const USAGE = { input_tokens: 1, output_tokens: 1, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 }

type Seen = Record<string, unknown>

/** Fundo da cadeia de tool.call: guarda o que chegou ao "motor" depois do mod. */
function captureAgent(on: On): Seen[] {
  const seen: Seen[] = []
  on('tool.call', { tool: 'Agent' }, ($, e) => {
    seen.push(e as unknown as Seen)
    return { result: { status: 'completed' } as never }
  })
  return seen
}

function captureToasts(on: On): string[] {
  const toasts: string[] = []
  on('ui.toast', ($, e) => {
    toasts.push(e.text)
    return { value: undefined }
  })
  return toasts
}

function agent(fields: Record<string, unknown>) {
  return { tool: 'Agent' as const, tool_use_id: 't1', description: 'tarefa', prompt: 'olhar o código', ...fields } as never
}

function classifierSays(on: On, text: string) {
  on('model.complete', () => ({ value: { isAnswered: true as const, text, usage: USAGE } }))
}

function turnEnd(fields: Record<string, unknown>) {
  return { answer: '', durationMs: 1, isAborted: false, turnId: 'turn-1', reason: 'answer', ...fields } as never
}

function routeCommand(args: string) {
  return { command: 'route', args, origin: { kind: 'composer' as const }, presentation: { isFullscreen: false, columns: 120 } } as never
}

describe('tool.call de Agent', () => {
  test('principal escolhe haiku para Explore: haiku/high e toast', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    await $.tool.call(agent({ subagent_type: 'Explore', description: 'achar token', model: 'haiku' }))
    expect(seen[0]).toMatchObject({ model: 'haiku', effort: 'high' })
    expect(toasts).toContain('→ haiku/high · "achar token" · principal')
  })

  test('palavra pesada eleva a opus/high', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    await $.tool.call(agent({ prompt: 'corrigir o deadlock no worker', model: 'sonnet' }))
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'high' })
  })

  test('sem model: o classificador decide', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    classifierSays(on, 'pesado')
    const seen = captureAgent(on)
    await $.tool.call(agent({}))
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'high' })
  })

  test('classificador com resposta inválida: reserva medio', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    classifierSays(on, 'não sei')
    const seen = captureAgent(on)
    await $.tool.call(agent({}))
    expect(seen[0]).toMatchObject({ model: 'sonnet', effort: 'high' })
  })

  test('fork passa intacto', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    await $.tool.call(agent({ subagent_type: 'fork' }))
    expect(seen[0]?.model).toBe(undefined)
    expect(seen[0]?.effort).toBe(undefined)
  })

  test('erro interno: a chamada segue intacta', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    await $.tool.call(agent({ subagent_type: 42, model: 'opus' }))
    expect(seen[0]?.model).toBe('opus')
    expect(seen[0]?.effort).toBe(undefined)
    expect(toasts).toContain('subagent-routing: erro, seguiu sem roteamento')
  })

  test('falha ao montar o aviso não desfaz o roteamento nem conta estatística', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'opus', description: undefined }))
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'high' })
    const out = await $.command.run(routeCommand('stats'))
    expect(out.text).toContain(`${'pesado'.padEnd(16)}${'0'.padStart(8)}${'0'.padStart(8)}`)
  })

  test('classificador pede resposta curta', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    let asked: Record<string, unknown> = {}
    on('model.complete', ($, e) => {
      asked = e as unknown as Record<string, unknown>
      return { value: { isAnswered: true as const, text: 'leve', usage: USAGE } }
    })
    captureAgent(on)
    await $.tool.call(agent({}))
    expect(asked).toMatchObject({ model: 'haiku', effort: 'low', maxTokens: 256 })
  })

  test('delegações em paralelo: cada uma roteada e todas contadas', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    await Promise.all([
      $.tool.call(agent({ tool_use_id: 'p1', subagent_type: 'Explore', model: 'haiku' })),
      $.tool.call(agent({ tool_use_id: 'p2', subagent_type: 'Explore', model: 'haiku' })),
      $.tool.call(agent({ tool_use_id: 'p3', model: 'sonnet', prompt: 'corrigir o deadlock no worker' })),
    ])
    const byId = Object.fromEntries(seen.map(e => [e.tool_use_id, e.model]))
    expect(byId).toEqual({ p1: 'haiku', p2: 'haiku', p3: 'opus' })
    const out = await $.command.run(routeCommand('stats'))
    expect(out.text).toContain(`${'leve'.padEnd(16)}${'2'.padStart(8)}${'2'.padStart(8)}`)
    expect(out.text).toContain(`${'pesado'.padEnd(16)}${'1'.padStart(8)}${'1'.padStart(8)}`)
  })

  test('estatísticas acumuladas vão para o store', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    captureAgent(on)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    const out = await $.command.run(routeCommand('stats'))
    // linha "leve": 1 na sessão (estado) e 1 no total (store)
    expect(out.text).toContain(`${'leve'.padEnd(16)}${'1'.padStart(8)}${'1'.padStart(8)}`)
  })
})

describe('prompt.submit', () => {
  test('tag força o nível do turno e some do texto', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    let submitted = ''
    on('prompt.submit', ($, e) => {
      submitted = e.text
      return { text: e.text }
    })
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'olha isso #pesado', origin: { kind: 'composer' }, wait: false } as never)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(submitted).toBe('olha isso')
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'high' })
  })

  test('o fim do turno principal limpa a tag', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.submit', ($, e) => ({ text: e.text }))
    on('turn.complete', () => ({ text: '' }))
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'a #pesado', origin: { kind: 'composer' }, wait: false } as never)
    await $.turn.complete(turnEnd({}))
    await $.prompt.submit({ text: 'b', origin: { kind: 'composer' }, wait: false } as never)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(seen[0]).toMatchObject({ model: 'haiku' })
  })

  test('tag não vaza para um turno seguinte que a pessoa não digitou', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.submit', ($, e) => ({ text: e.text }))
    on('turn.complete', () => ({ text: '' }))
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'resume isso #leve', origin: { kind: 'composer' }, wait: false } as never)
    await $.turn.complete(turnEnd({}))
    await $.prompt.submit({ text: 'agente terminou', origin: { kind: 'task-notification' }, wait: false } as never)
    await $.tool.call(agent({ model: 'haiku', prompt: 'corrigir o deadlock no worker' }))
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'high' })
  })

  test('o fim do turno de um subagente não limpa a tag', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.submit', ($, e) => ({ text: e.text }))
    on('turn.complete', () => ({ text: '' }))
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'a #pesado', origin: { kind: 'composer' }, wait: false } as never)
    await $.turn.complete(turnEnd({ agentId: 'sub-1' }))
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(seen[0]).toMatchObject({ model: 'opus' })
  })

  test('prompt sem tag digitado no meio do turno não limpa a tag', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.submit', ($, e) => ({ text: e.text }))
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'a #pesado', origin: { kind: 'composer' }, wait: false } as never)
    await $.prompt.submit({ text: 'e mais isso', origin: { kind: 'composer' }, wait: false, turnId: 't1' } as never)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(seen[0]).toMatchObject({ model: 'opus' })
  })

  test('origem que não é a pessoa não define nem remove tag', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    let submitted = ''
    on('prompt.submit', ($, e) => {
      submitted = e.text
      return { text: e.text }
    })
    const seen = captureAgent(on)
    await $.prompt.submit({ text: 'agente terminou #max', origin: { kind: 'task-notification' }, wait: false } as never)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(submitted).toBe('agente terminou #max')
    expect(seen[0]).toMatchObject({ model: 'haiku' })
  })
})

describe('prompt.compose', () => {
  const COMPOSE = {
    model: 'claude-sonnet-5-5', promptModel: 'claude-sonnet-5-5', surfaces: ['terminal'],
    outputStyle: null, traits: [],
  }

  test('injeta a política quando a requisição oferece Agent', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.compose', () => ({ sections: [{ id: 'base', text: 'base', scope: 'shared' as const }] }))
    const result = await $.prompt.compose({ ...COMPOSE, tools: ['Agent', 'Read'] } as never)
    expect(result.sections.map(s => s.id)).toEqual(['base', 'subagent-routing:policy'])
  })

  test('não injeta sem a ferramenta Agent', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    on('prompt.compose', () => ({ sections: [{ id: 'base', text: 'base', scope: 'shared' as const }] }))
    const result = await $.prompt.compose({ ...COMPOSE, tools: ['Read'] } as never)
    expect(result.sections.map(s => s.id)).toEqual(['base'])
  })
})

describe('/route', () => {
  test('eco rebaixa a escolha do modelo principal', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    const out = await $.command.run(routeCommand('eco'))
    expect(out.text).toContain('Modo eco')
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'sonnet' }))
    expect(seen[0]).toMatchObject({ model: 'haiku', effort: 'high' })
  })

  test('set grava a config e vale na próxima delegação', async ($, on) => {
    mock.store(on, CLAUDE_STORE)
    const seen = captureAgent(on)
    await $.command.run(routeCommand('set leve haiku/low'))
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    expect(seen[0]).toMatchObject({ model: 'haiku', effort: 'low' })
  })

  test('config inválida no store: usa o padrão e avisa uma vez', async ($, on) => {
    mock.store(on, { config: { tiers: { leve: { model: 'gpt', effort: 'x' } } } })
    const toasts = captureToasts(on)
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.tool.call(agent({ subagent_type: 'Explore', model: 'haiku' }))
    // o nível inválido volta ao padrão (Gemini): a chamada vai à ponte
    await runBridge($, seen[0])
    expect(argOf(spawned[0], '--modelo')).toBe('gemini-4-hydrogen-medium')
    expect(toasts.filter(t => t.includes('configuração com campos inválidos'))).toHaveLength(1)
  })
})

const GEMINI_TOOL = 'mcp__subagent-routing__gemini_run'
const WRITE_PROMPT = 'Implementar o botão de sair na tela de perfil.\nverificar: `npm test -- --grep "a b" | tail -5`'
const ENGINE_JSON = '{"modelo":"gemini-4-hydrogen-high","modo":"escrita","status":"concluido","escalar":false}'

function ranOf(e: Seen): string {
  return String(e.prompt)
}

/** O id que o hook pôs no cabeçalho da ponte. */
function idOf(e: Seen | undefined): string {
  return /^id: (\S+)$/m.exec(String(e?.prompt))?.[1] ?? ''
}

type Spawned = { argv: readonly string[]; input: string | undefined }

function engineSays(on: On, stdout: string, code: number | null = 0): Spawned[] {
  const spawned: Spawned[] = []
  on('process.spawn', async function* (_$, e) {
    spawned.push({ argv: e.argv, input: e.input })
    for (const text of [stdout.slice(0, 10), stdout.slice(10)]) {
      if (text !== '') yield { stream: 'stdout' as const, text }
    }
    return { value: { code, signal: null } }
  })
  return spawned
}

/** A ponte chamando a ferramenta com o id do cabeçalho, de dentro do subagente. */
function bridgeCall(id: string, fields: Record<string, unknown> = {}) {
  return { tool: GEMINI_TOOL, tool_use_id: 'g1', id, agentId: 'ponte-1', ...fields } as never
}

async function runBridge($: { tool: { call: (input: never) => Promise<unknown> } }, e: Seen | undefined): Promise<Record<string, unknown>> {
  const out = (await $.tool.call(bridgeCall(idOf(e)))) as { result?: unknown }
  return JSON.parse(String(out.result)) as Record<string, unknown>
}

function argOf(spawned: Spawned | undefined, flag: string): string | undefined {
  const argv = spawned?.argv ?? []
  const index = argv.indexOf(flag)
  return index === -1 ? undefined : argv[index + 1]
}

describe('tool.call de Agent com o Gemini', () => {
  test('nível Gemini reescreve para a ponte; o cabeçalho leva só o id e o motor recebe a chamada guardada', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet', description: 'sair do perfil' }))
    expect(seen[0]).toMatchObject({ subagent_type: 'subagent-routing:gemini', model: 'haiku', effort: 'low' })
    const prompt = ranOf(seen[0] ?? {})
    expect(prompt.startsWith('<gemini-run>\nid: ')).toBe(true)
    expect(prompt).not.toContain('modelo:')
    expect(prompt).not.toContain('verificar:')
    expect(prompt.endsWith('Implementar o botão de sair na tela de perfil.')).toBe(true)
    expect(toasts).toContain('→ gemini-4-hydrogen-high · "sair do perfil" · principal')
    const out = await runBridge($, seen[0])
    expect(out).toMatchObject({ status: 'concluido' })
    expect(spawned[0]?.argv.slice(1)).toEqual([
      '--modelo', 'gemini-4-hydrogen-high',
      '--modo', 'escrita',
      '--verificar', 'npm test -- --grep "a b" | tail -5',
      '--escalar', 'gemini-4-neon-high',
      '--timeout-execucao', '1200',
      '--timeout-total', '3600',
    ])
    expect(spawned[0]?.input).toBe('Implementar o botão de sair na tela de perfil.')
  })

  test('o id vale uma vez só; id desconhecido e chamada fora de um subagente são recusados sem rodar o motor', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    const id = idOf(seen[0])
    const fromMain = JSON.parse(String(((await $.tool.call(bridgeCall(id, { agentId: undefined }))) as { result?: unknown }).result))
    expect(fromMain).toMatchObject({ status: 'falhou', escalar: true })
    expect(spawned).toHaveLength(0)
    await runBridge($, seen[0])
    expect(spawned).toHaveLength(1)
    const again = await runBridge($, seen[0])
    expect(again).toMatchObject({ status: 'falhou', escalar: true })
    expect(String(again.motivo)).toContain('id')
    const unknown = JSON.parse(String(((await $.tool.call(bridgeCall('nao-existe'))) as { result?: unknown }).result))
    expect(unknown).toMatchObject({ status: 'falhou', escalar: true })
    expect(spawned).toHaveLength(1)
  })

  test('isolation pedida fica no Claude do nível', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet', isolation: 'worktree' }))
    expect(seen[0]).toMatchObject({ model: 'sonnet', effort: 'high', isolation: 'worktree' })
    expect(seen[0]?.subagent_type).toBe(undefined)
  })

  test('#claude vai ao Claude do nível', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    await $.tool.call(agent({ prompt: '#claude Implementar o botão de sair', model: 'sonnet', description: 'sair' }))
    expect(seen[0]).toMatchObject({ model: 'sonnet', effort: 'high', prompt: 'Implementar o botão de sair' })
    expect(seen[0]?.subagent_type).toBe(undefined)
    expect(toasts.some(t => t.includes('#claude'))).toBe(true)
  })

  test('#claude mantém a linha verificar para o subagente Claude', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    await $.tool.call(agent({ prompt: `#claude ${WRITE_PROMPT}`, model: 'sonnet' }))
    expect(ranOf(seen[0] ?? {})).toBe('Implementar o botão de sair na tela de perfil.\nverificar: `npm test -- --grep "a b" | tail -5`')
  })

  test('maximo segue no Claude', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    await $.tool.call(agent({ prompt: 'Implementar o botão', model: 'opus', effort: 'max' }))
    expect(seen[0]).toMatchObject({ model: 'opus', effort: 'max' })
    expect(seen[0]?.subagent_type).toBe(undefined)
    expect(ranOf(seen[0] ?? {})).toBe('Implementar o botão')
  })

  test('agente especializado fica no Claude', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    await $.tool.call(agent({ subagent_type: 'web-fetch', model: 'sonnet', prompt: 'ler a página' }))
    expect(seen[0]).toMatchObject({ subagent_type: 'web-fetch', model: 'sonnet', effort: 'high', prompt: 'ler a página' })
  })

  test('chamada da ponte não é re-roteada', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    const call = agent({ subagent_type: 'subagent-routing:gemini', model: 'haiku', effort: 'low', prompt: '<gemini-run>\n</gemini-run>' })
    await $.tool.call(call)
    expect(seen[0]).toMatchObject({ subagent_type: 'subagent-routing:gemini', model: 'haiku', effort: 'low', prompt: '<gemini-run>\n</gemini-run>' })
    expect(toasts).toEqual([])
  })

  test('a decisão enxerga o prompt sem a linha verificar (palavra pesada do comando não eleva)', async ($, on) => {
    mock.store(on)
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.tool.call(agent({ model: 'haiku', prompt: 'Resumir o README.\nverificar: `grep deadlock docs/x.md`' }))
    await runBridge($, seen[0])
    expect(argOf(spawned[0], '--modelo')).toBe('gemini-4-hydrogen-medium')
    // com a linha verificar, a delegação é de escrita mesmo sem verbo de escrita
    expect(argOf(spawned[0], '--modo')).toBe('escrita')
  })

  test('#revisao do usuário vale no turno e some do texto', async ($, on) => {
    mock.store(on)
    let submitted = ''
    on('prompt.submit', ($, e) => {
      submitted = e.text
      return { text: e.text }
    })
    on('turn.complete', () => ({ text: '' }))
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.prompt.submit({ text: 'revise o plano #revisao', origin: { kind: 'composer' }, wait: false } as never)
    expect(submitted).toBe('revise o plano')
    await $.tool.call(agent({ model: 'haiku', prompt: 'Revisar o plano.' }))
    await runBridge($, seen[0])
    expect(argOf(spawned[0], '--modelo')).toBe('gemini-4-neon-xhigh')
    expect(spawned[0]?.argv).toContain('--revisao')
    await $.turn.complete(turnEnd({}))
    await $.tool.call(agent({ model: 'haiku', prompt: 'Revisar o plano.' }))
    await runBridge($, seen[1])
    expect(argOf(spawned[1], '--modelo')).toBe('gemini-4-hydrogen-medium')
  })

  test('#revisao do usuário no meio da prosa não é tag', async ($, on) => {
    mock.store(on)
    let submitted = ''
    on('prompt.submit', ($, e) => {
      submitted = e.text
      return { text: e.text }
    })
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    const text = 'veja o plano\ncomo combinamos, a tag #revisao não deve valer aqui'
    await $.prompt.submit({ text, origin: { kind: 'composer' }, wait: false } as never)
    expect(submitted).toBe(text)
    await $.tool.call(agent({ model: 'haiku', prompt: 'Revisar o plano.' }))
    await runBridge($, seen[0])
    expect(argOf(spawned[0], '--modelo')).toBe('gemini-4-hydrogen-medium')
  })

  test('#revisao e nível juntos: as duas tags valem e saem do texto', async ($, on) => {
    mock.store(on)
    let submitted = ''
    on('prompt.submit', ($, e) => {
      submitted = e.text
      return { text: e.text }
    })
    const seen = captureAgent(on)
    const spawned = engineSays(on, ENGINE_JSON)
    await $.prompt.submit({ text: 'olhe #pesado isso #revisao', origin: { kind: 'composer' }, wait: false } as never)
    expect(submitted).toBe('olhe isso')
    await $.tool.call(agent({ model: 'haiku', prompt: 'Revisar o plano.' }))
    await runBridge($, seen[0])
    expect(argOf(spawned[0], '--modelo')).toBe('gemini-4-neon-xhigh')
  })
})

const QUOTA_JSON = '{"modelo":"gemini-4-hydrogen-high","modo":"escrita","status":"falhou","motivo":"cota do Gemini esgotada","escalar":true}'
const LOGIN_JSON = '{"modelo":"gemini-4-hydrogen-high","modo":"escrita","status":"falhou","motivo":"agy sem login (rode agy e entre na conta)","escalar":true}'

function sessionStartMocks(on: On, missing: string[] = [], isToolRegisterFailing = false) {
  on('command.register', async (_$, e) => ({ value: { command: e.name } }))
  on('tool.register', async (_$, e) => {
    if (isToolRegisterFailing) throw new Error('recusado')
    return { value: { tool: `mcp__subagent-routing__${e.name}` } }
  })
  on('agent.register', async (_$, e) => ({ value: { type: `subagent-routing:${e.name}` } as never }))
  on('process.run', async (_$, e) => {
    const isMissing = missing.some(name => e.argv.join(' ').includes(`command -v ${name}`))
    return { value: { exitCode: isMissing ? 1 : 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('session.start', async (_$, e) => ({ cwd: e.cwd }))
}

const START = { cwd: '/tmp', surface: 'terminal', isInteractive: true } as never

describe('Gemini indisponível', () => {
  test('agy ausente no início da sessão: delegações vão ao Claude do nível, com um toast só', async ($, on) => {
    mock.store(on)
    sessionStartMocks(on, ['agy'])
    const seen = captureAgent(on)
    const toasts = captureToasts(on)
    await $.session.start(START)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[0]).toMatchObject({ model: 'sonnet', effort: 'high' })
    expect(seen[0]?.subagent_type).toBe(undefined)
    expect(seen[1]?.subagent_type).toBe(undefined)
    expect(toasts.filter(t => t.includes('Gemini desligado'))).toHaveLength(1)
    expect(toasts.find(t => t.includes('Gemini desligado'))).toContain('agy')
  })

  test('bwrap ausente também desliga', async ($, on) => {
    mock.store(on)
    sessionStartMocks(on, ['bwrap'])
    const seen = captureAgent(on)
    await $.session.start(START)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[0]?.subagent_type).toBe(undefined)
  })

  test('registro da ferramenta falhou: desliga', async ($, on) => {
    mock.store(on)
    sessionStartMocks(on, [], true)
    const seen = captureAgent(on)
    await $.session.start(START)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[0]?.subagent_type).toBe(undefined)
  })

  test('tudo presente no início: segue no Gemini', async ($, on) => {
    mock.store(on)
    sessionStartMocks(on)
    const seen = captureAgent(on)
    await $.session.start(START)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[0]?.subagent_type).toBe('subagent-routing:gemini')
  })

  test('cota esgotada: Claude por uma hora, depois volta ao Gemini', async ($, on) => {
    const clock = mock.clock(on, { now: 1_000_000 })
    mock.store(on)
    const seen = captureAgent(on)
    engineSays(on, QUOTA_JSON)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    await runBridge($, seen[0])
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[1]?.subagent_type).toBe(undefined)
    expect(seen[1]).toMatchObject({ model: 'sonnet', effort: 'high' })
    await clock.advance(61 * 60 * 1000)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[2]?.subagent_type).toBe('subagent-routing:gemini')
  })

  test('sem login: Claude até o fim da sessão', async ($, on) => {
    const clock = mock.clock(on, { now: 1_000_000 })
    mock.store(on)
    const seen = captureAgent(on)
    engineSays(on, LOGIN_JSON)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    await runBridge($, seen[0])
    await clock.advance(5 * 60 * 60 * 1000)
    await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet' }))
    expect(seen[1]?.subagent_type).toBe(undefined)
  })
})

/** Delegação de escrita roteada à ponte; devolve o que o hook mandou adiante. */
async function delegate($: { tool: { call: (input: never) => Promise<unknown> } }, on: On, fields: Record<string, unknown> = {}): Promise<Seen | undefined> {
  const seen = captureAgent(on)
  await $.tool.call(agent({ prompt: WRITE_PROMPT, model: 'sonnet', ...fields }))
  return seen[0]
}

function geminiRun(e: Seen | undefined) {
  return bridgeCall(idOf(e))
}

describe('ferramenta gemini_run', () => {
  test('chama o motor com o verificar intacto e responde o JSON dele', async ($, on) => {
    mock.store(on)
    const spawned = engineSays(on, ENGINE_JSON)
    const out = await $.tool.call(geminiRun(await delegate($, on)))
    expect(out).toMatchObject({ result: ENGINE_JSON })
    const { argv } = spawned[0] ?? { argv: [] }
    expect(argv[0]?.endsWith('/bin/gemini-run')).toBe(true)
    expect(argOf(spawned[0], '--verificar')).toBe('npm test -- --grep "a b" | tail -5')
  })

  test('revisão liga --revisao e os timeouts vêm da config', async ($, on) => {
    mock.store(on)
    const spawned = engineSays(on, ENGINE_JSON)
    const seen = captureAgent(on)
    await $.command.run(routeCommand('defaults'))
    await $.tool.call(agent({ prompt: 'Revisar o plano. #revisao', model: 'haiku' }))
    await $.tool.call(geminiRun(seen[0]))
    expect(spawned[0]?.argv.slice(1)).toEqual([
      '--modelo', 'gemini-4-neon-xhigh', '--modo', 'leitura', '--revisao',
      '--timeout-execucao', '1200', '--timeout-total', '3600',
    ])
  })

  test('motor ausente vira JSON de escalonamento', async ($, on) => {
    mock.store(on)
    on('process.spawn', async function* () {
      throw new Error('spawn gemini-run ENOENT')
    })
    const out = await $.tool.call(geminiRun(await delegate($, on)))
    const text = String((out as { result?: unknown }).result)
    expect(text).toContain('"escalar":true')
    expect(JSON.parse(text)).toMatchObject({ status: 'falhou', escalar: true })
    expect(JSON.parse(text).motivo).toContain('gemini-run')
  })

  test('saída que não é JSON vira JSON de escalonamento', async ($, on) => {
    mock.store(on)
    engineSays(on, 'oops: não é json')
    const parsed = JSON.parse(String(((await $.tool.call(geminiRun(await delegate($, on)))) as { result?: unknown }).result))
    expect(parsed).toMatchObject({ status: 'falhou', escalar: true })
  })

  test('motor com código de saída de uso errado vira JSON de escalonamento', async ($, on) => {
    mock.store(on)
    engineSays(on, '', 2)
    const parsed = JSON.parse(String(((await $.tool.call(geminiRun(await delegate($, on)))) as { result?: unknown }).result))
    expect(parsed).toMatchObject({ status: 'falhou', escalar: true })
    expect(parsed.motivo).toContain('2')
  })

  test('entrada inválida da ponte vira JSON de escalonamento sem rodar o motor', async ($, on) => {
    mock.store(on)
    const spawned = engineSays(on, ENGINE_JSON)
    const parsed = JSON.parse(String(((await $.tool.call(bridgeCall('', { id: 42 }))) as { result?: unknown }).result))
    expect(parsed).toMatchObject({ status: 'falhou', escalar: true })
    expect(spawned).toHaveLength(0)
  })
})

describe('session.start', () => {
  test('registra a ferramenta gemini_run e a ponte', async ($, on) => {
    mock.store(on)
    const tools: Record<string, unknown>[] = []
    const agents: Record<string, unknown>[] = []
    on('command.register', async (_$, e) => ({ value: { command: e.name } }))
    on('tool.register', async (_$, e) => {
      tools.push(e as unknown as Record<string, unknown>)
      return { value: { tool: `mcp__subagent-routing__${e.name}` } }
    })
    on('agent.register', async (_$, e) => {
      agents.push(e as unknown as Record<string, unknown>)
      return { value: { type: `subagent-routing:${e.name}` } as never }
    })
    on('session.start', async (_$, e) => ({ cwd: e.cwd }))
    await $.session.start({ cwd: '/tmp', surface: 'terminal', isInteractive: true })
    expect(tools[0]).toMatchObject({ name: 'gemini_run', isDeferred: false })
    expect(tools[0]?.inputSchema).toMatchObject({ required: ['id'] })
    expect(agents[0]).toMatchObject({
      name: 'gemini', model: 'haiku', effort: 'low', maxTurns: 3, tools: [GEMINI_TOOL],
    })
    expect(String(agents[0]?.prompt)).toContain('<gemini-run>')
  })
})
