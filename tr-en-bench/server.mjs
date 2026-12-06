#!/usr/bin/env node
/**
 * Kayıt sayfasını sunan küçük yerel sunucu (bağımlılık yok).
 *   node server.mjs                → http://127.0.0.1:8766, ana set
 *   node server.mjs --set karisan  → karisan seti
 * Set klasörü veri/<set>/: kayıtlar recordings/<id>.wav (16 kHz mono PCM16), serbest cümleler
 * sentences.json'a eklenir. veri/<set>/sentences.json yoksa önce ornekler/<set>.json oraya kopyalanır.
 * veri/ git'e girmiyor: kayıtlar konuşanın sesi.
 */
import http from 'node:http'
import { existsSync } from 'node:fs'
import { copyFile, mkdir, readFile, readdir, writeFile } from 'node:fs/promises'
import { dirname, join, relative } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = dirname(fileURLToPath(import.meta.url))
const PORT = Number(process.env.PORT ?? 8766)
const ID = /^[a-z0-9_-]{1,40}$/i
const MAX_BODY = 50 * 1024 * 1024

const args = process.argv.slice(2)
const SET = args.includes('--set') ? (args[args.indexOf('--set') + 1] ?? '') : 'ana'
if (!ID.test(SET)) {
  console.error('--set bir klasör adı bekliyor, örn: node server.mjs --set karisan')
  process.exit(1)
}
const SET_DIR = join(ROOT, 'veri', SET)
const REC_DIR = join(SET_DIR, 'recordings')
const SENTENCES = join(SET_DIR, 'sentences.json')
const TEMPLATE = join(ROOT, 'ornekler', `${SET}.json`)
if (!existsSync(SENTENCES)) {
  if (!existsSync(TEMPLATE)) {
    const sets = (await readdir(join(ROOT, 'ornekler'))).filter((f) => f.endsWith('.json')).map((f) => f.slice(0, -5))
    console.error(`Cümle dosyası yok: ${relative(ROOT, SENTENCES)}\nHazır setler: ${sets.join(', ')}`)
    process.exit(1)
  }
  await mkdir(SET_DIR, { recursive: true })
  await copyFile(TEMPLATE, SENTENCES)
  console.log(`${relative(ROOT, TEMPLATE)} → ${relative(ROOT, SENTENCES)} kopyalandı`)
}

await mkdir(REC_DIR, { recursive: true })

const readSentences = async () => JSON.parse(await readFile(SENTENCES, 'utf8'))

function send(res, status, body, type = 'application/json; charset=utf-8') {
  res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store' })
  res.end(typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body))
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let size = 0
    req.on('data', (c) => {
      size += c.length
      if (size > MAX_BODY) {
        reject(new Error('too large'))
        req.destroy()
      } else chunks.push(c)
    })
    req.on('end', () => resolve(Buffer.concat(chunks)))
    req.on('error', reject)
  })
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://localhost')
    const path = url.pathname

    if (req.method === 'GET' && path === '/') {
      return send(res, 200, await readFile(join(ROOT, 'recorder.html')), 'text/html; charset=utf-8')
    }

    // Hangi set açık: sayfa başlıkta gösteriyor
    if (req.method === 'GET' && path === '/api/info') {
      return send(res, 200, {
        set: SET,
        sentences: relative(ROOT, SENTENCES),
        recordings: relative(ROOT, REC_DIR) + '/'
      })
    }

    if (req.method === 'GET' && path === '/api/state') {
      const files = new Set(
        (await readdir(REC_DIR)).filter((f) => f.endsWith('.wav')).map((f) => f.slice(0, -4))
      )
      const list = await readSentences()
      return send(res, 200, list.map((s) => ({ ...s, recorded: files.has(s.id) })))
    }

    // Serbest kayıt: önce cümleyi ekle, dönen id ile sesi yükle
    if (req.method === 'POST' && path === '/api/sentences') {
      const { text, terms } = JSON.parse((await readBody(req)).toString('utf8'))
      if (typeof text !== 'string' || !text.trim()) return send(res, 400, { error: 'text gerekli' })
      const list = await readSentences()
      let n = 1
      while (list.some((s) => s.id === `f${String(n).padStart(2, '0')}`)) n++
      const entry = {
        id: `f${String(n).padStart(2, '0')}`,
        text: text.trim(),
        terms: Array.isArray(terms) ? terms.map(String).map((t) => t.trim()).filter(Boolean) : [],
        free: true
      }
      list.push(entry)
      await writeFile(SENTENCES, JSON.stringify(list, null, 2) + '\n')
      return send(res, 200, entry)
    }

    let m = path.match(/^\/api\/recordings\/([^/]+)$/)
    if (m && req.method === 'POST') {
      if (!ID.test(m[1])) return send(res, 400, { error: 'geçersiz id' })
      const body = await readBody(req)
      if (body.subarray(0, 4).toString() !== 'RIFF') return send(res, 400, { error: 'WAV değil' })
      await writeFile(join(REC_DIR, `${m[1]}.wav`), body)
      return send(res, 200, { ok: true, bytes: body.length })
    }

    m = path.match(/^\/recordings\/([^/]+)\.wav$/)
    if (m && req.method === 'GET' && ID.test(m[1])) {
      return send(res, 200, await readFile(join(REC_DIR, `${m[1]}.wav`)), 'audio/wav')
    }

    send(res, 404, { error: 'yok' })
  } catch (err) {
    send(res, err.code === 'ENOENT' ? 404 : 500, { error: String(err.message ?? err) })
  }
})

server.listen(PORT, '127.0.0.1', () => {
  console.log(`Kayıt sayfası hazır: http://127.0.0.1:${PORT}`)
  console.log(`Set: ${SET} (${relative(ROOT, SENTENCES)}, kayıtlar ${relative(ROOT, REC_DIR)}/)`)
})
