// The uneven line handmade paper has where it was never trimmed: the top edge
// of the next sheet, laid over whatever is above it. The Deckle website joins
// its sections with this same edge (its src/lib/deckle.mjs), so the shape is
// kept in step with it.

const WIDTH = 1920
const HEIGHT = 96

/** Four waves of falling size; roughly -1 to 1 for a distance along the edge. */
const deckle = (x: number) =>
  0.52 * Math.sin(x / 148) +
  0.27 * Math.sin(x / 61 + 1.3) +
  0.13 * Math.sin(x / 23 + 4) +
  0.08 * Math.sin(x / 9.5 + 2)

function sheetPath(): string {
  let d = ''
  for (let x = 0; x <= WIDTH; x += 6) {
    d += `${d ? 'L' : 'M'}${x} ${(HEIGHT / 2 + 16 * deckle(x)).toFixed(1)}`
  }
  return `${d}V${HEIGHT + 1}H0Z`
}

const PATH = sheetPath()

export default function DeckleEdge({ className }: { className: string }) {
  return (
    <svg
      className={className}
      viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <path fill="currentColor" d={PATH} />
    </svg>
  )
}
