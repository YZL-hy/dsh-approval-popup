import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = dirname(fileURLToPath(import.meta.url))
const POWERSHELL = join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
const SCRIPT = join(HERE, 'native', 'approval-window-simple.ps1')
const SOUND = 'C:\\Windows\\Media\\Windows Notify System Generic.wav'
const READY_TIMEOUT = 6000
const ANSWER_TIMEOUT = 20000
const EXPLANATION_PROMPT = [
  'When a tool call may trigger a permission prompt, first write a brief explanation in the conversation before making the call.',
  'Use one or two plain sentences in the user\'s language: say what you are about to do, why it is needed, and what it affects.',
  'Do not include secrets or raw credentials. This explanation is required whenever you expect a permission prompt.',
].join(' ')

const DICTS = {
  zh: { waiting: '等待审批', escalation: '工具 {toolName} 请求越权执行', reject: '拒绝', allowOnce: '允许一次' },
  en: { waiting: 'Waiting for approval', escalation: 'Tool {toolName} requests privileged execution', reject: 'Reject', allowOnce: 'Allow once' },
  ja: { waiting: '承認待ち', escalation: 'ツール {toolName} が特権実行を要求しています', reject: '拒否', allowOnce: '1 回だけ許可' },
  es: { waiting: 'Esperando aprobación', escalation: 'La herramienta {toolName} solicita ejecución privilegiada', reject: 'Rechazar', allowOnce: 'Permitir una vez' },
  fr: { waiting: "En attente d'approbation", escalation: "L'outil {toolName} demande une exécution privilégiée", reject: 'Rejeter', allowOnce: 'Autoriser une fois' },
  de: { waiting: 'Warten auf Genehmigung', escalation: 'Tool {toolName} fordert privilegierte Ausführung an', reject: 'Ablehnen', allowOnce: 'Einmal zulassen' },
  ru: { waiting: 'Ожидание одобрения', escalation: 'Инструмент {toolName} запрашивает привилегированное выполнение', reject: 'Отклонить', allowOnce: 'Разрешить один раз' },
  pt: { waiting: 'Aguardando aprovação', escalation: 'A ferramenta {toolName} solicita execução privilegiada', reject: 'Rejeitar', allowOnce: 'Permitir uma vez' },
}

function localeId() {
  try { return Intl.DateTimeFormat().resolvedOptions().locale } catch { return 'en' }
}

function dictionary() {
  const language = localeId().split('-')[0].toLowerCase()
  return DICTS[language] ?? DICTS.en
}

function pickReason(reason) {
  if (reason === undefined || reason === null || typeof reason !== 'object') return undefined
  const locale = localeId()
  const language = locale.split('-')[0].toLowerCase()
  const value = reason[locale] ?? reason[language] ?? reason.en
  return typeof value === 'string' && value.length > 0 ? value : undefined
}

function commandOfCall(name, raw) {
  try {
    const args = JSON.parse(raw)
    const command = name === 'terminal_send' ? args.text : args.command
    return typeof command === 'string' && command.length > 0 ? command : undefined
  } catch {
    return undefined
  }
}

function commandOf(req) {
  if (req.callId === undefined) return undefined
  const session = req.agent?.session
  if (session === undefined || typeof session.snapshotEvents !== 'function') return undefined
  let events
  try { events = session.snapshotEvents() } catch { return undefined }
  for (let index = events.length - 1; index >= 0; index -= 1) {
    const event = events[index]
    if (event?.type !== 'tool/call' || event.data === undefined) continue
    if (event.data.callId !== req.callId) continue
    return commandOfCall(event.data.name, event.data.arguments)
  }
  return undefined
}

function delay(ms) {
  return new Promise((resolve) => { setTimeout(resolve, ms) })
}

async function waitForReady(child, readyPath, errorPath) {
  const deadline = Date.now() + READY_TIMEOUT
  while (Date.now() < deadline) {
    if (existsSync(readyPath)) return true
    if (existsSync(errorPath)) return false
    if (child.exitCode !== null) return false
    await delay(80)
  }
  return false
}

function normalizeOutcome(value) {
  return value === 'allowed-once' || value === 'rejected' || value === 'cancelled' ? value : undefined
}

function waitForOutcome(child, resultPath, signal) {
  return new Promise((resolve) => {
    let done = false
    let interval
    let timeout
    const finish = (value) => {
      if (done) return
      done = true
      clearInterval(interval)
      clearTimeout(timeout)
      if (signal !== undefined) signal.removeEventListener('abort', onAbort)
      resolve(value)
    }
    const stopChild = () => { try { child.kill() } catch { /* already gone */ } }
    const onAbort = () => { stopChild(); finish('cancelled') }
    interval = setInterval(() => {
      if (existsSync(resultPath)) {
        let text = ''
        try { text = readFileSync(resultPath, 'utf8').trim() } catch { /* transient */ }
        finish(normalizeOutcome(text) ?? 'cancelled')
        return
      }
      if (child.exitCode !== null) finish('cancelled')
    }, 100)
    timeout = setTimeout(() => { stopChild(); finish(undefined) }, ANSWER_TIMEOUT)
    if (signal !== undefined) {
      if (signal.aborted) onAbort()
      else signal.addEventListener('abort', onAbort, { once: true })
    }
  })
}

async function runNative(req, active) {
  if (process.platform !== 'win32' || !existsSync(POWERSHELL) || !existsSync(SCRIPT)) return undefined
  const dir = mkdtempSync(join(tmpdir(), 'dsh-approval-native-'))
  const requestPath = join(dir, 'request.json')
  const resultPath = join(dir, 'result.txt')
  const readyPath = join(dir, 'ready.txt')
  const errorPath = join(dir, 'error.txt')
  const dict = dictionary()
  const reason = pickReason(req.displayReason)
  const title = reason ?? req.reason ?? dict.escalation.replace('{toolName}', req.toolName)
  const command = commandOf(req)
  const payload = {
    waiting: dict.waiting,
    title,
    ...(command === undefined ? {} : { command }),
    reject: dict.reject,
    allowOnce: dict.allowOnce,
    soundPath: SOUND,
  }
  writeFileSync(requestPath, JSON.stringify(payload), 'utf8')
  const child = spawn(POWERSHELL, [
    '-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass',
    '-File', SCRIPT,
    '-RequestPath', requestPath,
    '-ResultPath', resultPath,
    '-ReadyPath', readyPath,
    '-ErrorPath', errorPath,
  ], { windowsHide: true, stdio: 'ignore' })
  const entry = { child, dir }
  active.add(entry)
  let cleaned = false
  const cleanup = () => {
    if (cleaned) return
    cleaned = true
    active.delete(entry)
    try { child.kill() } catch { /* already gone */ }
    try { rmSync(dir, { recursive: true, force: true }) } catch { /* best effort */ }
  }
  try {
    const ready = await waitForReady(child, readyPath, errorPath)
    if (!ready) {
      cleanup()
      return undefined
    }
    const outcome = await waitForOutcome(child, resultPath, req.signal)
    cleanup()
    return outcome
  } catch {
    cleanup()
    return undefined
  }
}

export function apply(ctx) {
  ctx.inject(['systemPrompt'], (scope) => {
    scope.effect(() => scope.systemPrompt.section({
      name: 'approval-popup:explain-before-request',
      order: 650,
      text: EXPLANATION_PROMPT,
      interpolate: false,
    }), 'approval popup: explanation prompt')
  })
  if (process.platform !== 'win32') return
  const active = new Set()
  ctx.effect(() => {
    const dispose = ctx.on('approval/request', async (req, next) => {
      try {
        const outcome = await runNative(req, active)
        if (outcome === undefined) return next()
        return outcome
      } catch {
        return next()
      }
    }, { prepend: true })
    return () => {
      dispose()
      for (const entry of active) {
        try { entry.child.kill() } catch { /* already gone */ }
        try { rmSync(entry.dir, { recursive: true, force: true }) } catch { /* best effort */ }
      }
      active.clear()
    }
  }, 'approval popup: native always-on-top window')
}
