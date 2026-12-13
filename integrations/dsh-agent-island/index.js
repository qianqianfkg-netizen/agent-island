import net from 'node:net'
import path from 'node:path'
import os from 'node:os'
import process from 'node:process'

function send(event) {
  let socket
  try {
    const line = JSON.stringify(event) + '\n'
    if (line.length > 8192) return
    socket = net.createConnection(process.env.NOTCH_ISLAND_SOCKET || path.join(os.homedir(), '.notch-island/run/island.sock'))
    const drop = () => socket.destroy()
    socket.once('error', drop).setTimeout(4, drop).unref()
    socket.end(line, drop)
  } catch { socket?.destroy() }
}

export function apply(ctx) {
  const env = process.env
  const target = env.TMUX_PANE && env.TMUX ? `tmux:${env.TMUX_PANE}:${env.TMUX.split(',')[0]}`
    : env.WEZTERM_PANE ? `wezterm:${env.WEZTERM_PANE}:${env.WEZTERM_UNIX_SOCKET || ''}`
    : env.ITERM_SESSION_ID || env.TERM_SESSION_ID
  const host = env.DSH_PROFILE === 'desktop' || process.versions.electron ? 'com.deepseek.dsh' : env.__CFBundleIdentifier || env.TERM_PROGRAM
  const failed = new Set()
  const off = []
  function report(source, event, tool, summary) {
    try {
      const session = source?.session ?? source
      const id = session?.header?.id ?? session?.id
      if (!id) return
      if (event === 'done' && failed.has(id)) return
      if (event === 'error') failed.add(id)
      else failed.delete(id)
      const record = { v: 1, agent: 'dsh', session_id: `dsh:${id}`, event,
        workspace: session.header?.cwd || undefined, pid: process.pid, host_app: host,
        terminal_target: target, ts: Date.now(), tool: typeof tool === 'string' ? tool.slice(0, 80) : undefined,
        summary: typeof summary === 'string' ? summary.split(/[\r\n]/, 1)[0].slice(0, 80) : undefined }
      queueMicrotask(() => send(record))
    } catch { /* Observation must not alter the turn. */ }
  }
  function on(name, observe, waterfall = false) {
    const dispose = ctx.on(name, (input, next) => {
      try { observe(input, next) } catch {}
      if (waterfall) return next()
    })
    if (typeof dispose === 'function') off.push(dispose)
  }
  on('session/created', s => report(s, 'session_start'))
  on('session/disposed', s => report(s, 'session_end'))
  on('agent/inbox/claimed', p => report(p.agent, 'working'))
  on('agent/error', p => report(p.agent, 'error', undefined, p.error?.message))
  on('session/event', (s, { type, data }) => {
    switch (type) {
      case 'turn/start': case 'step/start': report(s, 'working', undefined, '思考中'); break
      case 'tool/call': report(s, 'tool_start', data?.name); break
      case 'tool/result': report(s, data?.error ? 'error' : 'tool_end', data?.name, data?.error?.reason); break
      case 'turn/end': {
        const reason = data?.reason?.kind ?? data?.reason
        const event = ['error', 'max-tokens', 'blocked'].includes(reason) ? 'error'
          : ['interrupted', 'aborted', 'forked'].includes(reason) ? 'session_end' : 'done'
        report(s, event, undefined, data?.reason?.error?.message)
        break
      }
    }
  })
  on('approval/request', p => report(p.agent, 'pending', p.toolName, '等待审批'), true)
  on('user-questions/request', p => report(p.agent, 'pending', undefined, '等待回答问题'), true)
  return () => { for (const dispose of off) dispose(); failed.clear() }
}
