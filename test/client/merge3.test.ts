import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { merge3 } from '../../src/lib/merge3'
import { mergeReview } from '../../src/activity/review'

// The iOS app merges the same files by the same rules, so its tests
// (ios/DeckleKit/Tests) read these cases from the same place.
const cases = JSON.parse(readFileSync('ios/DeckleKit/Tests/DeckleKitTests/Fixtures/merge.json', 'utf8')) as {
  name: string
  base: unknown
  mine: unknown
  theirs: unknown
  expected: unknown
}[]

describe('merge3', () => {
  it.each(cases)('$name', ({ base, mine, theirs, expected }) => {
    expect(merge3(base, mine, theirs)).toEqual(expected)
  })
})

describe('mergeReview', () => {
  it('keeps the later watermark when both devices signed work off', () => {
    const at = (reviewedThrough: number, reviewed: string[] = []) => ({ version: 1 as const, reviewedThrough, reviewed })
    expect(mergeReview(at(1), at(5), at(9, ['x']))).toEqual(at(9, ['x']))
    // Un-reviewing here lowers it on purpose.
    expect(mergeReview(at(5), at(3), at(5))).toEqual(at(3))
  })
})
