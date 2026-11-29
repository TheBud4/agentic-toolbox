import { expect, test } from 'claude-code/testing'

import { extractReview, extractTag } from '../hooks/tags'

test('tag no fim', () => {
  expect(extractTag('corrige isso #pesado')).toEqual({ text: 'corrige isso', tag: 'pesado', count: 1 })
})

test('tag no meio, com acento e maiúsculas', () => {
  expect(extractTag('faça #MÉDIO agora')).toEqual({ text: 'faça agora', tag: 'medio', count: 1 })
})

test('várias tags: vale a última', () => {
  expect(extractTag('#leve olha #max isso')).toEqual({ text: 'olha isso', tag: 'maximo', count: 2 })
})

test('pontuação logo depois ainda é tag e não sobra espaço solto', () => {
  expect(extractTag('veja isso #max.')).toEqual({ text: 'veja isso.', tag: 'maximo', count: 1 })
  expect(extractTag('#leve, olha isso')).toEqual({ text: ', olha isso', tag: 'leve', count: 1 })
})

test('prompt que é só a tag mantém o texto original', () => {
  expect(extractTag('#max')).toEqual({ text: '#max', tag: 'maximo', count: 1 })
})

test('texto parecido com tag não é tag', () => {
  const text = 'ajuste o css #max-width e a#leve, veja a issue #123'
  expect(extractTag(text)).toEqual({ text, tag: null, count: 0 })
})

test('tag em linha própria', () => {
  expect(extractTag('linha 1\n#pesado\nlinha 3')).toEqual({ text: 'linha 1\n\nlinha 3', tag: 'pesado', count: 1 })
})

test('tag não destrói a indentação do resto do prompt', () => {
  const code = 'conserta:\n```py\ndef f():\n    if x:\n        return 1\n```'
  expect(extractTag(`#pesado ${code}`)).toEqual({ text: code, tag: 'pesado', count: 1 })
  expect(extractTag(`${code}\n#max`).text).toBe(code)
})

test('#revisao do usuário: primeira linha não vazia ou linha só dela, fora de bloco de código', () => {
  expect(extractReview('revise o plano #revisao')).toEqual({ text: 'revise o plano', isReview: true })
  expect(extractReview('revise o plano\n#revisao')).toEqual({ text: 'revise o plano', isReview: true })
  const prose = 'veja o plano\na tag #revisao em prosa não vale'
  expect(extractReview(prose)).toEqual({ text: prose, isReview: false })
  const fenced = 'olhe:\n```\n#revisao\n```'
  expect(extractReview(fenced)).toEqual({ text: fenced, isReview: false })
})
