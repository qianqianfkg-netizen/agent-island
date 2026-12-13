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
  const failed = new Set()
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
      if (cause === 'turn/start' || event === 'session_end') failed.delete(id)
      else if (cause === 'agent/error') failed.add(id)
      else if (failed.has(id) && event !== 'error') return
      lastTs = Math.max(Date.now(), lastTs + 1)
      const record = { v: 1, agent: 'dsh', session_id: `dsh:${id}`, event,
        workspace: session.header?.cwd || undefined, pid: process.pid, host_app: host,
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
      try { observe(input, next) } catch {}
      if (waterfall) return next()
    })
    if (typeof dispose === 'function') off.push(dispose)
  }
  on('session/created', s => report(s, 'session_start'))
  on('session/disposed', s => report(s, 'session_end'))
  on('agent/inbox/claimed', p => report(p.agent, 'working'))
  on('agent/error', p => report(p.agent, 'error', undefined, undefined, 'agent/error'))
  on('session/event', (s, { type, data }) => {
    switch (type) {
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
  on('approval/request', p => report(p.agent, 'pending', p.toolName, '等待审批'), true)
  on('user-questions/request', p => report(p.agent, 'pending', undefined, '等待回答问题'), true)
  return () => {
    for (const dispose of off) dispose()
    failed.clear()
    queue.length = 0
    socket?.destroy()
  }
}
