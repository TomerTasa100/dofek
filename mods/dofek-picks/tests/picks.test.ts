import type { EngineInterface, On } from 'claude-code'
import { expect, test } from 'claude-code/testing'


type Sent = { model: string; effort: unknown }

function harness($: EngineInterface, on: On, picks: () => string) {
  const sent: Sent[] = []
  const notes: string[] = []
  on('env.get' as never, (() => ({ value: '/home' })) as never)
  on('session.id' as never, (() => ({ value: 's1' })) as never)
  on('fs.read' as never, (() => ({ value: picks() })) as never)
  on('fs.write' as never, ((_: unknown, e: { content?: string; text?: string }) => { notes.push(JSON.stringify(e)); return { value: undefined } }) as never)
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.step', async function* (_, e) {
    sent.push({ model: e.model, effort: e.effort })
    yield { kind: 'stop', stopReason: 'end_turn', usage: null } as never
    return { turnId: e.turnId, index: e.index, answer: '', toolUses: [], stopReason: 'end_turn', usage: { model: e.model } } as never
  })
  let turns = 0
  const step = async (extra: object = {}) => {
    turns += 1
    for await (const _ of $.turn.step({ turnId: `t${turns}`, index: 0, model: 'claude-opus-5-6', effort: 'medium', messageCount: 1, ...extra } as never)) {
      // A step is a stream: nothing runs until it is read.
    }
    return sent.at(-1)
  }
  const start = (text: string) => $.turn.start({ text, turnId: 't' } as never)

  return { step, start, notes }
}
const automatic = { model: 'claude-opus-5-6', effort: 'medium' }

test('a pick is applied, each half on its own, and without one nothing changes', async ($, on) => {
  let file = '{}'
  const { step, notes } = harness($, on, () => file)

  expect(await step()).toEqual(automatic)
  file = '{"sessions":{"s1":{"model":"sonnet","effort":"max"}}}'
  expect(await step()).toEqual({ model: 'sonnet', effort: 'max' })
  expect(await step()).toEqual({ model: 'sonnet', effort: 'max' })
  expect(notes.length).toBe(2)
  file = '{"sessions":{"s1":{"effort":"low"}}}'
  expect(await step()).toEqual({ model: 'claude-opus-5-6', effort: 'low' })
  file = '{"sessions":{"s2":{"effort":"low"}}}'
  expect(await step()).toEqual(automatic)
})

test('a broken file or an unknown value changes nothing', async ($, on) => {
  let file = '{'
  const { step } = harness($, on, () => file)

  expect(await step()).toEqual(automatic)
  file = '{"sessions":{"s1":{"model":"gpt","effort":"huge"}}}'
  expect(await step()).toEqual(automatic)
  file = '{"sessions":[1],"projects":null}'
  expect(await step()).toEqual(automatic)
})

test('a new thread goes by its project until it has an entry of its own', async ($, on) => {
  let file = '{"projects":{"chan_A1":{"model":"haiku"}}}'
  const { step, start } = harness($, on, () => file)

  expect(await step()).toEqual(automatic)
  await start('<wake><project id="chan_A1" type="project">')
  expect(await step()).toEqual({ model: 'haiku', effort: 'medium' })
  await start('and a second message')
  expect(await step()).toEqual({ model: 'haiku', effort: 'medium' })
  file = '{"sessions":{"s1":{}},"projects":{"chan_A1":{"model":"haiku"}}}'
  expect(await step()).toEqual(automatic)
})

test('subagents and a fallback in the middle of a turn are left alone', async ($, on) => {
  const { step } = harness($, on, () => '{"sessions":{"s1":{"model":"fable","effort":"high"}}}')

  expect(await step({ agentId: 'a1' })).toEqual(automatic)
  expect(await step({ turnId: 'a' })).toEqual({ model: 'fable', effort: 'high' })
  expect(await step({ turnId: 'a', model: 'claude-sonnet-5-6' })).toEqual({ model: 'claude-sonnet-5-6', effort: 'high' })
  expect(await step({ turnId: 'b' })).toEqual({ model: 'fable', effort: 'high' })
})

test('a model picked in the middle of a turn waits for the next one, and the effort does not', async ($, on) => {
  let file = '{}'
  const { step } = harness($, on, () => file)

  expect(await step({ turnId: 'a' })).toEqual(automatic)
  file = '{"sessions":{"s1":{"model":"haiku","effort":"low"}}}'
  expect(await step({ turnId: 'a' })).toEqual({ model: 'claude-opus-5-6', effort: 'low' })
  expect(await step({ turnId: 'b' })).toEqual({ model: 'haiku', effort: 'low' })
  file = '{}'
  expect(await step({ turnId: 'b' })).toEqual({ model: 'haiku', effort: 'medium' })
  expect(await step({ turnId: 'c' })).toEqual(automatic)
})
