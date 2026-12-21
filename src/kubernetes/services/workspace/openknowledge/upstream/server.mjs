import http from 'node:http'
import { spawn, execFile, execFileSync } from 'node:child_process'

const local = '127.0.0.1'
// Traefik sets X-Real-IP on both routes. End the external request here,
// including the other client-address headers the local host rejects.
const externalHeaders = new Set([
  'authorization',
  'proxy-authorization',
  'forwarded',
  'x-real-ip',
  'x-client-ip',
  'x-cluster-client-ip',
  'cf-connecting-ip',
  'fastly-client-ip',
  'true-client-ip',
])
let lastPullOkUtc
let synced = false

if (import.meta.main) {
  execFileSync('/bin/sh', ['/opt/openknowledge/profile.sh'])
  const env = { ...process.env }
  delete env.GH_TOKEN
  const port = 19877

  const brain = spawn(
    'openknowledge',
    [
      'start',
      '-p',
      String(port),
      '--no-open-browser',
      '--idle-shutdown',
      'off',
    ],
    { env, stdio: 'ignore' },
  )
  brain.on('exit', (code) => process.exit(code ?? 1))
  process.on('SIGTERM', () => brain.kill())

  function sync() {
    execFile(
      '/bin/sh',
      ['/opt/openknowledge/sync.sh'],
      { timeout: 90000 },
      (error, stdout, stderr) => {
        synced = !error
        if (synced) lastPullOkUtc = new Date().toISOString()
        else console.error(syncFailure(error, stderr))
        setTimeout(sync, 30000)
      },
    )
  }
  sync()

  createAdapter(port, process.env.EDITOR_ORIGIN).listen(8080)
}

// Say why a sync failed. error.message and stderr can hold a URL, a path or a
// credential. Read stderr to classify the failure and never print either.
export function syncFailure(error, stderr) {
  const reason =
    typeof error.code === 'number' ? 'exit ' + error.code : error.code
  if (
    error.syscall?.startsWith('spawn') ||
    /(cannot|can't|unable to) (fork|create (async |thread|process))|thread failed to start/i.test(
      stderr,
    )
  )
    return (
      'Git sync failed: a process could not start (' +
      reason +
      '). Check the number of processes in the container.'
    )
  if (error.signal)
    return (
      'Git sync failed: stopped by ' + error.signal + ' before it finished.'
    )
  return (
    'Git sync failed (' +
    reason +
    '). Check branch divergence and GitHub access.'
  )
}

export function createAdapter(port, editorOrigin) {
  // Only the front door and probes can reach this listener. Validate the
  // external origin before translating a browser request to the local origin.
  function forward(req, res, head) {
    const ws = head !== undefined
    const reject = (code) =>
      ws || res.headersSent ? res.destroy() : res.writeHead(code).end()
    res.on('error', () => res.destroy())
    const origin = req.headers.origin
    if (origin && origin !== editorOrigin) return reject(403)
    if (ws && !origin) return reject(403)
    if (!req.url.startsWith('/') || req.url.startsWith('//')) return reject(400)
    const path = req.url.split('?')[0]
    if (path.startsWith('/brain-mcp')) return reject(404)
    if (path === '/mcp' && (origin || ws)) return reject(403)
    if (path === '/api/sync/status' && !ws) {
      return res
        .writeHead(200, { 'content-type': 'application/json' })
        .end(JSON.stringify({ synced, lastPullOkUtc }))
    }
    if (path === '/readyz' && !ws) {
      return fetch(
        'http://' + local + ':' + port + '/v1/brains/local/files?limit=1',
        { signal: AbortSignal.timeout(4000) },
      )
        .then((r) => r.json())
        .then((data) => {
          if (!Array.isArray(data.items)) return reject(503)
          res
            .writeHead(200, { 'content-type': 'application/json' })
            .end('{"ready":true}')
        })
        .catch(() => reject(503))
    }
    const headers = { ...req.headers, host: local + ':' + port }
    for (const key of Object.keys(headers)) {
      if (key.startsWith('x-forwarded-') || externalHeaders.has(key))
        delete headers[key]
    }
    if (origin) headers.origin = 'http://' + headers.host
    if (path === '/v1/brains/local/bootstrap')
      headers['accept-encoding'] = 'identity'
    const upstream = http.request({
      host: local,
      port,
      method: req.method,
      path: path === '/mcp' ? '/brain-mcp' : req.url,
      headers,
    })
    upstream.on('error', () => reject(502))
    upstream.on('response', (answer) => {
      answer.on('error', () => reject(502))
      if (ws) return res.destroy()
      if (path === '/v1/brains/local/bootstrap' && answer.statusCode === 200) {
        let body = ''
        answer.setEncoding('utf8')
        answer.on('data', (chunk) => {
          body += chunk
        })
        answer.on('end', () => {
          try {
            const data = JSON.parse(body)
            if (data.collabUrl)
              data.collabUrl = editorOrigin.replace(/^http/, 'ws') + '/collab'
            res
              .writeHead(200, {
                'content-type': 'application/json',
                'cache-control': 'no-store',
              })
              .end(JSON.stringify(data))
          } catch {
            reject(502)
          }
        })
        return
      }
      res.writeHead(answer.statusCode, answer.headers)
      answer.pipe(res)
      res.on('close', () => answer.destroy())
    })
    req.on('error', () => upstream.destroy())
    if (ws) {
      upstream.on('upgrade', (answer, socket, extra) => {
        res.write('HTTP/1.1 101 Switching Protocols\r\n')
        for (const [key, value] of Object.entries(answer.headers))
          res.write(key + ': ' + value + '\r\n')
        res.write('\r\n')
        res.write(extra)
        socket.write(head)
        socket.on('error', () => res.destroy())
        res.on('error', () => socket.destroy())
        socket.pipe(res).pipe(socket)
      })
      upstream.end()
    } else req.pipe(upstream)
  }
  return http.createServer(forward).on('upgrade', forward)
}
