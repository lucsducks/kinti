// kinti-opencode.js: OpenCode plugin (versions 2 and 1)
// SPDX-License-Identifier: GPL-3.0-only
//
// Installed by Kinti (Settings, Catalog). Tells the notch whether OpenCode is
// working, waiting, finished or failed. Only the session id and the project folder
// leave this file: never prompts, output or commands. Remove it from Kinti, or
// delete the file.

import { execFile } from "node:child_process"

const NOTCH_FEED = "@NOTCH_FEED@"
const HEARTBEAT = 60_000

// One at a time, so that a short turn never ends before it starts. Failures
// are ignored: this must not get in the way of the agent.
let queue = Promise.resolve()
function report(state, session, cwd) {
  if (!session || !cwd) return
  const payload = JSON.stringify({ session_id: session, cwd })
  queue = queue.then(() => new Promise((done) => {
    execFile(NOTCH_FEED, ["event", "opencode", state, payload], { timeout: 5000 }, () => done())
  })).catch(() => {})
}

const STATES = {
  "session.execution.started": "running",
  "session.execution.succeeded": "done",
  "session.execution.failed": "error",
  "session.execution.interrupted": "clear",
  "session.deleted": "clear",
  "permission.asked": "waiting",
  "permission.replied": "running",
  "form.created": "waiting",
  "form.replied": "running",
  "form.cancelled": "running",
  "session.tool.success": "working",
}

async function setup(ctx) {
  const folders = new Map() // session id -> folder, or null for subagents
  const beats = new Map()
  const controller = new AbortController()

  async function folderOf(sessionID) {
    if (folders.has(sessionID)) return folders.get(sessionID)
    let folder = ctx.location?.directory ?? null
    try {
      const answer = await ctx.session.get({ sessionID })
      const session = answer?.data ?? answer
      folder = session?.parentID ? null : session?.location?.directory ?? session?.directory ?? folder
    } catch {}
    folders.set(sessionID, folder)
    return folder
  }

  void (async () => {
    for await (const event of ctx.event.subscribe({ types: Object.keys(STATES), signal: controller.signal })) {
      const state = STATES[event.type]
      const session = event.data?.sessionID ?? event.data?.form?.sessionID
      if (!state || !session) continue
      if (state === "working") {
        if (Date.now() - (beats.get(session) ?? 0) < HEARTBEAT) continue
        beats.set(session, Date.now())
      }
      report(state, session, await folderOf(session))
      if (event.type === "session.deleted") { folders.delete(session); beats.delete(session) }
    }
  })().catch(() => {})

  return () => controller.abort()
}

export default { id: "kinti", setup }
