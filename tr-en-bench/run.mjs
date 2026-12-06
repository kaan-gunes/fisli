#!/usr/bin/env node
/**
 * Kayıtları Whisper'dan geçirir, sonuçları önbelleğe yazar, skor tablosunu basar.
 *
 *   node run.mjs                         ana set (veri/ana/), tüm motorlar
 *   node run.mjs --set karisan           veri/karisan/ seti
 *   node run.mjs --engines 'app$'        virgülle birden çok süzgeç; sonda $ olan yalnız onunla bitenleri seçer
 *   node run.mjs --report                sadece rapor (motor çalıştırmaz)
 *   node run.mjs --diff "<motor A>" "<motor B>"   iki motoru cümle cümle karşılaştırır
 *   node run.mjs --prompts               Whisper'a giden istemler (JSON satırları)
 *   node run.mjs --force                 önbelleği yok say
 *   node run.mjs --rec <klasör> --sentences <dosya> --out <klasör>   setin yollarını tek tek değiştirir
 *
 * models/ içindeki her ggml-*.bin, whisper-server ile (Metal) VARIANTS'taki ayarlarla denenir.
 */
import { spawn } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync } from 'node:fs'
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises'
import { availableParallelism } from 'node:os'
import { basename, dirname, join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { alignErrors, overlaps, scoreOne, words } from './score.mjs'

const ROOT = dirname(fileURLToPath(import.meta.url))
const args = process.argv.slice(2)
const opt = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback)
const SET = opt('--set', 'ana')
if (!/^[a-z0-9_-]{1,40}$/i.test(SET ?? '')) {
  console.error('--set bir klasör adı bekliyor, örn: node run.mjs --set karisan')
  process.exit(1)
}
const SET_DIR = join(ROOT, 'veri', SET)
const REC_DIR = resolve(ROOT, opt('--rec', join(SET_DIR, 'recordings')))
const SENTENCES = resolve(ROOT, opt('--sentences', join(SET_DIR, 'sentences.json')))
const OUT_DIR = resolve(ROOT, opt('--out', join(SET_DIR, 'results')))
const FILTER = opt('--engines', '')
const FORCE = args.includes('--force')
const REPORT_ONLY = args.includes('--report')
const DIFF = args.includes('--diff') ? args.slice(args.indexOf('--diff') + 1).slice(0, 2) : null

const MODEL_DIR = join(ROOT, 'models')
const WHISPER_SERVER = process.env.WHISPER_SERVER ?? join(ROOT, '..', 'bin', 'whisper-server')

// ---------------------------------------------------------------- Fisli'nin isteği
// Buradaki her şey app/Sources/Fisli/Config.swift ve WhisperEngine.swift'in aynısı olmalı.

/** Uygulamanın varsayılan sözlüğü. veri/sozluk.json varsa onun yerine o kullanılır. */
const DEFAULT_VOCAB = [
  'Slack', 'Notion', 'Figma', 'Jira', 'Linear', 'GitHub', 'Vercel', 'AWS', 'ChatGPT', 'Cursor',
  'PagerDuty', 'Zoom', 'Google Meet', 'Supabase'
]
const VOCAB_FILE = join(ROOT, 'veri', 'sozluk.json')

/** TapWisper'ın karışık konuşma için Whisper'a verdiği örnek cümle */
const CODE_SWITCH_SAMPLE = 'Tamam, meeting sonrası report dosyasını Drive üzerinden atarım.'

/**
 * Doğal, ekli karışık cümleler: Whisper'a İngilizce terimi Türkçe ekiyle "Terim'ek" diye yazmayı
 * gösteriyor. Varsayılan sözlüğün 14 terimini kapsar. Sözlük uzayınca yalnız son cümle kalır.
 */
const NATURAL_LAST_SENTENCE =
  "ChatGPT'ye de Perplexity'ye de sordum, AWS alert'i PagerDuty'den geldi, Zoom'da ya da Google Meet'te konuşuruz."
const NATURAL_PROMPT =
  "Copilot'la yazdığım branch'i GitHub'a push'ladım, Vercel preview'ı açılınca Slack'ten haber veririm. " +
  "Notion'daki notları Linear issue'larına çevirdim; Figma, Jira ve Supabase tarafına da Cursor'da baktım. " +
  NATURAL_LAST_SENTENCE

/**
 * whisper.cpp istemin yalnız son 223 jetonunu tutar, fazlası baştan (sözlükten) kesilir. Uygulama
 * bu yüzden sözlük uzadıkça doğal cümleleri azaltır. Sınırlar UTF-8 bayt.
 */
const PROMPT_BYTE_BUDGET = 560
const LAST_SENTENCE_BYTE_BUDGET = 480

/** Config.prompt: terimler, doğal cümleler, sonda örnek cümle; sığmazsa son cümle, o da sığmazsa yalnız terimler */
function appPrompt(vocab) {
  const prefix = vocab.length ? `${vocab.join(', ')}. ` : ''
  const withSentences = (sentences) => `${prefix}${sentences} ${CODE_SWITCH_SAMPLE}`
  const all = withSentences(NATURAL_PROMPT)
  if (Buffer.byteLength(all) <= PROMPT_BYTE_BUDGET) return { prompt: all, shape: 'üç cümle' }
  const last = withSentences(NATURAL_LAST_SENTENCE)
  if (Buffer.byteLength(last) <= LAST_SENTENCE_BYTE_BUDGET) return { prompt: last, shape: 'son cümle' }
  return { prompt: prefix + CODE_SWITCH_SAMPLE, shape: 'yalnız terimler' }
}

/** Uygulamanın gönderdiği çözme ayarı. Alanlar istek başına geçerli, bir sonrakine sızmıyor. */
const APP_FORM = { beam_size: '5' }

/** Bileşime eklenebilen ayarlar: "app+greedy". null alanı istekten çıkarır (sunucu varsayılanı). */
const OPTIONS = {
  greedy: { beam_size: null }
}

/** İstemler: tr ipucusuz, app uygulamanınki. Her bileşim her modelde denenir. */
const VARIANTS = ['tr', 'app', 'app+greedy']

// ---------------------------------------------------------------- motorlar

async function listEngines() {
  const models = existsSync(MODEL_DIR)
    ? (await readdir(MODEL_DIR)).filter((f) => /^ggml-.*\.bin$/.test(f)).sort()
    : []
  const vocab = existsSync(VOCAB_FILE) ? JSON.parse(await readFile(VOCAB_FILE, 'utf8')) : DEFAULT_VOCAB
  const prompts = { tr: { prompt: null, shape: 'ipucu yok' }, app: appPrompt(vocab) }
  const engines = []
  for (const file of models) {
    const short = file.replace(/^ggml-/, '').replace(/\.bin$/, '')
    for (const spec of VARIANTS) {
      const [promptKey, ...opts] = spec.split('+')
      const unknown = [promptKey in prompts ? null : promptKey, ...opts.filter((o) => !(o in OPTIONS))].filter(Boolean)
      if (unknown.length) throw new Error(`VARIANTS "${spec}": bilinmeyen ${unknown.join(', ')}`)
      const form = Object.assign({}, APP_FORM, ...opts.map((o) => OPTIONS[o]))
      for (const key of Object.keys(form)) if (form[key] === null) delete form[key]
      engines.push(whisperEngine(`whisper ${short} · ${spec}`, join(MODEL_DIR, file), prompts[promptKey], form))
    }
  }
  return engines.filter((e) => !FILTER || FILTER.split(',').some((f) => matchesFilter(e.name, f.trim())))
}

/**
 * req: isteğin özeti. Önbellekteki sonuç başka bir istekle alınmışsa (sözlük ya da istem
 * değişmişse) o kayıt yeniden çalışır.
 */
function whisperEngine(name, model, { prompt, shape }, form) {
  const language = 'tr'
  const req = createHash('sha1').update(JSON.stringify([language, prompt ?? '', form])).digest('hex').slice(0, 10)
  return { name, model, language, prompt, shape, form, req }
}

/** "app" adında geçeni, "app$" yalnız onunla biteni seçer */
const matchesFilter = (name, f) => (f.endsWith('$') ? name.endsWith(f.slice(0, -1)) : name.includes(f))

const wavBlob = (buf) => new Blob([new Uint8Array(buf)], { type: 'audio/wav' })

async function checkedJson(res, label) {
  const body = await res.text()
  if (!res.ok) throw new Error(`${label} HTTP ${res.status}: ${body.slice(0, 300)}`)
  return JSON.parse(body)
}

/** Alanlar uygulamadaki sırayla: response_format, temperature, language, prompt, beam_size */
async function whisperRequest(baseUrl, engine, wav) {
  const form = new FormData()
  form.append('file', wavBlob(wav), 'audio.wav')
  form.append('response_format', 'json')
  form.append('temperature', '0')
  form.append('language', engine.language)
  if (engine.prompt) form.append('prompt', engine.prompt)
  for (const [key, value] of Object.entries(engine.form)) form.append(key, value)
  const data = await checkedJson(await fetch(`${baseUrl}/inference`, { method: 'POST', body: form }), 'whisper')
  if (data.error) throw new Error(String(data.error))
  return { text: String(data.text ?? '').replace(/\s*\n\s*/g, ' ').trim() }
}

// ---------------------------------------------------------------- whisper-server

const THREADS = String(Math.max(1, Math.min(8, Math.floor(availableParallelism() / 2))))

async function startWhisper(model) {
  if (!existsSync(WHISPER_SERVER)) {
    throw new Error(`whisper-server yok: ${WHISPER_SERVER} (WHISPER_SERVER ile yol verebilirsin)`)
  }
  const port = 18900 + Math.floor(Math.random() * 500)
  const child = spawn(WHISPER_SERVER, ['-m', model, '--host', '127.0.0.1', '--port', String(port), '-t', THREADS], {
    stdio: ['ignore', 'pipe', 'pipe']
  })
  let log = ''
  let exited = null
  const onData = (d) => (log += d.toString())
  child.stdout.on('data', onData)
  child.stderr.on('data', onData)
  child.once('exit', (code) => (exited = code ?? 'signal'))

  // stdout boruya bağlıyken tamponlanıyor, "listening" satırı geç geliyor. Model yüklenmeden
  // port açılmadığı için herhangi bir HTTP cevabı hazır demek.
  const url = `http://127.0.0.1:${port}`
  const deadline = Date.now() + 180_000
  for (;;) {
    if (exited !== null) throw new Error(`whisper-server kapandı (${exited}):\n${log.slice(-800)}`)
    if (Date.now() > deadline) {
      child.kill()
      throw new Error('whisper-server 3 dakikada açılmadı')
    }
    const ready = await fetch(url, { signal: AbortSignal.timeout(1000) }).then(() => true, () => false)
    if (ready) break
    await new Promise((r) => setTimeout(r, 500))
  }
  const gpu = log.match(/GPU name:\s*(.+)/)?.[1]?.trim()
  return { url, gpu, stop: () => child.kill() }
}

// ---------------------------------------------------------------- yardımcılar

/** WAV süresi (saniye), chunk'ları gezerek */
function wavSeconds(buf) {
  let byteRate = 0
  for (let o = 12; o + 8 <= buf.length; ) {
    const id = buf.toString('ascii', o, o + 4)
    const size = buf.readUInt32LE(o + 4)
    if (id === 'fmt ') byteRate = buf.readUInt32LE(o + 16)
    if (id === 'data') return byteRate ? size / byteRate : 0
    o += 8 + size + (size % 2)
  }
  return 0
}

const slug = (name) => name.replace(/[^a-z0-9]+/gi, '_').replace(/^_|_$/g, '')
const pct = (x) => (Number.isFinite(x) ? `${(x * 100).toFixed(1)}%` : '—')

async function loadCache(engine) {
  const file = join(OUT_DIR, `${slug(engine.name)}.json`)
  return existsSync(file) ? JSON.parse(await readFile(file, 'utf8')) : {}
}

async function saveCache(engine, cache) {
  await writeFile(join(OUT_DIR, `${slug(engine.name)}.json`), JSON.stringify(cache, null, 2) + '\n')
}

/** Bu istekle alınmış sonuç var mı */
const isFresh = (engine, entry) => entry?.req === engine.req

// ---------------------------------------------------------------- ana akış

async function main() {
  if (args.includes('--prompts')) {
    for (const e of await listEngines()) {
      const line = { name: e.name, bytes: Buffer.byteLength(e.prompt ?? ''), shape: e.shape, prompt: e.prompt ?? '' }
      console.log(JSON.stringify(line))
    }
    return
  }
  const wavs = existsSync(REC_DIR) ? (await readdir(REC_DIR)).filter((f) => f.endsWith('.wav')).sort() : []
  // Kayıt yoksa cümle dosyasını okumaya gerek yok (henüz yazılmamış da olabilir)
  const sentences = wavs.length ? JSON.parse(await readFile(SENTENCES, 'utf8')) : []
  const byId = new Map(sentences.map((s) => [s.id, s]))
  const clips = wavs
    .filter((f) => byId.has(basename(f, '.wav')))
    .map((f) => ({ id: basename(f, '.wav'), path: join(REC_DIR, f) }))
  if (!clips.length) {
    console.log(`Kayıt yok: ${relative(ROOT, REC_DIR)}\nÖnce kayıt sayfasında birkaç cümle kaydet: node server.mjs --set ${SET}`)
    return
  }
  await mkdir(OUT_DIR, { recursive: true })
  if (DIFF) return diff(DIFF, clips, byId)
  const engines = await listEngines()

  if (!REPORT_ONLY) {
    // Model başına tek sunucu, bütün bileşimler
    for (const [model, group] of Map.groupBy(engines, (e) => e.model)) {
      const todo = []
      for (const engine of group) {
        const cache = FORCE ? {} : await loadCache(engine)
        if (clips.some((c) => !isFresh(engine, cache[c.id]))) todo.push({ engine, cache })
      }
      if (!todo.length) continue
      console.log(`\n▶ ${basename(model)} yükleniyor…`)
      const server = await startWhisper(model)
      console.log(`  GPU: ${server.gpu ?? 'yok (CPU)'}`)
      try {
        // İlk istek Metal'i ısıtıyor (yarım saniye kadar fazla sürüyor): ölçüme girmesin
        await whisperRequest(server.url, todo[0].engine, await readFile(clips[0].path)).catch(() => {})
        for (const { engine, cache } of todo) await runEngine(engine, cache, clips, server.url)
      } finally {
        server.stop()
      }
    }
  }

  await report(engines, clips, byId)
}

async function runEngine(engine, cache, clips, url) {
  const missing = clips.filter((c) => !isFresh(engine, cache[c.id]))
  if (!missing.length) return
  console.log(`\n▶ ${engine.name} (${missing.length} kayıt)`)
  for (const clip of missing) {
    const wav = await readFile(clip.path)
    const started = performance.now()
    try {
      const out = await whisperRequest(url, engine, wav)
      cache[clip.id] = { ...out, ms: Math.round(performance.now() - started), seconds: wavSeconds(wav), req: engine.req }
      process.stdout.write(`  ${clip.id} ✓ ${out.text}\n`)
    } catch (err) {
      // Hatalar önbelleğe yazılmaz; bir dahaki çalıştırmada tekrar denenir
      process.stdout.write(`  ${clip.id} ✗ ${err.message}\n`)
    }
    await saveCache(engine, cache)
  }
}

async function report(engines, clips, byId) {
  const rows = []
  const detail = new Map(clips.map((c) => [c.id, []]))
  for (const engine of engines) {
    const cache = await loadCache(engine)
    const done = clips.filter((c) => isFresh(engine, cache[c.id]))
    if (!done.length) continue
    let edits = 0, refWords = 0, hit = 0, total = 0, ms = 0, seconds = 0
    for (const clip of done) {
      const s = byId.get(clip.id)
      const r = cache[clip.id]
      const sc = scoreOne(s.text, r.text, s.terms)
      edits += sc.edits
      refWords += sc.refWords
      hit += sc.termsHit
      total += sc.termsTotal
      ms += r.ms
      seconds += r.seconds ?? 0
      detail.get(clip.id).push({ engine: engine.name, text: r.text, missed: sc.missed })
    }
    rows.push({
      name: engine.name,
      n: done.length,
      wer: edits / refWords,
      terms: total ? hit / total : NaN,
      avgMs: ms / done.length,
      rtf: seconds ? seconds / (ms / 1000) : NaN
    })
  }
  rows.sort((a, b) => b.terms - a.terms || a.wer - b.wer)

  const table = [
    '| Motor | Kayıt | İngilizce terim isabeti ↑ | WER ↓ | Ort. süre | Hız |',
    '|---|---:|---:|---:|---:|---:|',
    ...rows.map(
      (r) =>
        `| ${r.name} | ${r.n} | ${pct(r.terms)} | ${pct(r.wer)} | ${Math.round(r.avgMs)} ms | ${Number.isFinite(r.rtf) ? `${r.rtf.toFixed(1)}× gerçek zaman` : '—'} |`
    )
  ].join('\n')

  const lines = [
    `# TR-EN dikte testi: ${SET} seti`,
    '',
    `${clips.length} kayıt · ${new Date().toLocaleString('tr-TR')}`,
    '',
    '**İngilizce terim isabeti:** referanstaki İngilizce terimlerin çıktıda İngilizce yazılışıyla geçme oranı (Türkçe ek serbest). Asıl ölçüt bu.',
    '**WER:** kelime hata oranı; noktalama ve büyük/küçük harf sayılmaz.',
    '',
    table,
    '',
    '## Cümle cümle',
    ''
  ]
  for (const clip of clips) {
    const s = byId.get(clip.id)
    lines.push(`### ${clip.id}`, '', `**Referans:** ${s.text}`, '')
    for (const d of detail.get(clip.id)) {
      const miss = d.missed.length ? ` ❌ ${d.missed.join(', ')}` : ' ✅'
      lines.push(`- **${d.engine}**: ${d.text || '_(boş)_'}${miss}`)
    }
    lines.push('')
  }
  await writeFile(join(OUT_DIR, 'report.md'), lines.join('\n'))
  console.log(`\n${table}\n\nAyrıntılı rapor: ${relative(ROOT, join(OUT_DIR, 'report.md'))}`)
}

/**
 * İki motorun çıktısını cümle cümle karşılaştırır: A'nın hangi karışıklıkları B'de düzelmiş,
 * B'de hangileri yeni çıkmış. Karışıklık, referansla hizalanınca yanlış giden kelime öbeği
 * (küçük harfli, kesmesiz: "prı → peer"). Önbellekte ne varsa onu karşılaştırır.
 */
async function diff([nameA, nameB], clips, byId) {
  const [a, b] = await Promise.all([loadCache({ name: nameA }), loadCache({ name: nameB })])
  const both = clips.filter((c) => a[c.id] && b[c.id])
  if (!both.length) {
    console.log(`İkisinin de sonucu olan kayıt yok: "${nameA}", "${nameB}"`)
    return
  }
  const key = (e) => `${e.ref || '∅'} → ${e.hyp || '∅'}`
  const sum = { a: { hit: 0, edits: 0 }, b: { hit: 0, edits: 0 }, total: 0, refWords: 0, better: 0, worse: 0 }
  const termsFixed = []
  const termsLost = []
  const body = []
  for (const clip of both) {
    const s = byId.get(clip.id)
    const ta = a[clip.id].text
    const tb = b[clip.id].text
    const sa = scoreOne(s.text, ta, s.terms)
    const sb = scoreOne(s.text, tb, s.terms)
    sum.a.hit += sa.termsHit
    sum.b.hit += sb.termsHit
    sum.a.edits += sa.edits
    sum.b.edits += sb.edits
    sum.total += sa.termsTotal
    sum.refWords += sa.refWords
    if (words(ta).join(' ') === words(tb).join(' ')) continue
    if (sb.edits < sa.edits) sum.better++
    if (sb.edits > sa.edits) sum.worse++
    const ea = alignErrors(s.text, ta)
    const eb = alignErrors(s.text, tb)
    const kb = new Set(eb.map(key))
    const ka = new Set(ea.map(key))
    // Aynı yerde ikisi de yanlışsa "değişen", yalnız A'da yanlışsa "düzelen", yalnız B'de "yeni"
    const fixed = ea.filter((e) => !eb.some((f) => overlaps(e, f))).map(key)
    const changed = ea
      .filter((e) => !kb.has(key(e)) && eb.some((f) => overlaps(e, f)))
      .map((e) => {
        const now = eb.filter((f) => overlaps(e, f)).map((f) => (f.ref === e.ref ? f.hyp || '∅' : key(f)))
        return `${key(e)} ⇒ ${now.join(' · ')}`
      })
    const added = eb.filter((f) => !ka.has(key(f)) && !ea.some((e) => overlaps(e, f))).map(key)
    const tf = sa.missed.filter((t) => !sb.missed.includes(t))
    const tl = sb.missed.filter((t) => !sa.missed.includes(t))
    termsFixed.push(...tf.map((t) => `${clip.id} ${t}`))
    termsLost.push(...tl.map((t) => `${clip.id} ${t}`))
    body.push(
      `### ${clip.id}: ${sa.edits} → ${sb.edits} hata${tf.length ? ` · terim kazanıldı: ${tf.join(', ')}` : ''}${tl.length ? ` · terim kaybedildi: ${tl.join(', ')}` : ''}`,
      '',
      `- Referans: ${s.text}`,
      `- A: ${ta}`,
      `- B: ${tb}`,
      ...(fixed.length ? [`- Düzelen: ${fixed.join(' · ')}`] : []),
      ...(changed.length ? [`- Değişen: ${changed.join(' · ')}`] : []),
      ...(added.length ? [`- Yeni: ${added.join(' · ')}`] : []),
      ''
    )
  }
  const pctOf = (x, n) => pct(x / n)
  const lines = [
    `# ${nameA} (A) → ${nameB} (B)`,
    '',
    `${both.length} kayıt. Terim isabeti ${pctOf(sum.a.hit, sum.total)} → ${pctOf(sum.b.hit, sum.total)} (${sum.a.hit} → ${sum.b.hit} / ${sum.total}), ` +
      `WER ${pctOf(sum.a.edits, sum.refWords)} → ${pctOf(sum.b.edits, sum.refWords)} (${sum.a.edits} → ${sum.b.edits} hata / ${sum.refWords} kelime).`,
    `Farklı çıkan ${body.filter((l) => l.startsWith('### ')).length} cümlenin ${sum.better} tanesinde B daha az, ${sum.worse} tanesinde daha çok hata yaptı.`,
    '',
    `**Kazanılan terimler:** ${termsFixed.join(', ') || 'yok'}`,
    `**Kaybedilen terimler:** ${termsLost.join(', ') || 'yok'}`,
    '',
    ...body
  ]
  const file = join(OUT_DIR, `diff-${slug(nameA)}--${slug(nameB)}.md`)
  await writeFile(file, lines.join('\n'))
  console.log(`${lines.join('\n')}\nYazıldı: ${relative(ROOT, file)}`)
}

main().catch((err) => {
  console.error(err)
  process.exit(1)
})
