import assert from 'node:assert/strict'
import net from 'node:net'
import { once } from 'node:events'
import { setImmediate as tick } from 'node:timers/promises'
import { apply } from '../integrations/dsh-agent-island/index.js'

const handlers = new Map(), records = []
const path = process.env.NOTCH_ISLAND_SOCKET
assert(path?.includes('/island-check.') && path.endsWith('.sock'))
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
  on(name, fn) { handlers.set(name, fn); return () => handlers.delete(name) },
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
