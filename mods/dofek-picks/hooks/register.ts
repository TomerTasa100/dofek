import type { EngineInterface, Register } from 'claude-code'

// Dofek (Sources/Picks.swift) writes ~/.claude/dofek/picks.json:
//   { "sessions": { "<session id>": { "model"?, "effort"? } }, "projects": { "chan_...": { ... } } }
// A session's own entry already holds what its thread and its project come to. The project's entry is for a new
// thread, in the seconds before Dofek knows it. No file, no entry or an unknown value: the request goes on as it came.
//
// This folder must stay LAST in CLAUDE_CODE_PLUGIN_DIRS: the last one is the nearest to the request, so that a pick
// by hand wins over any other mod that chooses a model.

const MODELS = ['fable', 'opus', 'sonnet', 'haiku'] as const
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max'] as const
type Model = (typeof MODELS)[number]
type Effort = (typeof EFFORTS)[number]
type Pick = { model?: Model; effort?: Effort }

let folder: string | undefined
let project: string | undefined
let turn: { id: string; model: string; picked?: Model; hasMoved: boolean } | undefined
let noted = ''

function clean(v: unknown): Pick {
  if (typeof v !== 'object' || v === null) return {}
  const { model, effort } = v as Record<string, unknown>
  const pick: Pick = {}
  if (MODELS.includes(model as Model)) pick.model = model as Model
  if (EFFORTS.includes(effort as Effort)) pick.effort = effort as Effort

  return pick
}

async function home($: EngineInterface): Promise<string> {
  folder ??= `${(await $.env.get('HOME')) ?? ''}/.claude/dofek`

  return folder
}

async function pickFor($: EngineInterface): Promise<Pick> {
  try {
    const all = JSON.parse(await $.fs.read(`${await home($)}/picks.json`)) as Record<string, Record<string, unknown>>
    const own = all.sessions?.[await $.session.id()]
    if (own !== undefined) return clean(own)

    return project === undefined ? {} : clean(all.projects?.[project])
  } catch {
    return {}
  }
}

/** What really answered, so that Dofek can show it. Written only when it changed. */
async function note($: EngineInterface, model: string, effort: unknown, pick: Pick): Promise<void> {
  const what = JSON.stringify({ model, effort: effort ?? null, picked: pick })
  if (what === noted) return
  try {
    await $.fs.write(`${await home($)}/used/${await $.session.id()}.json`, what)
    noted = what
  } catch {
    // Only for show.
  }
}

export const register: Register = on => {
  // The first message of a project's thread names its project. It only chooses among the user's own picks.
  on('turn.start', ($, e, next) => {
    if (e.agentId === undefined) project = /<project id="(chan_\w+)"/.exec(e.text)?.[1] ?? project

    return next(e)
  }).catch(($, e, next) => next(e))

  on('turn.step', async function* ($, e, next) {
    // Subagents keep their own route.
    if (e.agentId !== undefined) return yield* next(e)

    const pick = await pickFor($)
    // One model for a whole turn: a new pick waits for the next message. The effort changes at once.
    // A model that changed in the middle of a turn is the engine falling back from one that did not answer. Leave it.
    if (turn?.id !== e.turnId) turn = { id: e.turnId, model: e.model, picked: pick.model, hasMoved: false }
    else if (turn.model !== e.model) turn.hasMoved = true
    delete pick.model
    if (turn.picked !== undefined && !turn.hasMoved) pick.model = turn.picked

    const sent = { ...e, ...pick }
    const response = yield* next(sent)
    if (response.usage) await note($, response.usage.model, sent.effort, pick)

    return response
  })
}
