import assert from 'node:assert/strict'
import net from 'node:net'
import { once } from 'node:events'
import extension from '../integrations/pi/agent-island.js'

const path = process.env.NOTCH_ISLAND_SOCKET
assert(path?.includes('/island-check.') && path.endsWith('.sock'))
process.env.NOTCH_ISLAND_HOOK = process.argv[2]
delete process.env.__CFBundleIdentifier
process.env.TERM_PROGRAM = 'Apple_Terminal'
delete process.env.PI_SUBAGENT_PARENT_SESSION

const records = []
const lines = []
const server = net.createServer(socket => {
  let buf = ''
  socket.setEncoding('utf8')
  socket.on('data', chunk => {
    buf += chunk
    let i
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i)
      buf = buf.slice(i + 1)
      if (!line) continue
      lines.push(line)
      records.push(JSON.parse(line))
      server.emit('record')
    }
  })
  socket.on('end', () => assert.equal(buf, ''))
})
async function waitFor(n) {
  const signal = AbortSignal.timeout(4000)
  while (records.length < n) await once(server, 'record', { signal })
  return records[n - 1]
}
server.listen(path)
await once(server, 'listening')

const handlers = new Map()
extension({ on(name, fn) { handlers.set(name, fn) } })
const emit = (name, event, ctx) => handlers.get(name)(event, ctx)
const ctx = { cwd: '/tmp/pi', sessionManager: { getSessionId: () => 's1', getSessionName: () => '任务甲' } }
const childCtx = { cwd: '/tmp/pi', sessionManager: { getSessionId: () => 'child-1' } }
const started = Date.now()
const rpcCtx = { ...ctx, mode: 'rpc' }
const rpcChildCtx = { ...childCtx, mode: 'rpc' }

// Startup alone must not create a running card: no session_start hook is registered.
assert(!handlers.has('session_start'))
await new Promise(resolve => setTimeout(resolve, 50))
assert.equal(records.length, 0)

emit('agent_start', {}, ctx)
let r = await waitFor(1)
assert.equal(r.agent, 'pi')
assert.equal(r.session_id, 'pi:s1')
assert.equal(r.event, 'working')
assert.equal(r.workspace, '/tmp/pi')
assert.equal(r.title, '任务甲')
assert.equal(r.pid, process.pid)

emit('tool_execution_start', { toolCallId: 'c1', toolName: 'bash', args: { command: 'git status' } }, ctx)
r = await waitFor(2)
assert.equal(r.event, 'tool_start')
assert.equal(r.tool, 'bash')
assert.equal(r.call_id, 'c1')
assert.equal(r.summary, 'git')

emit('tool_execution_start', { toolCallId: 'c2', toolName: 'bash', args: { command: 'API_TOKEN=SECRET npm test' } }, ctx)
r = await waitFor(3)
assert.equal(r.call_id, 'c2')
assert(!lines.at(-1).includes('SECRET'))

emit('tool_execution_start', { toolCallId: 'c3', toolName: 'read', args: { path: '/tmp/a/secret.txt' } }, ctx)
r = await waitFor(4)
assert.equal(r.summary, 'secret.txt')

emit('tool_execution_end', { toolCallId: 'c2', toolName: 'bash', isError: true }, ctx)
r = await waitFor(5)
assert.equal(r.event, 'tool_end')
assert.equal(r.summary, '工具执行失败')

emit('tool_execution_end', { toolCallId: 'c1', toolName: 'bash', isError: false }, ctx)
r = await waitFor(6)
assert.equal(r.summary, undefined)

emit('ui_prompt_start', { kind: 'confirm', title: 'SECRET?' }, ctx)
r = await waitFor(7)
assert.equal(r.event, 'pending')
assert.equal(r.summary, '等待确认')
assert(!lines.at(-1).includes('SECRET'))

emit('ui_prompt_end', {}, ctx)
r = await waitFor(8)
assert.equal(r.event, 'working')

// Assistant error -> error; a retry's new agent_start clears it.
emit('message_end', { message: { role: 'assistant', stopReason: 'error' } }, ctx)
emit('agent_settled', { aborted: false }, ctx)
r = await waitFor(9)
assert.equal(r.event, 'error')

emit('agent_start', {}, ctx)
r = await waitFor(10)
assert.equal(r.event, 'working')
emit('agent_settled', { aborted: false }, ctx)
r = await waitFor(11)
assert.equal(r.event, 'done')

// pi-subagents child activity folds into the parent card and cannot finish it.
process.env.PI_SUBAGENT_PARENT_SESSION = 's1'
emit('tool_execution_start', { toolCallId: 'k1', toolName: 'read', args: { path: '/tmp/a/x' } }, childCtx)
r = await waitFor(12)
assert.equal(r.session_id, 'pi:s1')
emit('agent_settled', { aborted: false }, childCtx)
delete process.env.PI_SUBAGENT_PARENT_SESSION
emit('tool_execution_start', { toolCallId: 'c4', toolName: 'bash', args: { command: 'make' } }, ctx)
r = await waitFor(13)
assert.equal(r.call_id, 'c4')
assert.equal(records.length, 13)

// RPC background marker is explicit: only ctx.mode === "rpc" sets it.
// hasUI (true in both TUI and RPC), argv, env and session content are never read.
emit('agent_start', {}, rpcCtx)
r = await waitFor(14)
assert.equal(r.event, 'working')
assert.equal(r.background, true)
assert.equal(r.session_id, 'pi:s1')
assert.equal(r.mode, undefined)
assert.equal(r.hasUI, undefined)
emit('tool_execution_start', { toolCallId: 'r1', toolName: 'bash', args: { command: 'git status' } }, rpcCtx)
r = await waitFor(15)
assert.equal(r.background, true)
emit('ui_prompt_start', { kind: 'confirm', title: 'SECRET?' }, rpcCtx)
r = await waitFor(16)
assert.equal(r.event, 'pending')
assert.equal(r.background, true)
emit('ui_prompt_end', {}, rpcCtx)
r = await waitFor(17)
assert.equal(r.background, true)
// An aborted run must not report normal done (it maps to session_end).
emit('agent_start', {}, rpcCtx)
r = await waitFor(18)
emit('agent_settled', { aborted: true }, rpcCtx)
r = await waitFor(19)
assert.equal(r.event, 'session_end')
assert.equal(r.background, true)
// Normal RPC completion is explicitly marked background done.
emit('agent_start', {}, rpcCtx)
r = await waitFor(20)
emit('agent_settled', { aborted: false }, rpcCtx)
r = await waitFor(21)
assert.equal(r.event, 'done')
assert.equal(r.background, true)
// Interactive ctx (mode tui) and unknown/missing mode roots pass through the probe
// with explicit background:false, never true or omitted.
emit('agent_start', {}, { ...ctx, mode: 'tui' })
r = await waitFor(22)
assert.equal(r.background, false)
emit('agent_start', {}, { cwd: '/tmp/pi', sessionManager: ctx.sessionManager, hasUI: true })
r = await waitFor(23)
assert.equal(r.background, false)
emit('agent_start', {}, { cwd: '/tmp/pi', sessionManager: ctx.sessionManager, mode: 'unknown' })
r = await waitFor(24)
assert.equal(r.background, false)
// A folded child process in RPC must not mark the interactive parent card background.
process.env.PI_SUBAGENT_PARENT_SESSION = 's1'
emit('tool_execution_start', { toolCallId: 'k2', toolName: 'read', args: { path: '/tmp/a/y' } }, rpcChildCtx)
r = await waitFor(25)
assert.equal(r.session_id, 'pi:s1')
assert.equal(r.background, undefined)
delete process.env.PI_SUBAGENT_PARENT_SESSION
await emit('session_shutdown', { reason: 'quit' }, ctx)
r = await waitFor(26)
assert.equal(r.event, 'session_end')
assert.equal(r.session_id, 'pi:s1')
assert(Date.now() - started < 5000)
server.close()
console.log('Pi extension mapping, RPC background marker and folding passed')
