/** Times are shown in UTC, because statement periods are defined in UTC. */
export function formatDateTime(time: Date): string {
  const iso = time.toISOString()
  return `${iso.slice(0, 10)} ${iso.slice(11, 19)} UTC`
}
