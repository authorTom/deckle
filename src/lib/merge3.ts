// Three-way merge for the JSON files a library keeps — tasks, bookmarks, the
// review queue.
//
// One library can be open in several places at once: this tab, another
// browser, the iOS app catching up after a train journey, an agent adding a
// task over MCP. Each holds the whole file and writes the whole file, so
// without a merge the last one to save erases whatever the others added.
//
// `base` is what this client last read or wrote, `mine` what it wants to save,
// `theirs` what is in the library now. Records are matched by id and merged
// field by field, so two people changing different things about the same task
// both keep their change. ios/DeckleKit/Sources/DeckleKit/Merge.swift follows
// the same rules; change them together.

type Json = unknown
type Dict = Record<string, Json>

function isDict(value: Json): value is Dict {
  return !!value && typeof value === 'object' && !Array.isArray(value)
}

function same(a: Json, b: Json): boolean {
  if (a === b) return true
  if (Array.isArray(a) && Array.isArray(b)) {
    return a.length === b.length && a.every((item, i) => same(item, b[i]))
  }
  if (isDict(a) && isDict(b)) {
    const keys = new Set([...Object.keys(a), ...Object.keys(b)])
    return [...keys].every((k) => same(a[k], b[k]))
  }
  return false
}

const idOf = (item: Json): string | null =>
  isDict(item) && typeof item.id === 'string' ? item.id : null

const areRecords = (list: Json[]): boolean => list.every((item) => idOf(item) !== null)
const areScalars = (list: Json[]): boolean => list.every((item) => item === null || typeof item !== 'object')

function mergeRecords(base: Json[], mine: Json[], theirs: Json[]): Json[] {
  const index = (list: Json[]) => new Map(list.map((item) => [idOf(item)!, item]))
  const b = index(base)
  const m = index(mine)
  const t = index(theirs)
  const out: Json[] = []
  // Their order, then whatever is only here.
  for (const id of new Set([...t.keys(), ...m.keys()])) {
    const merged = mergeValue(b.get(id), m.get(id), t.get(id))
    if (merged !== undefined) out.push(merged)
  }
  return out
}

function mergeScalars(base: Json[], mine: Json[], theirs: Json[]): Json[] {
  const removed = new Set(base.filter((item) => !mine.includes(item)))
  const added = mine.filter((item) => !base.includes(item) && !theirs.includes(item))
  return [...theirs.filter((item) => !removed.has(item)), ...added]
}

/** `undefined` stands for "not there", so a removal merges like any other change. */
function mergeValue(base: Json, mine: Json, theirs: Json): Json {
  if (same(mine, theirs) || same(base, theirs)) return mine
  if (same(base, mine)) return theirs
  // Changed on one side, removed on the other: the change is the safer one to keep.
  if (mine === undefined) return theirs
  if (theirs === undefined) return mine

  if (Array.isArray(mine) && Array.isArray(theirs)) {
    const b = Array.isArray(base) ? base : []
    if ([b, mine, theirs].every(areRecords)) return mergeRecords(b, mine, theirs)
    if ([b, mine, theirs].every(areScalars)) return mergeScalars(b, mine, theirs)
    return mine
  }
  if (isDict(mine) && isDict(theirs)) {
    const b = isDict(base) ? base : {}
    const out: Dict = {}
    for (const key of new Set([...Object.keys(theirs), ...Object.keys(mine)])) {
      const merged = mergeValue(b[key], mine[key], theirs[key])
      if (merged !== undefined) out[key] = merged
    }
    return out
  }
  return mine
}

export function merge3<T>(base: T, mine: T, theirs: T): T {
  return mergeValue(base, mine, theirs) as T
}
