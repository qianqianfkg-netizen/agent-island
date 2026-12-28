import net from 'node:net'
import path from 'node:path'
import os from 'node:os'
import process from 'node:process'

export function apply(ctx) {
  const env = process.env
  const target = env.TMUX_PANE && env.TMUX ? `tmux:${env.TMUX_PANE}:${env.TMUX.split(',')[0]}`
    : env.WEZTERM_PANE ? `wezterm:${env.WEZTERM_PANE}:${env.WEZTERM_UNIX_SOCKET || ''}`
    : env.ITERM_SESSION_ID || env.TERM_SESSION_ID
  const host = process.versions.electron ? 'com.deepseek.dsh' : env.__CFBundleIdentifier || env.TERM_PROGRAM
  const sessions = new Map()
  const parents = new Map()
  // DSH subagents are real child Sessions with their own ids. Island folds them into
  // the root turn instead of showing one card per child. parentSession names the direct
  // creator, so remember each edge as it is observed and walk to the true root. A
  // bounded seen-set keeps a malformed ancestry from stalling the observer.
  function rememberParent(session) {
    const header = session?.header
    const id = header?.id ?? session?.id
    if (header?.origin === 'subagent' && header.parentSession && id && id !== header.parentSession) {
      parents.set(id, header.parentSession)
    }
  }
  function rootSession(source) {
    const session = source?.session ?? source
    rememberParent(session)
    const header = session?.header
    if (header?.origin !== 'subagent' || !header.parentSession) return session
    let root = header.parentSession
    const seen = new Set([header.id ?? session.id, root])
    for (let depth = 0; depth < 8; depth++) {
      const parent = parents.get(root)
      if (!parent || seen.has(parent)) break
      seen.add(parent)
      root = parent
    }
    // Keep the child's cwd so a subagent started in another directory still
    // contributes a meaningful project to the parent card.
    return { header: { ...header, id: root, origin: undefined, parentSession: undefined } }
  }
  // DSH's fallback is a verbatim prefix of the user's prompt, not a generated title.
  function displayTitle(snapshot) {
    if (['provider', 'user'].includes(snapshot?.source?.kind) && typeof snapshot.title === 'string') {
      return snapshot.title.slice(0, 160)
    }
  }
  function stateFor(source) {
    const session = rootSession(source)
    const id = session.header?.id ?? session.id
    if (!sessions.has(id)) {
      if (sessions.size >= 512) {
        for (const [oldId, oldState] of sessions) {
          if (oldState.disposed) { sessions.delete(oldId); break }
        }
      }
      let title
      try { title = displayTitle(ctx.get('sessionTitle')?.get(session)) } catch {}
      sessions.set(id, { title, waits: new Map(), disposed: false })
    }
    return sessions.get(id)
  }
  function stateOf(source) {
    const session = rootSession(source)
    const id = session?.header?.id ?? session?.id
    return id ? sessions.get(id) : undefined
  }
  function beginWait(session, key, summary, tool) {
    const state = stateFor(session)
    if (state.disposed) return
    const wait = {summary, tool, visible: false}
    state.waits.set(key, wait)
    // Cancelled and policy-denied requests settle before the next event-loop turn.
    setImmediate(() => {
      if (state.disposed || state.waits.get(key) !== wait) return
      wait.visible = true
      report(session, 'working', wait.tool, wait.summary)
    })
  }
  function endWait(session, state, key) {
    const wait = state.waits.get(key)
    state.waits.delete(key)
    if (!state.disposed && wait?.visible) report(session, 'working', undefined, '思考中')
  }
  const off = []
  const queue = []
  let socket, lastTs = 0
  function sendNext() {
    if (socket || !queue.length) return
    const line = queue.shift()
    try {
      const client = net.createConnection(env.NOTCH_ISLAND_SOCKET || path.join(os.homedir(), '.notch-island/run/island.sock'))
      socket = client
      const drop = () => client.destroy()
      client.once('close', () => { socket = undefined; sendNext() })
      client.once('error', drop).setTimeout(400, drop).unref()
      client.end(line, drop)
    } catch {
      if (socket) socket.destroy()
      else queueMicrotask(sendNext)
    }
  }
  function report(source, event, tool, summary, cause) {
    try {
      const raw = source?.session ?? source
      const session = rootSession(raw)
      const id = session?.header?.id ?? session?.id
      if (!id) return
      const child = raw !== session
      // A child's normal turn/end is not the parent's completion: it must not
      // close the parent card. Its work and errors still roll up to the parent.
      if (child && (event === 'done' || event === 'session_end')) return
      const state = stateFor(session)
      // Keep a disposed tombstone so late activity/approval callbacks cannot create a
      // fresh live state for a session that already ended. Only an explicit root
      // restart (never a late child event) may clear it.
      if (state.disposed && (child || (cause !== 'turn/start' && event !== 'session_start'))) return
      if (!child && cause === 'turn/start' && state.disposed) {
        state.disposed = false
        state.announced = false
        state.terminal = undefined
        state.failed = false
        state.activity = undefined
        state.waits.clear()
        try {
          const refreshed = displayTitle(ctx.get('sessionTitle')?.get(session))
          if (refreshed !== undefined) state.title = refreshed
        } catch {}
      }
      // A created-but-never-active session is not a task: disposing it must not
      // emit a stray session_end record.
      if (event === 'session_end' && !state.announced) {
        state.disposed = true
        state.waits.clear()
        return
      }
      const terminal = event === 'done' || event === 'error' || event === 'session_end'
      // Settling work can emit activity after a terminal event. Without new
      // turn/start it adds no task: do not refresh or resurrect the card.
      if (state.terminal && !terminal && cause !== 'turn/start' && event !== 'session_start') return
      if (cause === 'turn/start') state.terminal = undefined
      if (terminal) state.terminal = event
      // Any real activity implies a task: announce it before the first event.
      if (!state.announced && event !== 'session_start' && event !== 'session_end') {
        state.announced = true
        report(session, 'session_start')
      }
      if (cause === 'turn/start' || terminal) {
        state.waits.clear()
        state.activity = undefined
      }
      if (event === 'session_end') {
        state.disposed = true
        state.waits.clear()
      }
      else if (cause === 'turn/start') state.failed = false
      else if (cause === 'agent/error') state.failed = true
      else if (state.failed && event !== 'error') return
      if (['working','tool_start','tool_end'].includes(event)) {
        state.activity = [event, tool, summary]
        for (const wait of state.waits.values()) {
          if (!wait.visible) continue
          event = 'pending'
          tool = wait.tool
          summary = wait.summary
          break
        }
      }
      lastTs = Math.max(Date.now(), lastTs + 1)
      const record = { v: 1, agent: 'dsh', session_id: `dsh:${id}`, event,
        workspace: session.header?.cwd || undefined, title: state.title,
        pid: process.pid, host_app: host,
        terminal_target: target, ts: lastTs, tool: typeof tool === 'string' ? tool.slice(0, 80) : undefined,
        summary: event === 'error' ? '执行出错，请在 Harness 查看' : summary }
      const line = JSON.stringify(record) + '\n'
      if (Buffer.byteLength(line, 'utf8') > 8192) return
      if (queue.length >= 64) queue.shift()
      queue.push(line)
      if (!socket && queue.length === 1) queueMicrotask(sendNext)
    } catch { /* Observation must not alter the turn. */ }
  }
  function on(name, observe, waterfall = false) {
    const dispose = ctx.on(name, (input, next) => {
      let settled
      try { settled = observe(input, next) } catch {}
      if (!waterfall) return
      let answer
      try { answer = next() } catch (error) { settled?.(); throw error }
      if (settled) Promise.resolve(answer).then(settled, settled)
      return answer
    }, { prepend: waterfall })
    if (typeof dispose === 'function') off.push(dispose)
  }
  // DSH announces a session as soon as "new session" is clicked, before any prompt.
  // Do not create a visible task until work actually begins.
  on('session/created', s => {
    const raw = s?.session ?? s
    const root = rootSession(raw)
    const child = raw !== root
    const id = root?.header?.id ?? root?.id
    if (!child && id && sessions.get(id)?.disposed) sessions.delete(id)
    stateFor(raw)
  })
  on('session/disposed', s => report(s, 'session_end'))
  // A claimed inbox item is real new work; it clears a previous terminal edge
  // even if the harness has not yet emitted its turn/start event.
  on('agent/inbox/claimed', p => report(p.agent, 'working', undefined, undefined, 'turn/start'))
  on('agent/error', p => report(p.agent, 'error', undefined, undefined, 'agent/error'))
  on('session/event', (s, { type, data }) => {
    switch (type) {
      case 'session/title': {
        const state = stateFor(s)
        state.title = displayTitle(data)
        if (state.activity) report(s, ...state.activity)
        break
      }
      // Audit events bracket the actual decision even if another answerer owns the waterfall.
      case 'approval/asked': {
        // A missing id must not collapse concurrent approvals into the same wait key.
        const id = data?.id ?? Symbol('approval')
        beginWait(s, id, '等待审批', data?.toolName)
        break
      }
      case 'approval/decided': {
        const state = stateOf(s)
        if (state) endWait(s, state, data?.id)
        break
      }
      case 'turn/start': case 'step/start': report(s, 'working', undefined, '思考中', type); break
      case 'tool/call': report(s, 'tool_start', data?.name); break
      case 'tool/result': report(s, 'tool_end', data?.name, data?.error || data?.message?.isError ? '工具执行失败' : undefined); break
      case 'turn/end': {
        const reason = data?.reason?.kind ?? data?.reason
        const event = ['error', 'max-tokens', 'blocked'].includes(reason) ? 'error'
          : ['interrupted', 'aborted', 'forked'].includes(reason) ? 'session_end' : 'done'
        report(s, event, undefined, undefined, 'turn/end')
        break
      }
    }
  })
  on('user-questions/request', p => {
    const s = p.agent?.session ?? p.agent
    if (!s) return
    const state = stateFor(s), key = Symbol()
    const approval = p.questions?.some(q => q.intent?.kind === 'approval')
    beginWait(s, key, approval ? '等待审批' : '等待回答问题')
    return () => endWait(s, state, key)
  }, true)
  return () => {
    for (const dispose of off) dispose()
    for (const state of sessions.values()) state.waits.clear()
    sessions.clear()
    queue.length = 0
    socket?.destroy()
  }
}
