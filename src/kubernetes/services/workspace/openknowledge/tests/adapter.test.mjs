import http from 'node:http'
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { execFile } from 'node:child_process'
import { createAdapter, syncFailure } from '../upstream/server.mjs'

// Each failure is a real one from execFile. Its message and stderr carry the
// command, a URL and a token: none of them may reach the log.
const secret = 'https://user:fixture-token@git.example.org/private.git'
const failure = (file, args, options = {}) =>
  new Promise((resolve) =>
    execFile(file, args, options, (error, stdout, stderr) =>
      resolve(syncFailure(error, stderr)),
    ),
  )
const shell = (script, options) =>
  failure('/bin/sh', ['-c', script, 'sh', secret], options)
assert.equal(
  await failure('/missing/' + secret, []),
  'Git sync failed: a process could not start (ENOENT). Check the number of processes in the container.',
)
for (const line of [
  'sh: 0: Cannot fork',
  'error: cannot fork() for git-remote-https: Resource temporarily unavailable',
  'fatal: unable to create thread: Resource temporarily unavailable',
])
  assert.equal(
    await shell('echo "' + line + ' $1" >&2; exit 128'),
    'Git sync failed: a process could not start (exit 128). Check the number of processes in the container.',
  )
assert.equal(
  await shell('echo "fatal: unable to access $1" >&2; exit 128'),
  'Git sync failed (exit 128). Check branch divergence and GitHub access.',
)
assert.equal(
  await shell('echo "$1" >&2; exec sleep 5', { timeout: 200 }),
  'Git sync failed: stopped by SIGTERM before it finished.',
)

const editor = 'https://editor.example.org'
const brain = http.createServer((req, res) => {
  if (
    req.headers['x-real-ip'] ||
    req.headers['x-forwarded-for'] ||
    req.headers.forwarded
  ) {
    res.writeHead(403).end()
    return
  }
  if (req.url === '/v1/brains/local/bootstrap') {
    res.end(JSON.stringify({ collabUrl: 'ws://127.0.0.1:19877/collab' }))
  } else if (req.url === '/v1/brains/local/files?limit=1') {
    res.end('{"items":[]}')
  } else {
    res.end(
      JSON.stringify({
        path: req.url,
        auth: req.headers.authorization,
        origin: req.headers.origin,
      }),
    )
  }
})
brain.listen(0, '127.0.0.1')
await once(brain, 'listening')
const port = brain.address().port
const adapter = createAdapter(port, editor).listen(0, '127.0.0.1')
await once(adapter, 'listening')
const base = 'http://127.0.0.1:' + adapter.address().port
try {
  assert.deepEqual(await (await fetch(base + '/readyz')).json(), {
    ready: true,
  })
  const forwarded = {
    'x-real-ip': '192.0.2.1',
    'x-forwarded-for': '192.0.2.1',
    forwarded: 'for=192.0.2.1',
  }
  const get = (path) =>
    fetch(base + path, {
      headers: { ...forwarded, origin: editor, authorization: 'fixture' },
    })
  assert.deepEqual(await (await get('/page')).json(), {
    path: '/page',
    origin: 'http://127.0.0.1:' + port,
  })
  assert.equal((await get('/mcp')).status, 403)
  assert.equal((await get('/brain-mcp')).status, 404)
  assert.equal(
    (
      await fetch(base + '/', {
        headers: { origin: 'https://other.example.org' },
      })
    ).status,
    403,
  )
  assert.deepEqual(
    await (
      await fetch(base + '/mcp', { method: 'POST', headers: forwarded })
    ).json(),
    { path: '/brain-mcp' },
  )
  assert.equal(
    (await (await get('/v1/brains/local/bootstrap')).json()).collabUrl,
    'wss://editor.example.org/collab',
  )
} finally {
  adapter.close()
  brain.close()
}
