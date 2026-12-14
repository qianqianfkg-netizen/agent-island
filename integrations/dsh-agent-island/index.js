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
  // DSH's fallback is a verbatim prefix of the user's prompt, not a generated title.
  function displayTitle(snapshot) {
    if (['provider', 'user'].includes(snapshot?.source?.kind) && typeof snapshot.title === 'string') {
      return snapshot.title.slice(0, 160)
    }
  }
  function stateFor(session) {
    const id = session.header?.id ?? session.id
    if (!sessions.has(id)) {
      let title
      try { title = displayTitle(ctx.get('sessionTitle')?.get(session)) } catch {}
      sessions.set(id, { title, waits: new Map() })
    }
    return sessions.get(id)
  }
  function beginWait(session, key, summary, tool) {
    const state = stateFor(session)
    const wait = {summary, tool, visible: false}
    state.waits.set(key, wait)
    // Cancelled and policy-denied requests settle before the next event-loop turn.
    setImmediate(() => {
      if (state.waits.get(key) !== wait) return
      wait.visible = true
      report(session, 'working', wait.tool, wait.summary)
    })
  }
  function endWait(session, state, key) {
    const wait = state.waits.get(key)
    state.waits.delete(key)
    if (wait?.visible) report(session, 'working', undefined, '思考中')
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
      const session = source?.session ?? source
      const id = session?.header?.id ?? session?.id
      if (!id) return
      const state = stateFor(session)
      // Any real activity implies a task: announce it before the first event.
      if (!state.announced && event !== 'session_start' && event !== 'session_end') {
        state.announced = true
        report(session, 'session_start')
      }
      if (cause === 'turn/start' || ['done','error','session_end'].includes(event)) {
        state.waits.clear()
        state.activity = undefined
      }
      if (event === 'session_end') sessions.delete(id)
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
  on('session/created', s => { stateFor(s) })
  on('session/disposed', s => report(s, 'session_end'))
  on('agent/inbox/claimed', p => report(p.agent, 'working'))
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
      case 'approval/decided':
        endWait(s, stateFor(s), data?.id)
        break
      case 'turn/start': case 'step/start': report(s, 'working', undefined, '思考中', type); break
      case 'tool/call': report(s, 'tool_start', data?.name); break
      case 'tool/result': report(s, 'tool_end', data?.name, data?.error || data?.message?.isError ? '工具执行失败' : undefined); break
      case 'turn/end': {
        const reason = data?.reason?.kind ?? data?.reason
        const event = ['error', 'max-tokens', 'blocked'].includes(reason) ? 'error'
          : ['interrupted', 'aborted', 'forked'].includes(reason) ? 'session_end' : 'done'
        report(s, event)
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
