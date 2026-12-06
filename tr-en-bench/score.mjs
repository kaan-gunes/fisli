/**
 * Puanlama: kelime hata oranı (WER) ve İngilizce terim isabeti.
 *
 * WER için metin normalize edilir: küçük harf (Türkçe kurallarıyla), noktalama
 * atılır, kesme işareti kelimeyi birleştirir (PR'ı → prı). ı ile i aynı sayılır:
 * "KPI"/"kpi" gibi farklar hata sayılmasın diye. ç/ş/ğ/ö/ü ise ayrı harf kalır.
 *
 * Terim isabeti asıl ölçüt: "deploy" referansta varsa çıktıda İngilizce
 * yazılışıyla geçmeli. Türkçe ek kabul edilir (deploy'ladım, deployladım),
 * "diploy", "miting" ya da çeviri ("toplantı") kabul edilmez.
 */

function fold(s) {
  return s.normalize('NFC').toLocaleLowerCase('tr-TR').replace(/ı/g, 'i')
}

/** WER için kelimeler: kesme işareti kelimeyi birleştirir */
export function words(s) {
  return fold(s)
    .replace(/['’`´]/g, '')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
    .split(' ')
    .filter(Boolean)
}

/** Terim araması için parçalar: kesme işareti ve tire ayırır */
function pieces(s) {
  return fold(s)
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
    .split(' ')
    .filter(Boolean)
}

/** İki harfliler (PR, Q4) tam eşleşmeli; 3+ harfliler Türkçe ek alabilir (fixlemem, fiti) */
const tokenMatches = (token, want) =>
  token === want || (want.length >= 3 && token.startsWith(want))

export function hasTerm(hypothesis, term) {
  const h = pieces(hypothesis)
  const t = pieces(term)
  if (!t.length) return true
  for (let i = 0; i + t.length <= h.length; i++) {
    let ok = true
    for (let k = 0; k < t.length && ok; k++) {
      const last = k === t.length - 1
      ok = last ? tokenMatches(h[i + k], t[k]) : h[i + k] === t[k]
    }
    if (ok) return true
  }
  // "stand-up" → "standup'a", "Google Meet" → "GoogleMeet"
  if (t.length > 1) {
    const joined = t.join('')
    return h.some((tok) => tokenMatches(tok, joined))
  }
  // Çıktı tireyle bölmüşse: "back-end" → backend, "Off-site" → offsite
  return h.some((tok, i) => i + 1 < h.length && tokenMatches(tok + h[i + 1], t[0]))
}

export function editDistance(a, b) {
  const prev = Array.from({ length: b.length + 1 }, (_, j) => j)
  for (let i = 1; i <= a.length; i++) {
    let diag = prev[0]
    prev[0] = i
    for (let j = 1; j <= b.length; j++) {
      const tmp = prev[j]
      prev[j] = Math.min(prev[j] + 1, prev[j - 1] + 1, diag + (a[i - 1] === b[j - 1] ? 0 : 1))
      diag = tmp
    }
  }
  return prev[b.length]
}

/**
 * Referansla çıktıyı kelime kelime hizalar, yanlış giden parçaları döndürür:
 * [{ ref: 'ship edeceğiz', hyp: 'şüphe ede ceğiz' }]. Yan yana hatalar tek parça olur;
 * eksik kelimede hyp, fazla kelimede ref boş kalır. İki motoru karşılaştırmak için.
 */
export function alignErrors(reference, hypothesis) {
  const a = words(reference)
  const b = words(hypothesis ?? '')
  const d = Array.from({ length: a.length + 1 }, (_, i) =>
    Array.from({ length: b.length + 1 }, (_, j) => (i === 0 ? j : j === 0 ? i : 0))
  )
  for (let i = 1; i <= a.length; i++) {
    for (let j = 1; j <= b.length; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
    }
  }
  // Sondan geriye: eşleşme > değiştirme > eksik > fazla. pos: referanstaki yeri
  const ops = []
  for (let i = a.length, j = b.length; i > 0 || j > 0; ) {
    const same = i > 0 && j > 0 && a[i - 1] === b[j - 1]
    if (i > 0 && j > 0 && d[i][j] === d[i - 1][j - 1] + (same ? 0 : 1)) {
      ops.push(same ? null : { ref: a[i - 1], hyp: b[j - 1], pos: i - 1 })
      i--
      j--
    } else if (i > 0 && d[i][j] === d[i - 1][j] + 1) ops.push({ ref: a[--i], hyp: '', pos: i })
    else ops.push({ ref: '', hyp: b[--j], pos: i })
  }
  const chunks = []
  let open = null
  for (const op of ops.reverse()) {
    if (!op) {
      open = null
      continue
    }
    if (!open) chunks.push((open = { ref: [], hyp: [], at: op.pos }))
    if (op.ref) open.ref.push(op.ref)
    if (op.hyp) open.hyp.push(op.hyp)
  }
  // at/len: referansta kapladığı kelimeler (fazla kelimede len 0, at önündeki kelime)
  return chunks.map((c) => ({ ref: c.ref.join(' '), hyp: c.hyp.join(' '), at: c.at, len: c.ref.length }))
}

/** İki hata parçası referansta aynı yere mi düşüyor (fazla kelime iki komşusuna da değer) */
export function overlaps(x, y) {
  const span = (c) => (c.len ? [2 * c.at, 2 * (c.at + c.len)] : [2 * c.at - 1, 2 * c.at + 1])
  const [xs, xe] = span(x)
  const [ys, ye] = span(y)
  return xs < ye && ys < xe
}

/** Tek bir cümle için skor */
export function scoreOne(reference, hypothesis, terms) {
  const ref = words(reference)
  const hyp = words(hypothesis ?? '')
  const missed = terms.filter((t) => !hasTerm(hypothesis ?? '', t))
  return {
    edits: editDistance(ref, hyp),
    refWords: ref.length,
    termsHit: terms.length - missed.length,
    termsTotal: terms.length,
    missed
  }
}
