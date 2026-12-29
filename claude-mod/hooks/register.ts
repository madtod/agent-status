import type { Register } from 'claude-code'

const KINDS = ['five_hour', 'seven_day']

// Claude reports the plan limits after each turn. Only the percentages, the
// reset times and the time of the reading are saved: no messages, no session.
export const register: Register = on => {
  on('session.measure', async ($, e, next) => {
    const result = await next(e)
    const limits = e.rateLimits
      .filter(limit => KINDS.includes(limit.kind))
      .map(({ kind, percentUsed, resetsAt }) => ({ kind, percentUsed, resetsAt }))
    if (limits.length === 0) return result
    let draft: string | undefined
    try {
      const folder = `${await $.env.get('HOME')}/Library/Application Support/Agent Status`
      draft = `${folder}/.claude-limits-${crypto.randomUUID()}`
      await $.fs.write(draft, JSON.stringify({ updatedAt: new Date().toISOString(), limits }))
      // Moved into place in one step, so a reader never finds half a file.
      await $.fs.rename(draft, `${folder}/claude-limits.json`)
    } catch {
      // A missed reading must never get in the way of the session, or leave its draft behind.
      if (draft) await $.fs.remove(draft).catch(() => {})
    }
    return result
  })
}
