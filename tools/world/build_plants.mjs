// Строит растения по рецептам и складывает сырьё для Godot: сетки и текстуры.
//   node build_plants.mjs <папка node_modules с генератором> <куда> <сторона текстуры> <рецепт.json> ...
// Дальше сырьё упаковывает godot/world/nature/tools/pack_plants.gd. Запускать всё сразу — build.sh.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { basename, join } from 'node:path'
import { pathToFileURL } from 'node:url'

const [lib, out, side, ...files] = process.argv.slice(2)
const src = (file) => import(pathToFileURL(join(lib, 'threejs-tree-gen/src', file)).href)
const { createTree, createMeshLOD } = await src('index.js')
const { woodParts } = await src('wood-parts.js')
const { grassGeometry } = await src('grass.js')
mkdirSync(out, { recursive: true })

const ROOT = 0.35 // на столько основание уходит в землю: на склоне не видно щели
const layers = new Map() // имя -> {n, albedo, normal, orm, cutout}
const plants = []

function layer(name, material, cutout) {
  if (!layers.has(name)) {
    const image = (t) => t.image
    const a = image(material.map)
    layers.set(name, { n: a.width, albedo: a.data, normal: image(material.normalMap).data, orm: image(material.roughnessMap).data, cutout })
  }
  return [...layers.keys()].indexOf(name)
}

const rgb = (hex) => [1, 3, 5].map((k) => (parseInt(hex.slice(k, k + 2), 16) / 255) ** 2.2)
const smooth = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

// Простым моделям ветки дальше hide метров от ствола не нужны: их закрывает хвоя.
const seen = (p, idx, k, hide) => [0, 1, 2].some((a) => Math.hypot(p.getX(idx[k + a]), p.getZ(idx[k + a])) < hide)

// Толщина ветки в каждой вершине коры: расстояние до середины своего кольца. По ней шейдер не даёт веткам мерцать вдали.
function radii(g) {
  const { position: p, uv } = g.attributes, idx = g.index.array, own = new Int32Array(p.count).map((_, k) => k)
  const root = (a) => { while (own[a] !== a) a = own[a] = own[own[a]]; return a }
  for (let k = 0; k < idx.length; k += 3) { own[root(idx[k])] = root(idx[k + 1]); own[root(idx[k + 1])] = root(idx[k + 2]) }
  const rings = new Map()
  const ring = (j) => root(j) + ':' + uv.getY(j).toFixed(4)
  for (const j of new Set(idx)) {
    const key = ring(j)
    if (!rings.has(key)) rings.set(key, [])
    rings.get(key).push([p.getX(j), p.getY(j), p.getZ(j)])
  }
  const mid = new Map([...rings].map(([key, r]) => [key, [0, 1, 2].map((a) => r.reduce((s, q) => s + q[a], 0) / r.length)]))
  // Кольцо настоящее, если нормаль смотрит от его середины. Иначе толщину не знаем и вершину не трогаем
  const { normal: n } = g.attributes
  return (j) => {
    const key = ring(j), m = mid.get(key)
    if (!m || rings.get(key).length < 3) return 1
    const d = [p.getX(j) - m[0], p.getY(j) - m[1], p.getZ(j) - m[2]], r = Math.hypot(...d)
    return (d[0] * n.getX(j) + d[1] * n.getY(j) + d[2] * n.getZ(j)) / r > 0.6 ? r : 1
  }
}

// Прореживание сверх того, что умеет генератор. Части сетки, не связанные вершинами, — это отдельные ветки и веточки хвои.
// Из веток остаются самые длинные, хвоя убирается через одну, а оставшаяся растёт, чтобы крона не поредела.
function thinOut(g, idx, goal, leaf) {
  const { position: p } = g.attributes, own = new Int32Array(p.count).map((_, k) => k)
  const root = (a) => { while (own[a] !== a) a = own[a] = own[own[a]]; return a }
  for (let k = 0; k < idx.length; k += 3) { own[root(idx[k])] = root(idx[k + 1]); own[root(idx[k + 1])] = root(idx[k + 2]) }
  const parts = new Map()
  for (let k = 0; k < idx.length; k += 3) {
    const r = root(idx[k])
    if (!parts.has(r)) parts.set(r, { faces: [], lo: [1e9, 1e9, 1e9], hi: [-1e9, -1e9, -1e9] })
    const one = parts.get(r)
    one.faces.push(idx[k], idx[k + 1], idx[k + 2])
    for (let a = 0; a < 3; a++) { const at = [p.getX(idx[k + a]), p.getY(idx[k + a]), p.getZ(idx[k + a])]; at.forEach((x, i) => { one.lo[i] = Math.min(one.lo[i], x); one.hi[i] = Math.max(one.hi[i], x) }) }
  }
  const total = idx.length / 3, list = [...parts.values()]
  list.forEach((one, k) => { one.rank = leaf ? ((k * 0.61803398875) % 1) : -Math.hypot(...one.hi.map((x, i) => x - one.lo[i])) })
  list.sort((a, b) => a.rank - b.rank)
  const out = [], grow = new Map()
  const scale = leaf ? Math.min(1.7, Math.sqrt(Math.max(1, total / goal))) : 1
  for (const one of list) {
    if (out.length / 3 >= goal) break
    for (const j of one.faces) { out.push(j); if (scale > 1) grow.set(j, [one, scale]) }
  }
  return [out, grow]
}

// Собирает части модели в один набор вершин. Номер слоя текстуры — в каждой вершине.
const wind = (mesh) => mesh.geometry.attributes.wind

function gather(parts, names, { goal, hide, fit, narrow = 1, tint = {}, twigs, rust, grey = 0 }) {
  const thin = twigs && rgb(twigs)
  const v = { p: [], n: [], c: [], uv: [], w: [], l: [], i: [] }
  for (const mesh of parts) {
    const g = mesh.geometry
    if (!g.index?.count) continue
    const id = layer(names[mesh.name] ?? names.bark, mesh.material, mesh.name === 'leaf' && names.leaf !== names.bark)
    const cut = mesh.name === 'cut', leaf = mesh.name === 'leaf' && !!wind(mesh)
    const paint = tint[mesh.name] ?? [1, 1, 1]
    const soft = leaf ? -0.5 : -0.25 // генератор запёк в вершины сильное затенение, а свет в игре добавит своё
    const at = new Map(), thick = leaf || fit || cut ? null : radii(g)
    const { position: p, normal: n, color: c, uv, joint } = g.attributes, w = wind(mesh)
    let idx = g.index.array, grow = new Map()
    if (goal && !cut) {
      if (hide && !leaf) { const near = []; for (let k = 0; k < idx.length; k += 3) if (seen(p, idx, k, hide)) near.push(idx[k], idx[k + 1], idx[k + 2]); idx = near }
      const two = parts.some((m) => m.geometry.attributes.wind && m.geometry.index?.count)
      const share = two ? goal * (leaf ? 0.65 : 0.35) : goal
      if (idx.length / 3 > share) [idx, grow] = thinOut(g, idx, share, leaf)
    }
    // Обход против часовой у three.js, по часовой у Godot
    for (let k = 0; k < idx.length; k += 3)
      for (const j of [idx[k], idx[k + 2], idx[k + 1]]) {
        if (!at.has(j)) {
          at.set(j, v.l.length)
          let x = p.getX(j), y = p.getY(j), z = p.getZ(j)
          if (grow.has(j)) {
            const [{ lo, hi }, s] = grow.get(j), mid = lo.map((q, i) => (q + hi[i]) / 2)
            x = mid[0] + (x - mid[0]) * s; y = mid[1] + (y - mid[1]) * s; z = mid[2] + (z - mid[2]) * s
          }
          if (!fit && y < 0.02) y = -ROOT
          // Кроны в тесном лесу уже, чем на просторе: укорачиваем ветки, ствол не трогаем
          const far = Math.hypot(x, z), s = far > 0.4 ? (0.4 + (far - 0.4) * narrow) / far : 1
          v.p.push(x * s, y, z * s)
          v.n.push(n.getX(j), n.getY(j), n.getZ(j))
          // Тонкие ветки берёзы бурые, белый только ствол: чем дальше от ствола, тем темнее
          const t = thin && !leaf ? smooth(0.35, 1.1, far) : 0
          let own = [c.getX(j), c.getY(j), c.getZ(j)]
          const k = Math.max(...own, 0.02) ** soft * (rust && !leaf ? 1 + (rust - 1) * smooth(1.4, 3, own[0] / Math.max(own[2], 0.01)) : 1)
          const mean = (own[0] + own[1] + own[2]) / 3 // grey приглушает слишком яркий цвет генератора
          own = own.map((x) => (x + (mean - x) * grey) * k)
          v.c.push(...own.map((x, a) => (x * (1 - t) + (thin ? thin[a] : 0) * t) * paint[a]))
          v.uv.push(cut ? joint.getX(j) : uv.getX(j), cut ? joint.getY(j) : uv.getY(j))
          // Фаза листвы сдвинута на 1: по этому шейдер отличает хвою от коры. У коры вместо гибкости толщина ветки, м
          v.w.push(w ? w.getX(j) : thick ? Math.max(thick(j), 0.001) : 1, leaf ? 1 + w.getY(j) : 0)
          v.l.push(id)
        }
        v.i.push(at.get(j))
      }
  }
  if (fit) lay(v, fit)
  return v
}

// Бревно и камень подгоняем под размеры столкновений. Бревно ложится вдоль X серединой в начало координат, камень уходит в землю.
function lay(v, { length, height, radius }) {
  if (length) {
    const yaw = Math.atan2(0.13, 1)
    const cos = Math.cos(yaw), sin = Math.sin(yaw)
    for (const a of [v.p, v.n])
      for (let k = 0; k < a.length; k += 3) { const x = a[k], z = a[k + 2]; a[k] = x * cos + z * sin; a[k + 2] = z * cos - x * sin }
  }
  const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity]
  v.p.forEach((x, k) => { lo[k % 3] = Math.min(lo[k % 3], x); hi[k % 3] = Math.max(hi[k % 3], x) })
  // Толщина бревна — по средней части: на концах торчат щепки
  if (length)
    for (const a of [1, 2]) {
      const mid = v.p.filter((_, k) => k % 3 === a && Math.abs(v.p[k - a] - (lo[0] + hi[0]) / 2) < (hi[0] - lo[0]) * 0.25)
      lo[a] = mid.reduce((m, x) => Math.min(m, x), Infinity); hi[a] = mid.reduce((m, x) => Math.max(m, x), -Infinity)
    }
  const want = length ? [length, radius * 2, radius * 2] : [radius * 2.2, radius * 2, radius * 2]
  const s = want.map((x, a) => x / (hi[a] - lo[a])), up = length ? 0 : height - radius
  for (let k = 0; k < v.p.length; k += 3) {
    for (let a = 0; a < 3; a++) { v.p[k + a] = (v.p[k + a] - (lo[a] + hi[a]) / 2) * s[a] + (a === 1 ? up : 0); v.n[k + a] /= s[a] }
    const f = Math.hypot(v.n[k], v.n[k + 1], v.n[k + 2]) || 1
    for (let a = 0; a < 3; a++) v.n[k + a] /= f
  }
}

// Упрощение до числа треугольников. Ветки и хвоя подбираются отдельно, иначе у ели весь запас уходит на ветки.
function reduce(tree, want, hide) {
  const parts = tree.children.map((c) => c.geometry.index?.count / 3 || 0)
  if (parts[0] + parts[1] <= want) return tree
  const share = parts[1] ? [0.3, 0.7] : [1, 0]
  const close = (part, goal) => {
    let lo = 1e-5, hi = 0.95, best = null, off = Infinity
    for (let k = 0; k < 10; k++) {
      const f = Math.sqrt(lo * hi), m = createMeshLOD(tree, f), n = m.children[part].geometry.index.count / 3
      if (Math.abs(n - goal) < off) { best?.dispose(); best = m; off = Math.abs(n - goal) } else m.dispose()
      if (n > goal) hi = f; else lo = f
    }
    return best
  }
  const best = close(0, want * share[0])
  // Чего не взяли ветки, отдаём хвое; если ветки взяли больше, хвое всё равно остаётся половина
  if (parts[1]) {
    const { index, attributes } = best.children[0].geometry
    let bark = index.count / 3
    if (hide) { bark = 0; for (let k = 0; k < index.count; k += 3) if (seen(attributes.position, index.array, k, hide)) bark++ }
    best.children[1] = close(1, Math.max(want * 0.5, want - bark)).children[1]
  }
  best.maps ??= tree.maps
  return best
}

// Радиус ствола на высоте груди: среднее расстояние вершин коры от их центра.
function girth(v, y0) {
  const ring = []
  for (let k = 0; k < v.p.length; k += 3) if (Math.abs(v.p[k + 1] - y0) < 0.6 && Math.hypot(v.p[k], v.p[k + 2]) < 0.6) ring.push([v.p[k], v.p[k + 2]])
  if (!ring.length) return 0
  const cx = ring.reduce((s, r) => s + r[0], 0) / ring.length, cz = ring.reduce((s, r) => s + r[1], 0) / ring.length
  return ring.reduce((s, r) => s + Math.hypot(r[0] - cx, r[1] - cz), 0) / ring.length
}

function save(name, levels) {
  const info = { name, levels: [] }
  levels.forEach((v, k) => {
    const chunks = [new Float32Array(v.p), new Float32Array(v.n), new Float32Array(v.c), new Float32Array(v.uv), new Float32Array(v.w), new Int32Array(v.l), new Int32Array(v.i)]
    writeFileSync(join(out, `${name}_${k}.bin`), Buffer.concat(chunks.map((c) => Buffer.from(c.buffer))))
    info.levels.push({ vertices: v.l.length, indices: v.i.length })
  })
  const v = levels[0]
  let top = 0, low = 0, reach = 0
  for (let k = 0; k < v.p.length; k += 3) {
    top = Math.max(top, v.p[k + 1])
    const r = Math.hypot(v.p[k], v.p[k + 2])
    reach = Math.max(reach, r)
    if (v.p[k + 1] < 3) low = Math.max(low, r)
  }
  Object.assign(info, { height: +top.toFixed(2), wide: +low.toFixed(2), crown: +reach.toFixed(2), radius: +girth(v, Math.min(1.3, top * 0.5)).toFixed(3) })
  plants.push(info)
  console.log(name.padEnd(9), 'высота', info.height, 'ствол', info.radius, 'внизу', info.wide, 'крона', info.crown, 'треугольников', info.levels.map((l) => l.indices / 3).join(' / '))
}

function grass(name, r) {
  const { tufts, size, preset, ...p } = r
  const v = { p: [], n: [], c: [], uv: [], w: [], l: [], i: [] }
  let seed = r.seed * 7919
  const next = () => ((seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff) / 0x7fffffff)
  for (let t = 0; t < tufts; t++) {
    const g = grassGeometry({ ...p, seed: r.seed + t * 31 }, true)
    const x = (next() - 0.5) * size, z = (next() - 0.5) * size, base = v.l.length
    const { position, normal, color } = g.attributes
    const count = g.index.array.reduce((m, i) => Math.max(m, i), 0) + 1
    // Для каждой вершины — смещение от середины травинки: вдали шейдер утолщает травинку до точки экрана
    const own = [...Array(count).keys()], root = (a) => (own[a] === a ? a : (own[a] = root(own[a])))
    const faces = g.index.array, used = g.drawRange.count === Infinity ? faces.length : g.drawRange.count
    for (let k = 0; k < used; k += 3) { own[root(faces[k])] = root(faces[k + 1]); own[root(faces[k + 1])] = root(faces[k + 2]) }
    const aside = (j) => {
      let sx = 0, sz = 0, n = 0
      for (let i = 0; i < count; i++) if (root(i) === root(j) && Math.abs(position.getY(i) - position.getY(j)) < p.height * 0.03) { sx += position.getX(i); sz += position.getZ(i); n++ }
      return [position.getX(j) - sx / n, position.getZ(j) - sz / n]
    }
    for (let j = 0; j < count; j++) {
      v.p.push(position.getX(j) + x, position.getY(j) - 0.02, position.getZ(j) + z)
      v.n.push(normal.getX(j), normal.getY(j), normal.getZ(j))
      v.c.push(color.getX(j), color.getY(j), color.getZ(j))
      v.uv.push(...aside(j))
      v.w.push(Math.min(1, Math.max(0, position.getY(j) / p.height)), next())
      v.l.push(0)
    }
    const idx = g.index.array
    for (let k = 0; k < (g.drawRange.count === Infinity ? idx.length : g.drawRange.count); k += 3) v.i.push(base + idx[k], base + idx[k + 2], base + idx[k + 1])
  }
  save(name, [v])
}

for (const file of files) {
  const r = JSON.parse(readFileSync(file, 'utf8'))
  r.variants.forEach((one, k) => {
    const { layers: own, fit, narrow, tint, twigs, rust, grey, triangles, ...params } = { ...r.common, ...one }
    const name = `${r.kind}_${k}`
    if (r.grass) return grass(name, params)
    const tree = createTree({ ...params, resolution: +side })
    const names = { ...r.layers, ...own }
    save(name, (triangles ?? r.triangles).map((want, level) => gather(woodParts(reduce(tree, want, level && r.hide)), names, { goal: level && !r.whole && want, hide: level && r.hide, fit, narrow, tint, twigs, rust, grey })))
    tree.dispose()
  })
}
// Один слой бывает в нескольких рецептах, а они собираются одновременно: у каждого свои файлы, упаковка берёт последний
// рецепт по алфавиту. Поэтому хвоя и кора всех елей — из young.json
const recipe = basename(files[0], '.json')
const list = [...layers].map(([name, l]) => {
  const file = `${recipe}.${name}`
  for (const map of ['albedo', 'normal', 'orm']) writeFileSync(join(out, `${file}.${map}`), l[map])
  return { name, file, side: l.n, cutout: l.cutout }
})
writeFileSync(join(out, recipe + '.json'), JSON.stringify({ plants, layers: list }, null, 1))
console.log('слои:', list.map((l) => `${l.name} ${l.side}`).join(', '))
