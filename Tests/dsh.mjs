import assert from 'node:assert/strict'
import net from 'node:net'
import { once } from 'node:events'
import { setImmediate as tick } from 'node:timers/promises'
import { apply } from '../integrations/dsh-agent-island/index.js'

const handlers = new Map(), records = []
const path = process.env.NOTCH_ISLAND_SOCKET
assert(path?.startsWith('/tmp/'))
process.env.DSH_PROFILE = 'desktop'
delete process.env.__CFBundleIdentifier
process.env.TERM_PROGRAM = 'Apple_Terminal'
const server = net.createServer(socket => {
  let line = ''
  socket.setEncoding('utf8')
  socket.on('data', chunk => { line += chunk })
  socket.on('end', () => {
    assert(Buffer.byteLength(line) <= 8192)
    records.push(JSON.parse(line))
    server.emit('record')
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
const now = Date.now
Date.now = () => 1700000000000
handlers.get('session/created')(session)
emit('turn/start'); emit('tool/call', {name:'bash',arguments:'SECRET'})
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
complete()
created('boundary', 'x')
Date.now = now
await through('boundary')
const lifecycle = records.slice(0,-1)
assert.deepEqual(lifecycle.map(e => e.event), ['session_start','working','tool_start','pending','working','tool_end','done',
  'working','error','working','done','working','error','working','error','working','error','error','session_end','done'])
assert(lifecycle.every((e, i) => e.ts === 1700000000000 + i && e.host_app === 'Apple_Terminal' &&
  e.session_id === 'dsh:abc' && e.workspace === '/tmp/foo' && e.v === 1))
assert.equal(lifecycle[5].summary, '工具执行失败')
assert(!JSON.stringify(records).includes('SECRET'))
const size = 8192 - Buffer.byteLength(JSON.stringify(records.at(-1)) + '\n') + 1
const cwd = '中'.repeat(Math.floor(size/3)) + 'x'.repeat(size%3)
created('boundary', cwd); created('boundary', cwd + 'x'); created('after-size')
await through('after-size')
assert.equal(records.length, lifecycle.length + 3)
assert.equal(records.at(-2).workspace, cwd)
const before = records.length
for (let i = 0; i < 70; i++) created(`burst${i}`)
await through('burst69')
assert.deepEqual(records.slice(before).map(e => e.session_id), Array.from({length:64}, (_,i) => `dsh:burst${i+6}`))
// The desktop answerer can claim the waterfall without ever invoking a later listener.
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
created('parallel'); await through('parallel')
assert.deepEqual(['abc','xyz'].map(id => [latest(id).title, latest(id).event]),
  [['任务甲','pending'],['任务乙','working']])
assert.equal(latest('abc').summary, '等待审批')
assert.equal(latest('abc').tool, 'bash')
assert(!records.some(e => e.tool === 'autoDenied'))
emit('approval/asked', {id:'2', toolName:'edit'})
await tick()
emit('approval/decided', {id:'1', outcome:'allowed-once'})
emit('session/title', {title:'任务甲改名', source:{kind:'user'}})
created('one-left'); await through('one-left')
assert.equal(latest('abc').title, '任务甲改名')
assert.equal(latest('abc').event, 'pending')
assert.equal(latest('abc').tool, 'edit')
emit('approval/decided', {id:'2', outcome:'cancelled'})
created('resumed'); await through('resumed')
assert.equal(latest('abc').event, 'working')
complete(); emit('session/title', {title:'迟到的标题', source:{kind:'provider'}})
emit('approval/decided', {id:'2', outcome:'cancelled'})
created('finished'); await through('finished')
assert.equal(latest('abc').event, 'done')
const question = new Promise(resolve => { answer = resolve })
const request = {agent:{session:other}, questions:[{intent:{kind:'approval'}, question:'SECRET'}]}
assert.equal(handlers.get('user-questions/request')(request, () => question), question)
await tick()
otherEmit('tool/result', {message:{toolCallId:'unrelated'}})
created('question'); await through('question')
assert.equal(latest('xyz').summary, '等待审批')
otherEmit('turn/end', {reason:{kind:'interrupted'}})
answer({answers:[]}); await question
created('cancelled'); await through('cancelled')
assert.equal(latest('xyz').event, 'session_end')
assert.equal(latest('xyz').title, '任务乙')
assert(!JSON.stringify(records).includes('SECRET'))
dispose()
process.env.__CFBundleIdentifier = 'com.deepseek.dsh'
const stop = apply(ctx)
created('desktop')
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
created('slow'); created('next'); created('discard')
await Promise.resolve()
assert.deepEqual(held.map(x => x.id), ['dsh:slow'])
const closed = once(held[0].socket, 'close')
held[0].socket.emit('timeout')
await closed
assert.deepEqual(held.map(x => x.id), ['dsh:slow','dsh:next'])
const unloaded = once(held[1].socket, 'close')
stop(); await unloaded
assert.equal(held.length, 2); assert.equal(handlers.size, 0)
net.createConnection = connect
console.log('DSH lifecycle, waterfall and disconnect OK, callback ms:',cost)
