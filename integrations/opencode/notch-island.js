// Runs inside OpenCode. No second JS runtime, no streamed message bodies, no approval decisions.
import { spawn } from 'node:child_process'
import { homedir } from 'node:os'

export const NotchIsland = async ({ directory }) => {
  const hook = `${homedir()}/.notch-island/bin/notch-island-hook`
  const events = {
    'session.created': 'session_start', 'session.idle': 'done', 'session.error': 'error',
    'session.deleted': 'session_end', 'permission.asked': 'pending', 'permission.replied': 'working',
    'question.asked': 'pending', 'question.replied': 'working', 'question.rejected': 'working'
  }
  function send(id, event, tool, cwd = directory) {
    if (!id || !event) return
    try {
      const child = spawn(hook, ['--agent', 'opencode', '--event', event], { stdio: ['pipe', 'ignore', 'ignore'] })
      child.on('error', () => {}).unref()
      child.stdin.on('error', () => {}).end(JSON.stringify({session_id: id, cwd, tool, pid: process.pid}))
    } catch {}
  }
  return {
    event: async ({ event }) => {
      const p = event.properties ?? {}
      const kind = event.type === 'session.status' && p.status?.type === 'busy' ? 'working' : events[event.type]
      send(p.sessionID ?? p.info?.id, kind, undefined, p.info?.directory)
    },
    'tool.execute.before': async input => send(input.sessionID, 'tool_start', input.tool),
    'tool.execute.after': async input => send(input.sessionID, 'tool_end', input.tool)
  }
}
