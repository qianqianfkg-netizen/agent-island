// Runs inside Pi as a passive extension. No prompts, no tool results, no decisions.
import { spawn } from 'node:child_process'
import { homedir } from 'node:os'

const hook = () => process.env.NOTCH_ISLAND_HOOK || `${homedir()}/.notch-island/bin/notch-island-hook`

function safeInput(args) {
  if (!args || typeof args !== 'object') return undefined
  const out = {}
  const path = args.path ?? args.file_path ?? args.filePath ?? args.Path
  if (typeof path === 'string' && path) out.path = path.slice(0, 512)
  const command = args.command ?? args.cmd ?? args.CommandLine
  if (typeof command === 'string' && command) out.command = command.slice(0, 256)
  return Object.keys(out).length ? out : undefined
}

export default function (pi) {
  // One child probe at a time keeps start/end ordering deterministic without blocking Pi.
  let chain = Promise.resolve()
  function send(event, payload) {
    if (!payload?.session_id) return chain
    const body = JSON.stringify(payload)
    if (Buffer.byteLength(body) > 900000) return chain
    chain = chain.then(() => new Promise(resolve => {
      let settled = false
      const done = () => { if (!settled) { settled = true; resolve() } }
      try {
        const child = spawn(hook(), ['--agent', 'pi', '--event', event], { stdio: ['pipe', 'ignore', 'ignore'] })
        const timer = setTimeout(() => { try { child.kill() } catch {}; done() }, 1000)
        const finish = () => { clearTimeout(timer); done() }
        child.on('error', finish)
        child.on('exit', finish)
        child.stdin.on('error', () => {})
        child.stdin.end(body)
      } catch { done() }
    }))
    return chain
  }
  function base(ctx, extra = {}) {
    let id
    let name
    try {
      id = ctx.sessionManager.getSessionId()
      name = ctx.sessionManager.getSessionName?.()
    } catch {}
    const payload = { session_id: id, cwd: ctx.cwd, pid: process.pid, ...extra }
    if (name) payload.title = name
    // pi-subagents child processes inherit the root parent session id; fold into the parent card.
    const parent = process.env.PI_SUBAGENT_PARENT_SESSION
    if (parent) payload.root_session_id = parent
    // Only an explicit ctx.mode === "rpc" marks a background task. Never guess from
    // hasUI, argv, environment or session content; folded children must not turn an
    // interactive parent card into a background card.
    if (!parent && ctx?.mode === 'rpc') payload.background = true
    return payload
  }

  let lastError = false
  // Startup is not a task: announce only on real activity.
  pi.on('agent_start', (_event, ctx) => { lastError = false; send('working', base(ctx)) })
  pi.on('message_end', event => {
    const message = event?.message
    if (message?.role === 'assistant' && message.stopReason === 'error') lastError = true
  })
  pi.on('agent_settled', (event, ctx) => {
    const aborted = event?.aborted === true
    const failed = lastError && !aborted
    lastError = false
    const payload = base(ctx)
    // For background RPC runs an abort is not a normal success: close the card
    // instead of reporting done. Ordinary Pi/unknown modes keep prior behavior.
    if (aborted && payload.background) return send('session_end', payload)
    send(failed ? 'error' : 'done', payload)
  })
  pi.on('tool_execution_start', (event, ctx) => {
    send('tool_start', base(ctx, { tool: event.toolName, call_id: event.toolCallId, tool_input: safeInput(event.args) }))
  })
  pi.on('tool_execution_end', (event, ctx) => {
    send('tool_end', base(ctx, { tool: event.toolName, call_id: event.toolCallId, isError: event.isError === true }))
  })
  pi.on('ui_prompt_start', (event, ctx) => {
    send('pending', base(ctx, { summary: event?.kind === 'confirm' ? '等待确认' : '等待用户输入' }))
  })
  pi.on('ui_prompt_end', (_event, ctx) => { send('working', base(ctx)) })
  // Let Pi wait for the final probe before the process exits.
  pi.on('session_shutdown', (_event, ctx) => send('session_end', base(ctx)))
}
