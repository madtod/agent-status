import { expect, mock, test } from 'claude-code/testing'

const context = { windowTokens: 200000 } as never
const limits = [
  { kind: 'five_hour', percentUsed: 9, resetsAt: '2026-12-29T12:40:00.000Z' },
  { kind: 'seven_day', percentUsed: 2.5, resetsAt: '2027-01-04T19:00:00.000Z' },
  { kind: 'spend_limit', percentUsed: 50 },
]

test('saves the two plan limits and nothing else', async ($, on) => {
  mock.env(on, { HOME: '/Users/x' })
  const written: { path: string; text: string }[] = []
  const moved: string[] = []
  on('fs.write', (_, e: any) => { written.push({ path: e.path, text: e.text ?? e.data }); return { value: undefined } as never })
  on('fs.rename', (_, e: any) => { moved.push(e.to); return { value: undefined } as never })
  on('session.measure', (_, e) => ({ changed: e.changed }))

  const result = await $.session.measure({ context, rateLimits: limits, changed: ['rateLimits'] })

  expect(result.changed).toEqual(['rateLimits'])
  expect(written.length).toBe(1)
  const saved = JSON.parse(written[0]!.text)
  expect(Object.keys(saved)).toEqual(['updatedAt', 'limits'])
  expect(saved.limits).toEqual(limits.slice(0, 2))
  expect(moved).toEqual(['/Users/x/Library/Application Support/Agent Status/claude-limits.json'])
})

test('no reading writes nothing', async ($, on) => {
  mock.env(on, { HOME: '/Users/x' })
  let writes = 0
  on('fs.write', () => { writes++; return { value: undefined } as never })
  on('session.measure', (_, e) => ({ changed: e.changed }))
  await $.session.measure({ context, rateLimits: [], changed: ['context'] })
  expect(writes).toBe(0)
})

test('a failed write leaves the session alone', async ($, on) => {
  mock.env(on, { HOME: '/Users/x' })
  on('fs.write', () => { throw new Error('disk full') })
  on('session.measure', (_, e) => ({ changed: e.changed }))
  const result = await $.session.measure({ context, rateLimits: limits, changed: ['context'] })
  expect(result.changed).toEqual(['context'])
})

test('a failed move takes its draft away', async ($, on) => {
  mock.env(on, { HOME: '/Users/x' })
  const written: string[] = []
  const removed: string[] = []
  on('fs.write', (_, e: any) => { written.push(e.path); return { value: undefined } as never })
  on('fs.rename', () => { throw new Error('busy') })
  on('fs.remove', (_, e: any) => { removed.push(e.path); return { value: undefined } as never })
  on('session.measure', (_, e) => ({ changed: e.changed }))
  const result = await $.session.measure({ context, rateLimits: limits, changed: ['rateLimits'] })
  expect(result.changed).toEqual(['rateLimits'])
  expect(written.length).toBe(1)
  expect(removed).toEqual(written)
})

test('a draft that cannot be removed leaves the session alone', async ($, on) => {
  mock.env(on, { HOME: '/Users/x' })
  on('fs.write', () => ({ value: undefined }) as never)
  on('fs.rename', () => { throw new Error('busy') })
  on('fs.remove', () => { throw new Error('gone') })
  on('session.measure', (_, e) => ({ changed: e.changed }))
  const result = await $.session.measure({ context, rateLimits: limits, changed: ['context'] })
  expect(result.changed).toEqual(['context'])
})
