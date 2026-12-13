/** "Nice" round axis ticks covering [min, max]; stays ≥ 0 when the data is. */
export function niceTicks(min: number, max: number, count = 4) {
  const nonNegative = min >= 0
  if (min === max) {
    const pad = Math.abs(min) * 0.1 || 1
    min -= pad
    max += pad
  }
  const rawStep = (max - min) / count
  const magnitude = 10 ** Math.floor(Math.log10(rawStep))
  const normalized = rawStep / magnitude
  const step = (normalized < 1.5 ? 1 : normalized < 3 ? 2 : normalized < 7 ? 5 : 10) * magnitude
  let start = Math.floor(min / step) * step
  if (nonNegative) start = Math.max(0, start)
  const end = Math.ceil(max / step) * step
  const ticks: number[] = []
  for (let i = 0; start + i * step <= end + step / 1e6; i++) {
    ticks.push(Number((start + i * step).toPrecision(12)))
  }
  return ticks
}
