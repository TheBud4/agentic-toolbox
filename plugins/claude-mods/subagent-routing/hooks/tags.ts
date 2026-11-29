import type { RouteTier } from '../types'
import { parseTier } from './tiers'

const WORDS = 'leve|medio|médio|pesado|max|maximo|máximo'
// Tag colada em pontuação leva junto os espaços de antes ("isso #max." vira "isso.");
// nas outras, leva os espaços de depois.
const TAG = new RegExp(`[ \\t]+#(${WORDS})(?=[.,;:!?])|(?<=^|\\s)#(${WORDS})(?=[\\s.,;:!?]|$)[ \\t]*`, 'gi')

export type TagResult = { text: string; tag: RouteTier | null; count: number }

/** Remove as tags de nível do texto; a última vale. Texto que ficaria vazio é mantido. */
export function extractTag(text: string): TagResult {
  let tag: RouteTier | null = null
  let count = 0
  const stripped = text.replace(TAG, (_match: string, beforePunct: string | undefined, word: string | undefined) => {
    count += 1
    tag = parseTier(beforePunct ?? word ?? '')
    return ''
  })
  if (count === 0) return { text, tag: null, count: 0 }

  // Só o fim é aparado: espaços no meio do texto (indentação de código) ficam intactos.
  const cleaned = stripped.trimEnd()
  return { text: cleaned === '' ? text : cleaned, tag, count }
}

const REVIEW_TAG = /[ \t]+#(?:revisao|revisão)(?=[.,;:!?])|(?<=^|\s)#(?:revisao|revisão)(?=[\s.,;:!?]|$)[ \t]*/gi
const FENCE = /^[ \t]*(?:```|~~~)/

/**
 * Remove as tags de `tag` (regex global) só onde elas valem como instrução: na primeira linha não
 * vazia e nas linhas feitas só de tags, nunca dentro de bloco de código cercado. Em qualquer outra
 * linha a tag é prosa ("a tag #claude manda…") e fica. Linha que era só tags some. `onTag` recebe
 * cada trecho removido.
 */
export function stripHeadTags(text: string, tag: RegExp, onTag: (match: string) => void): string {
  const out: string[] = []
  let isInFence = false
  let isFirstSeen = false
  for (const line of text.split('\n')) {
    if (FENCE.test(line)) {
      isInFence = !isInFence
      isFirstSeen = true
      out.push(line)
      continue
    }
    const isBlank = line.trim() === ''
    if (isInFence || isBlank) {
      out.push(line)
      continue
    }
    const isFirst = !isFirstSeen
    isFirstSeen = true
    const isOnlyTags = line.replace(tag, '').trim() === ''
    if (!isFirst && !isOnlyTags) {
      out.push(line)
      continue
    }
    const stripped = line.replace(tag, (match: string) => {
      onTag(match)
      return ''
    })
    if (!isOnlyTags) out.push(stripped)
  }
  return out.join('\n')
}

/** Remove `#revisao` do texto do usuário: só na primeira linha ou numa linha só dela (`stripHeadTags`). */
export function extractReview(text: string): { text: string; isReview: boolean } {
  let isReview = false
  const stripped = stripHeadTags(text, REVIEW_TAG, () => {
    isReview = true
  })
  if (!isReview) return { text, isReview: false }
  const cleaned = stripped.trimEnd()
  return { text: cleaned === '' ? text : cleaned, isReview: true }
}
