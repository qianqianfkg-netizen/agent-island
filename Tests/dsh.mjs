import assert from 'node:assert/strict'
import net from 'node:net'
import { once } from 'node:events'
import { apply } from '../integrations/dsh-agent-island/index.js'

const handlers = new Map(), records = []
const path = process.env.NOTCH_ISLAND_SOCKET
assert(path?.startsWith('/tmp/'))
const server = net.createServer(socket => {
  let line = ''
  socket.on('data', chunk => { line += chunk })
  socket.on('end', () => records.push(JSON.parse(line)))
})
server.listen(path)
await once(server, 'listening')
const dispose = apply({on(name, fn) { handlers.set(name, fn); return () => handlers.delete(name) }})
const session = {header:{id:'abc',cwd:'/tmp/foo'}}
const emit = (type, data) => handlers.get('session/event')(session, {type, data})
handlers.get('session/created')(session)
emit('turn/start'); emit('tool/call', {name:'bash',arguments:'SECRET'})
const next = Promise.resolve({result:'unchanged'})
for (const name of ['approval/request','user-questions/request']) {
  assert.equal(handlers.get(name)({agent:{session}}, () => next), next)
}
emit('tool/result', {}); emit('turn/end', {reason:{kind:'completed'}})
emit('turn/start'); handlers.get('agent/error')({agent:{session},error:new Error('oops')})
emit('turn/end', {reason:{kind:'completed'}})
handlers.get('session/disposed')(session)
await new Promise(resolve => setTimeout(resolve, 60))
assert.deepEqual(records.map(e => e.event), ['session_start','working','tool_start','pending','pending','tool_end','done','working','error','session_end'])
assert(records.every(e => e.session_id === 'dsh:abc' && e.workspace === '/tmp/foo' && e.v === 1))
assert(!JSON.stringify(records).includes('SECRET'))
server.close(); await once(server, 'close')
const start = performance.now()
emit('turn/start')
const cost = performance.now()-start
assert(cost < 5)
await new Promise(resolve => setTimeout(resolve, 20))
dispose(); assert.equal(handlers.size, 0)
console.log('DSH lifecycle, waterfall and disconnect OK, callback ms:',cost)
