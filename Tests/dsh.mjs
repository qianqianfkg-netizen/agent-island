import assert from 'node:assert/strict'
import fs from 'node:fs'
import net from 'node:net'
import { once } from 'node:events'
import { setImmediate as tick } from 'node:timers/promises'
import { apply } from '../integrations/dsh-agent-island/index.js'

// DSH evaluates engines.dsh with semver.satisfies(runtime, range, {includePrerelease:true}).
// Keep a small local evaluator so the compatibility boundary is tested without dependencies.
const manifest = JSON.parse(fs.readFileSync(new URL('../integrations/dsh-agent-island/package.json', import.meta.url), 'utf8'))
function parseVersion(text) {
  const match = /^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$/.exec(text)
  assert(match, `bad version ${text}`)
  return { parts: [Number(match[1]), Number(match[2]), Number(match[3])], pre: match[4] ? match[4].split('.') : [] }
}
function comparePrerelease(a, b) {
  if (!a.length && !b.length) return 0
  if (!a.length) return 1
  if (!b.length) return -1
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if (a[i] === undefined) return -1
    if (b[i] === undefined) return 1
    const an = /^\d+$/.test(a[i]), bn = /^\d+$/.test(b[i])
    if (an && bn) { const diff = Number(a[i]) - Number(b[i]); if (diff) return Math.sign(diff) }
    else if (an !== bn) return an ? -1 : 1
    else if (a[i] !== b[i]) return a[i] < b[i] ? -1 : 1
  }
  return 0
}
function compareVersion(a, b) {
  for (let i = 0; i < 3; i++) if (a.parts[i] !== b.parts[i]) return a.parts[i] < b.parts[i] ? -1 : 1
  return comparePrerelease(a.pre, b.pre)
}
function satisfies(version, range, { includePrerelease = false } = {}) {
  const candidate = parseVersion(version)
  return range.split('||').some(part => {
    const match = /^\s*\^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?\s*$/.exec(part)
    assert(match, `unsupported range ${range}`)
    const lower = parseVersion(`${match[1]}.${match[2]}.${match[3]}${match[4] ? '-' + match[4] : ''}`)
    const upper = { parts: [Number(match[1]), Number(match[2]) + (Number(match[1]) === 0 ? 1 : 0), 0], pre: ['0'] }
    if (compareVersion(candidate, lower) < 0 || compareVersion(candidate, upper) >= 0) return false
    if (!includePrerelease && candidate.pre.length && !lower.pre.length) return false
    return true
  })
}
const range = manifest.engines?.dsh
assert.equal(range, '^0.3.0-rc.1 || ^0.4.0-rc.1')
assert.equal(manifest.version, '1.1.0')
assert.notEqual(manifest.version, '1.0.0')
for (const [version, expected] of [
  ['0.2.2-rc.5', false], ['0.3.0-rc.0', false], ['0.3.0-rc.1', true], ['0.3.0-rc.5', true], ['0.3.0', true],
  ['0.4.0-rc.0', false], ['0.4.0-rc.1', true], ['0.4.0', true], ['0.5.0-rc.1', false],
]) {
  assert.equal(satisfies(version, range, { includePrerelease: true }), expected, version)
}
assert.equal(manifest.dsh?.bundle?.patch, './cordis.patch.yml')
assert(manifest.dsh?.bundle?.platforms?.includes('darwin'))

const handlers = new Map(), optionsSeen = new Map(), records = []
const path = process.env.NOTCH_ISLAND_SOCKET
assert(path?.includes('/ic.') && path.endsWith('.sock'))
process.env.DSH_PROFILE = 'desktop'
delete process.env.__CFBundleIdentifier
process.env.TERM_PROGRAM = 'Apple_Terminal'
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
      assert(Buffer.byteLength(line) <= 8192)
      records.push(JSON.parse(line))
      server.emit('record')
    }
  })
  socket.on('end', () => {
    assert.equal(buf, '') // No partial record may be left on a finished connection.
  })
})
async function through(id) {
  const signal = AbortSignal.timeout(3000)
  while (records.at(-1)?.session_id !== `dsh:${id}`) await once(server, 'record', {signal})
}
server.listen(path)
await once(server, 'listening')
const ctx = {
  on(name, fn, options) {
    handlers.set(name, fn)
    optionsSeen.set(name, options)
    return () => { handlers.delete(name); optionsSeen.delete(name) }
  },
  get(name) {
    if (name === 'sessionTitle') return {
      get(s) {
        if (s === session) return {title:'任务甲', source:{kind:'provider'}}
        if (s.header.id === 'xyz') return {title:'SECRET prompt', source:{kind:'fallback'}}
      }
    }
  }
}
const dispose = apply(ctx)
assert.equal(typeof optionsSeen.get('session/event'), 'object')
assert.equal(optionsSeen.get('user-questions/request')?.prepend, true)
assert(!handlers.has('approval/request'))
const session = {header:{id:'abc',cwd:'/tmp/foo'}}
const emit = (type, data) => handlers.get('session/event')(session, {type, data})
const created = (id, cwd) => handlers.get('session/created')({header:{id,cwd}})
// A session is announced on its first activity; use a sentinel turn to flush records.
let flushSeq = 0
const flush = async () => {
  const id = `flush${flushSeq++}`
  const s = {header:{id, cwd:'/tmp/flush'}}
  handlers.get('session/created')(s)
  handlers.get('session/event')(s, {type:'turn/start', data:{turn:1}})
  await through(id)
}
const now = Date.now
Date.now = () => 1700000000000
created('abc'); emit('turn/start'); emit('tool/call', {name:'bash',arguments:'SECRET'})
assert(!handlers.has('approval/request')) // No participation in authorization.
let answer
const next = new Promise(resolve => { answer = resolve })
assert.equal(handlers.get('user-questions/request')({agent:{session}}, () => next), next)
await tick(); answer({result:'unchanged'}); await next
const complete = () => emit('turn/end', {reason:{kind:'completed'}})
emit('tool/result', {error:{reason:'SECRET'}}); complete()
emit('turn/start'); handlers.get('agent/error')({agent:{session},error:new Error('oops')})
emit('step/start'); complete()
emit('turn/start'); complete()
for (const kind of ['blocked', 'max-tokens', 'error']) {
  emit('turn/start'); emit('turn/end', {reason:{kind,error:{message:'SECRET'}}})
}
handlers.get('agent/error')({agent:{session}})
handlers.get('session/disposed')(session)
await flush()
Date.now = now
const lifecycle = records.filter(e => e.session_id === 'dsh:abc')
assert.deepEqual(lifecycle.map(e => e.event), ['session_start','working','tool_start','pending','working','tool_end','done',
  'working','error','working','done','working','error','working','error','working','error','error','session_end'])
assert(lifecycle.every(e => e.host_app === 'Apple_Terminal' && e.workspace === '/tmp/foo' && e.v === 1))
assert.equal(lifecycle[5].summary, '工具执行失败')
assert(!JSON.stringify(records).includes('SECRET'))
// A new session before any prompt must not emit a task or a fallback title.
const idle = {header:{id:'idle',cwd:'/tmp/idle'}}
handlers.get('session/created')(idle)
handlers.get('session/event')(idle, {type:'session/title', data:{title:'SECRET fallback', source:{kind:'fallback'}}})
handlers.get('session/disposed')(idle)
await flush()
assert.equal(records.some(e => e.session_id === 'dsh:idle'), false)
const other = {header:{id:'xyz', cwd:'/tmp/foo'}}
const otherEmit = (type,data) => handlers.get('session/event')(other, {type,data})
const latest = id => records.findLast(e => e.session_id === `dsh:${id}`)
emit('turn/start'); otherEmit('turn/start')
otherEmit('session/title', {title:'SECRET prompt', source:{kind:'fallback'}})
otherEmit('session/title', {title:'任务乙', source:{kind:'user'}})
emit('approval/asked', {id:'auto', toolName:'autoDenied'})
await Promise.resolve()
emit('approval/decided', {id:'auto', outcome:'rejected'})
emit('approval/asked', {id:'1', toolName:'bash', reason:'SECRET'})
await tick()
emit('tool/result', {message:{toolCallId:'unrelated'}})
otherEmit('step/start')
await flush()
assert.deepEqual(['abc','xyz'].map(id => [latest(id).title, latest(id).event]),
  [['任务甲','pending'],['任务乙','working']])
assert.equal(latest('abc').summary, '等待审批')
assert.equal(latest('abc').tool, 'bash')
assert(!records.some(e => e.tool === 'autoDenied'))
emit('approval/asked', {id:'2', toolName:'edit'})
await tick()
emit('approval/decided', {id:'1', outcome:'allowed-once'})
emit('session/title', {title:'任务甲改名', source:{kind:'user'}})
await flush()
assert.equal(latest('abc').title, '任务甲改名')
assert.equal(latest('abc').event, 'pending')
assert.equal(latest('abc').tool, 'edit')
emit('approval/decided', {id:'2', outcome:'cancelled'})
await flush()
assert.equal(latest('abc').event, 'working')
complete(); emit('session/title', {title:'迟到的标题', source:{kind:'provider'}})
emit('approval/decided', {id:'2', outcome:'cancelled'})
await flush()
assert.equal(latest('abc').event, 'done')
const question = new Promise(resolve => { answer = resolve })
const request = {agent:{session:other}, questions:[{intent:{kind:'approval'}, question:'SECRET'}]}
assert.equal(handlers.get('user-questions/request')(request, () => question), question)
await tick()
otherEmit('tool/result', {message:{toolCallId:'unrelated'}})
await flush()
assert.equal(latest('xyz').summary, '等待审批')
otherEmit('turn/end', {reason:{kind:'interrupted'}})
answer({answers:[]}); await question
await flush()
assert.equal(latest('xyz').event, 'session_end')
assert.equal(latest('xyz').title, '任务乙')
assert(!JSON.stringify(records).includes('SECRET'))
// A subagent is a child Session of its parent turn, not a separate island task.
// Its activity must be folded onto the parent session, including tool and error edges.
const child = {header:{id:'child-1', cwd:'/tmp/foo', parentSession:'abc', origin:'subagent'}}
const childEmit = (type, data) => handlers.get('session/event')(child, {type, data})
handlers.get('session/created')?.(child)
// A nested child must fold all the way to the root, not to the immediate parent.
const grandchild = {header:{id:'grand-1', cwd:'/tmp/foo', parentSession:'child-1', origin:'subagent'}}
handlers.get('session/created')?.(grandchild)
handlers.get('session/event')(grandchild, {type:'turn/start', data:{turn:1}})
childEmit('turn/start', {turn:1})
handlers.get('agent/inbox/claimed')({agent:{session:child}})
childEmit('tool/call', {name:'bash'})
handlers.get('agent/error')({agent:{session:child}, error:new Error('SECRET')})
childEmit('turn/end', {reason:{kind:'completed'}})
await flush()
assert.equal(records.some(e => e.session_id === 'dsh:child-1'), false, 'subagent must not get its own card')
assert.equal(records.some(e => e.session_id === 'dsh:grand-1'), false, 'nested subagent must not get its own card')
assert.equal(latest('abc').event, 'error') // child failure rolls up to the parent
// Settling activity after turn/end must not re-announce a terminal card
// without a new turn/start (duplicate terminal edges are deduped by the store).
const before = records.filter(e => e.session_id === 'dsh:abc').length
emit('step/start')
await flush()
assert.equal(records.filter(e => e.session_id === 'dsh:abc').length, before,
  'settling activity after terminal must not refresh the card')
emit('turn/start'); emit('turn/end', {reason:{kind:'completed'}})
await flush()
assert.equal(latest('abc').event, 'done')
// A child's interrupted turn/end or disposal must not close the active parent card.
emit('turn/start')
const child2 = {header:{id:'child-2', cwd:'/tmp/foo', parentSession:'abc', origin:'subagent'}}
handlers.get('session/created')?.(child2)
const mark = records.length
handlers.get('session/event')(child2, {type:'turn/end', data:{reason:{kind:'interrupted'}}})
handlers.get('session/disposed')(child2)
await flush()
assert.equal(records.slice(mark).some(e => e.session_id === 'dsh:abc' && ['done','session_end'].includes(e.event)), false,
  'child termination must not close parent card')
assert.equal(latest('abc').event, 'working')
handlers.get('session/event')(child2, {type:'tool/call', data:{name:'bash'}})
await flush()
assert.equal(latest('abc').event, 'tool_start')
complete()
await flush()
assert.equal(latest('abc').event, 'done')
// DSH 0.4 payload regression: inbox claim, tool error shape, approval audit pair,
// user-question pass-through, and aborted turn/end -> session_end.
const v4 = {header:{id:'v4', cwd:'/tmp/v4'}}
handlers.get('session/created')(v4)
const v4Emit = (type, data) => handlers.get('session/event')(v4, {type, data})
handlers.get('agent/inbox/claimed')({agent:{session:v4}, message:{id:'m1'}, turn:1})
v4Emit('tool/call', {turn:1, step:1, callId:'c1', name:'bash', arguments:'SECRET'})
v4Emit('tool/result', {turn:1, step:1, message:{toolCallId:'c1', isError:true}, error:{name:'ToolError', code:'E', reason:'SECRET'}})
v4Emit('approval/asked', {id:'a4', toolName:'edit', callId:'c1', reason:'SECRET'})
await tick()
v4Emit('approval/decided', {id:'a4', outcome:'allowed-once'})
await flush()
assert.deepEqual(records.filter(e => e.session_id === 'dsh:v4').map(e => e.event),
  ['session_start','working','tool_start','tool_end','pending','working'])
const v4question = new Promise(resolve => { answer = resolve })
const v4request = {agent:{session:v4}, questions:[{id:'q4', question:'SECRET', detail:'SECRET', options:[{label:'Yes'},{label:'No'}], intent:{kind:'approval', approve:'Yes', reject:'No'}}], wait:{callId:'c1'}}
assert.equal(handlers.get('user-questions/request')(v4request, () => v4question), v4question)
await tick()
await flush()
assert.equal(latest('v4').event, 'pending')
assert.equal(latest('v4').summary, '等待审批')
answer({answers:[{id:'q4', selected:['Yes']}]})
await v4question
v4Emit('turn/end', {turn:1, reason:{kind:'aborted', reason:{kind:'user'}}})
await flush()
assert.equal(latest('v4').event, 'session_end')
assert(!JSON.stringify(records).includes('SECRET'))
// Disposing while approval/asked or user-question callbacks are pending must not
// let a delayed setImmediate / promise callback resurrect a disposed session.
const race1 = {header:{id:'race1', cwd:'/tmp/race'}}
handlers.get('session/created')(race1)
handlers.get('session/event')(race1, {type:'turn/start', data:{turn:1}})
handlers.get('session/event')(race1, {type:'approval/asked', data:{id:'r1', toolName:'bash'}})
handlers.get('session/disposed')(race1)
await flush(); await tick(); await new Promise(resolve => setTimeout(resolve, 20))
assert.deepEqual(records.filter(e => e.session_id === 'dsh:race1').map(e => e.event),
  ['session_start','working','session_end'])
handlers.get('session/event')(race1, {type:'approval/decided', data:{id:'r1', outcome:'allowed-once'}})
await new Promise(resolve => setTimeout(resolve, 20))
assert.deepEqual(records.filter(e => e.session_id === 'dsh:race1').map(e => e.event),
  ['session_start','working','session_end'])
const race2 = {header:{id:'race2', cwd:'/tmp/race'}}
handlers.get('session/created')(race2)
handlers.get('session/event')(race2, {type:'approval/asked', data:{id:'r2', toolName:'edit'}})
handlers.get('session/disposed')(race2)
await tick(); await new Promise(resolve => setTimeout(resolve, 20))
assert.equal(records.some(e => e.session_id === 'dsh:race2'), false)
const race3 = {header:{id:'race3', cwd:'/tmp/race'}}
handlers.get('session/created')(race3)
const raceQuestion = new Promise(resolve => { answer = resolve })
const race3Request = {agent:{session:race3}, questions:[{intent:{kind:'approval'}, question:'SECRET'}]}
handlers.get('user-questions/request')(race3Request, () => raceQuestion)
handlers.get('session/disposed')(race3)
await tick()
answer({answers:[]}); await raceQuestion
await new Promise(resolve => setTimeout(resolve, 20))
assert.equal(records.some(e => e.session_id === 'dsh:race3'), false)
// Late activity after an interrupted/session_end must not create a fresh card for the ended id.
const ended = {header:{id:'ended', cwd:'/tmp/race'}}
handlers.get('session/created')(ended)
const endedEmit = (type, data) => handlers.get('session/event')(ended, {type, data})
endedEmit('turn/start', {turn:1})
endedEmit('turn/end', {reason:{kind:'interrupted'}})
endedEmit('tool/result', {message:{toolCallId:'late'}})
endedEmit('step/start')
endedEmit('approval/decided', {id:'late', outcome:'cancelled'})
await new Promise(resolve => setTimeout(resolve, 20))
await flush()
assert.deepEqual(records.filter(e => e.session_id === 'dsh:ended').map(e => e.event),
  ['session_start','working','session_end'])
// A late child session/created or child activity after the root session_end must
// not delete the disposed tombstone or restart the parent turn.
const endedRoot = {header:{id:'root-ended', cwd:'/tmp/race'}}
handlers.get('session/created')(endedRoot)
const endedRootEmit = (type, data) => handlers.get('session/event')(endedRoot, {type, data})
endedRootEmit('turn/start', {turn:1})
endedRootEmit('turn/end', {reason:{kind:'interrupted'}})
await flush()
assert.deepEqual(records.filter(e => e.session_id === 'dsh:root-ended').map(e => e.event),
  ['session_start','working','session_end'])
const endedBefore = records.length
const lateChild = {header:{id:'late-child', cwd:'/tmp/race', parentSession:'root-ended', origin:'subagent'}}
handlers.get('session/created')(lateChild)
handlers.get('session/event')(lateChild, {type:'turn/start', data:{turn:1}})
handlers.get('session/event')(lateChild, {type:'tool/result', data:{message:{toolCallId:'late'}}})
handlers.get('session/event')(lateChild, {type:'tool/call', data:{name:'bash'}})
handlers.get('agent/inbox/claimed')({agent:{session:lateChild}, message:{id:'m-late'}, turn:1})
await new Promise(resolve => setTimeout(resolve, 20))
await flush()
assert.equal(records.slice(endedBefore).some(e => e.session_id === 'dsh:root-ended'), false,
  'late child after root session_end must not restart parent')
assert.deepEqual(records.filter(e => e.session_id === 'dsh:root-ended').map(e => e.event),
  ['session_start','working','session_end'])
// An explicit root turn/start still reopens the same session id.
endedRootEmit('turn/start', {turn:2})
await flush()
assert.equal(latest('root-ended').event, 'working')
endedRootEmit('turn/end', {reason:{kind:'completed'}})
await flush()
assert.equal(latest('root-ended').event, 'done')
dispose()
process.env.__CFBundleIdentifier = 'com.deepseek.dsh'
const stop = apply(ctx)
const desktop = {header:{id:'desktop',cwd:'/tmp/desktop'}}
handlers.get('session/created')(desktop)
handlers.get('session/event')(desktop, {type:'turn/start',data:{turn:1}})
await through('desktop')
assert.equal(records.at(-1).host_app, 'com.deepseek.dsh')
server.close(); await once(server, 'close')
const connect = net.createConnection
const disconnected = new Promise(resolve => {
  net.createConnection = (...args) => {
    const socket = connect(...args)
    socket.once('close', () => resolve(socket.timeout))
    return socket
  }
})
const start = performance.now()
emit('turn/start')
const cost = performance.now()-start
assert(cost < 5)
const deadline = setTimeout(() => assert.fail('socket did not close'), 1500)
assert.equal(await disconnected, 400)
clearTimeout(deadline)
// Hold writes open to exercise single-flight, timeout advancement and teardown.
const held = []
net.createConnection = () => {
  const socket = new net.Socket()
  socket.end = line => held.push({socket, id: JSON.parse(line).session_id})
  return socket
}
for (const id of ['slow','next','discard']) {
  const s = {header:{id,cwd:'/tmp/held'}}
  handlers.get('session/created')(s)
  handlers.get('session/event')(s, {type:'turn/start',data:{turn:1}})
}
await tick(); await tick()
assert.deepEqual(held.map(x => x.id), ['dsh:slow'])
const closed = once(held[0].socket, 'close')
held[0].socket.emit('timeout')
await closed
await tick()
if (held.length > 1) { const c = once(held[1].socket, 'close'); held[1].socket.emit('timeout'); await c }
await tick()
assert(held.some(x => x.id === 'dsh:next'))
const unloaded = once(held.at(-1).socket, 'close')
stop(); await unloaded
assert.equal(handlers.size, 0)
net.createConnection = connect
console.log('DSH lifecycle, waterfall and disconnect OK, callback ms:',cost)
