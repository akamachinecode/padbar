// The panel of the page, with the rules of the real one: a slider counts how far the finger moves, and
// goes slower the further away it is; a button acts when the finger lifts.
const desk = document.querySelector('.desk'), panel = document.getElementById('panel'), pad = document.getElementById('trackpad'), key = document.getElementById('key')
const screen = desk.querySelector('.screen'), song = panel.querySelector('.song')
const values = { brightness: 0.82, volume: 0.45, warmth: 0.3, song: 0.38 }
const outputs = ['MacBook Pro Speakers', 'AirPods Pro', 'Studio Display']
const length = 221
let output = 0, touch = null, isHeld = false, focus = null, playing = true
const clamp = (value) => Math.min(1, Math.max(0, value))
const clock = (seconds) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`

function show(name) {
  const tile = panel.querySelector(`[data-slider="${name}"]`), value = values[name]
  tile.style.setProperty('--value', value)
  if (name === 'song') {
    const [past, left] = tile.querySelectorAll('time')
    past.textContent = clock(value * length)
    left.textContent = `−${clock((1 - value) * length)}`
  } else {
    tile.querySelector('output').textContent = Math.round(value * 100)
    screen.style.setProperty(`--${name}`, value)
  }
}
function choose(step) {
  output = (output + step + outputs.length) % outputs.length
  panel.querySelector('.output b').textContent = outputs[output]
}
function press(name) {
  if (name === 'mic') panel.querySelector('.mic').classList.toggle('is-on')
  if (name === 'play') { playing = !playing; song.classList.toggle('is-paused', !playing); song.querySelector('[data-press="play"]').ariaLabel = playing ? 'Pause' : 'Play' }
  if (name === 'next' || name === 'previous') { values.song = 0; show('song') }
}
function hold(on) {
  isHeld = on
  key.classList.toggle('is-held', on)
  panel.classList.toggle('is-closed', !on)
  if (!on) { up(false); mark(null) }
}
function mark(tile) {
  focus?.classList.remove('is-touched')
  focus = tile
  focus?.classList.add('is-touched')
}

// Fingers. `x` and `y` go from 0 to 1, the same place on the trackpad and on the panel.
function find(x, y) {
  const box = panel.getBoundingClientRect(), at = { x: box.left + x * box.width, y: box.top + y * box.height }
  const inside = (element) => { const b = element.getBoundingClientRect(); return at.x >= b.left && at.x <= b.right && at.y >= b.top && at.y <= b.bottom }
  return [...panel.querySelectorAll('button[data-press]')].find(inside) ?? [...panel.querySelectorAll('.tile')].find(inside)
}
function place(x, y) { desk.style.setProperty('--x', x); desk.style.setProperty('--y', y) }
function down(x, y) {
  if (!isHeld) hold(true)
  desk.classList.add('is-touching')
  place(x, y)
  const tile = find(x, y)
  touch = { x, y, tile, steps: 0 }
  mark(tile ?? null)
}
function move(x, y) {
  if (!touch) return
  const dx = x - touch.x, dy = y - touch.y, { tile } = touch
  place(x, y)
  Object.assign(touch, { x, y })
  if (tile?.dataset.slider) {
    const all = panel.getBoundingClientRect(), box = tile.getBoundingClientRect(), isTall = tile.classList.contains('tall'), name = tile.dataset.slider
    const px = all.left + x * all.width, py = all.top + y * all.height
    const away = Math.max(0, isTall ? Math.max(box.left - px, px - box.right) : Math.max(box.top - py, py - box.bottom)) / all.width
    const moved = isTall ? -dy * all.height / box.height : dx * all.width / box.width
    values[name] = clamp(values[name] + moved / (1 + away * 12))
    show(name)
  } else if (tile?.dataset.choose) {
    touch.steps += dx * 11
    while (Math.abs(touch.steps) >= 1) { choose(Math.sign(touch.steps)); touch.steps -= Math.sign(touch.steps) }
  } else {
    const other = find(x, y)
    if (other !== tile && (!other || other.dataset.press)) { touch.tile = other; mark(other ?? null) }
  }
}
function up(acts = true) {
  if (!touch) return
  const { tile } = touch
  touch = null
  desk.classList.remove('is-touching')
  if (acts && tile?.dataset.press) press(tile.dataset.press)
  mark(null)
}

// People
let rest = null, last = 0
function person() {
  last = performance.now()
  if (rest) { rest.abort(); rest = null; up(false) }
  desk.classList.add('was-touched')
}
for (const area of [panel, pad]) {
  const at = ({ clientX, clientY }) => { const box = area.getBoundingClientRect(); return [clamp((clientX - box.left) / box.width), clamp((clientY - box.top) / box.height)] }
  area.addEventListener('pointerdown', (event) => {
    if (event.button) return
    event.preventDefault()
    person()
    area.setPointerCapture(event.pointerId)
    down(...at(event))
  })
  area.addEventListener('pointermove', (event) => { if (touch && !rest) { last = performance.now(); move(...at(event)) } })
  for (const end of ['pointerup', 'pointercancel']) area.addEventListener(end, () => { if (!rest) up(end === 'pointerup') })
}
key.addEventListener('click', () => { person(); hold(!isHeld) })

const tiles = [...panel.querySelectorAll('.tile')]
addEventListener('keydown', (event) => {
  if (event.code === 'MetaRight') { person(); return hold(true) }
  if (!event.metaKey || !isHeld) return
  const side = { ArrowLeft: -1, ArrowRight: 1 }[event.key], step = { ArrowUp: 1, ArrowDown: -1 }[event.key]
  if (!side && !step) return
  event.preventDefault()
  person()
  const now = focus ?? tiles.at(-1)
  if (side) return mark(tiles[(tiles.indexOf(now) + side + tiles.length) % tiles.length])
  mark(now)
  if (now.dataset.slider) { values[now.dataset.slider] = clamp(values[now.dataset.slider] + step / 16); show(now.dataset.slider) }
  if (now.dataset.choose) choose(step)
  if (now.dataset.press) press(now.dataset.press)
})
addEventListener('keyup', (event) => { if (event.code === 'MetaRight') hold(false) })
addEventListener('blur', () => { if (!rest && !touch) mark(null) })

// Nobody has touched it: a finger shows how it goes.
const wait = (time, signal) => new Promise((done, stop) => {
  const timer = setTimeout(done, time)
  signal.addEventListener('abort', () => { clearTimeout(timer); stop(new Error('stopped')) }, { once: true })
})
async function slide(from, to, time, signal) {
  down(...from)
  await wait(220, signal)
  const start = performance.now()
  for (;;) {
    const t = Math.min(1, (performance.now() - start) / time), ease = t < .5 ? 2 * t * t : 1 - (2 - 2 * t) ** 2 / 2
    move(from[0] + (to[0] - from[0]) * ease, from[1] + (to[1] - from[1]) * ease)
    if (t === 1) break
    await wait(16, signal)
  }
  await wait(260, signal)
  up()
  await wait(520, signal)
}
async function perform() {
  const { signal } = (rest = new AbortController())
  try {
    hold(false)
    await wait(900, signal)
    hold(true)
    await wait(600, signal)
    await slide([.92, .62], [.92, .36], 900, signal)
    await slide([.3, .62], [.56, .62], 900, signal)
    await slide([.08, .3], [.08, .62], 900, signal)
    await slide([.45, .88], [.56, .88], 700, signal)
    await slide([.08, .62], [.08, .3], 800, signal)
    await slide([.56, .62], [.3, .62], 800, signal)
    await slide([.92, .36], [.92, .62], 700, signal)
    rest = null
  } catch {}
}
for (const name in values) show(name)
setInterval(() => { if (playing && touch?.tile !== song) { values.song = values.song >= 1 ? 0 : values.song + 1 / length; show('song') } }, 1000)

hold(true)
let isSeen = false
new IntersectionObserver(([entry]) => { isSeen = entry.isIntersecting }, { threshold: .5 }).observe(desk)
if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
  setInterval(() => { if (isSeen && !document.hidden && !rest && !touch && (!last || performance.now() - last > 15000)) perform() }, 1500)
}
